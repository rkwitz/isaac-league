<img width="2560" height="1440" alt="thumb2" src="https://github.com/user-attachments/assets/ce849ce5-9c13-4fca-af70-c41383ae97c0" />

# Isaac League

Play League of Legends champions in The Binding of Isaac: Afterbirth+. All 173 champions are on Isaac's character
select wheel, each with their own 3D model, abilities, effects, sounds and voice lines. You play with League's
controls: right-click to move, QWER aimed at the cursor.

> **This repo contains no game files.** No League or Isaac models, textures, sounds or code are here, only scripts and
> the mod's own code. The steps below build everything on your PC from your own installs of both games. What they
> build is git-ignored: please don't upload or share it.

> **Only Miss Fortune, Aatrox and Xerath have been play tested and confirmed.** The other 170 champions are
> implemented, but they probably still have visual bugs, and may have gameplay bugs too.

- [What's in it](#whats-in-it)
- [What you need](#what-you-need)
- [Build it](#build-it)
- [Play](#play)
- [Controls](#controls)
- [Uninstall](#uninstall)
- [How it works](#how-it-works)

## What's in it

**Champions**
- Passive, Q, W, E, R and basic attacks for all 173, with numbers and tooltips from League's own files.
- League's models and animations drawn in 3D over Isaac, with League's particle effects, ability indicators, sounds
  and voice lines.
- Pets, clones and transformations (Tibbers, Daisy, Mega Gnar, Shyvana's dragon, Kayn's forms). Sylas steals
  ultimates and Viego possesses champions, each from a set list.

**League systems**
- Health, mana, shields, XP, levels 1 to 18 and skill points replace Isaac's hearts.
- League's HUD: ability bar with tooltips, portrait, item bar, minimap, health bars, damage numbers and cursors.
- Gold from kills and room clears, and League's item shop with the Summoner's Rift items. Item stats, passives and
  actives work.
- Click-to-move that finds its way around rocks and pits, attack-move, hold position, and minimap travel: click a
  room to walk there.
- League's camera: edge pan, center and lock.

**Isaac, adapted**
- Isaac's items act on the champion: Damage raises AD and AP, Tears raises attack speed and ability haste, and tear
  effects land on attacks and abilities. [docs/ISAAC_ITEMS.md](docs/ISAAC_ITEMS.md) lists what each one does.
- Heart containers become max health, red hearts heal, and soul and black hearts become shields.
- Character select, boss intro, floor and death screens show the champions.
- Continue keeps your level, ability ranks, gold and items.

## What you need

- **Windows 10 or 11**, with about **40 GB** free (League files, built files, and the copy Isaac loads).
- **The Binding of Isaac: Rebirth** with **Afterbirth** and **Afterbirth+**, on Steam. Not Repentance.
- **League of Legends**, installed and updated, with English (`en_US`) voices. The champions were built from
  patch 16.23. A newer patch can change files the scripts expect,
  and reword some tooltips.
- **Python 3.11 to 3.14**, with *Add python.exe to PATH* ticked: <https://www.python.org/downloads/>
- **Git**: <https://git-scm.com/downloads>
- **ffmpeg** on your PATH: `winget install Gyan.FFmpeg`
- **WSL with Ubuntu**, to compile the 3D layer: `wsl --install -d Ubuntu`

The scripts read and write next to the repo, so keep it inside a workspace folder:

```
game_modding\
├ isaac-league\    this repo
├ reference\       files extracted from your games (created for you, never commit it)
└ tools\           League's file name lists (created for you)
```

## Build it

After installing the tools above, open a new PowerShell window and run everything in it.

**1. Get the code and install the Python packages.**

```powershell
mkdir $HOME\Documents\game_modding -Force
cd $HOME\Documents\game_modding
git clone https://github.com/rkwitz/isaac-league
cd isaac-league
python -m pip install cdtb==1.3.0 pyritofile==0.2.6 wem2ogg xxhash numpy pillow
```

If your games aren't in the default folders, set these in the same window first:

```powershell
$env:LEAGUE_DIR = "D:\Riot Games\League of Legends"
$env:ISAAC_DIR = "D:\Steam\steamapps\common\The Binding of Isaac Rebirth"
```

**2. Download League's file name lists** (about 340 MB, from [CommunityDragon](https://github.com/CommunityDragon/Data)).
The second command picks out the HUD and shop files.

```powershell
$env:CDTB_HASHES_DIR = "$(Resolve-Path ..)\tools\cdtb\hashes\lol"
python -m cdtb fetch-hashes
Select-String -Path "$env:CDTB_HASHES_DIR\hashes.game.txt" -Pattern ' assets/(ux/(lol|itemshop|cursors|floatinghealthbars)|shared/particles|particles|spells/textures)/' | ForEach-Object Line | Set-Content -Encoding ascii "$env:CDTB_HASHES_DIR\hashes.ui_subset.txt"
```

**3. Build the shared files**: Isaac's menu art, and League's HUD, item icons, shop, shared sounds and tooltip text. If League isn't in
the default folder, add `--league $env:LEAGUE_DIR` to the `extract_league_ui.py` line.

```powershell
python scripts\extract_isaac.py
python scripts\extract_league_ui.py
python scripts\extract_shared_vfx.py
python scripts\export_items.py
python scripts\export_shop_ui.py
python scripts\extract_sounds.py --shared
python scripts\league_text.py
```

**4. Build the champions.** This is the long step. Build all of them: the select screen needs every champion's art. If it
stops partway, it's safe to run again.

```powershell
$champs = [regex]::Matches((Get-Content -Raw mod\content\players.xml), '<player name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value.ToLower() }
python scripts\add_champion.py $champs --only extract,model,hud,vfx,sounds
python scripts\add_champion.py sylas viego --only borrow
python scripts\add_champion.py aatrox --only targeting,select
```

The second command gives Sylas and Viego the effects they borrow, so it has to come after everyone else is built. The
last one makes the ability indicators and the select screen for all champions. It also rewrites a few tracked files in
`mod\` (`targeters.lua` and similar) from your League patch, so git may show changes there.

**5. Compile the 3D layer.** The game can't start with all the champions installed without it.

```powershell
wsl -d Ubuntu -u root -- sh -c "apt-get update && apt-get install -y g++-mingw-w64-i686 python3"
wsl -d Ubuntu -- sh native/build.sh
```

This makes `build\native\Lua5.3.3r.dll`.

## Play

Double-click `play.bat`. It copies the mod to
`Documents\My Games\Binding of Isaac Afterbirth+ Mods\isaac-league`, installs the 3D layer into Isaac's folder (keeping
the original as `Lua5.3.3r.dll.orig`), and starts Isaac through Steam. Pick a champion on the select wheel.

Leave its window open while you play: it saves Isaac's log to `logs\` when the game closes. If League sounds seem
missing, check Isaac's SFX volume first. The console command `leaguevol 40` sets League's sounds to 40%.

## Controls

| Input | Does |
| --- | --- |
| Right-click | Move, or attack an enemy |
| Q / W / E / R | Abilities, aimed at the cursor |
| Ctrl + Q / W / E / R | Rank up an ability (or click the arrow above it) |
| A, then left-click | Attack-move |
| S / H | Stop / hold position |
| P, or click the gold counter | Open the shop (you can only buy once the room is clear) |
| 1 to 6, or click the item | Use a League item |
| D | Place a bomb |
| F | Use a card or pill |
| G | Use Isaac's active item |
| Left-click a room on the minimap | Walk there |
| Space (hold) / Y | Center the camera / lock it to the champion |
| Backspace (hold) | Restart the run |
| F11 | Full screen |

WASD and the arrow keys don't move or shoot. Controllers aren't supported.

## Uninstall

1. In Isaac's install folder, delete `Lua5.3.3r.dll` and rename `Lua5.3.3r.dll.orig` to `Lua5.3.3r.dll`.
2. Delete `Documents\My Games\Binding of Isaac Afterbirth+ Mods\isaac-league`.

## How it works

| Folder | What it is |
| --- | --- |
| `mod/` | The Isaac mod in Lua: `main.lua` (controls, League systems, four of the champions) and one file per champion in `champions/` for the rest |
| `native/` | A stand-in for Isaac's Lua DLL, in C++. It draws the models, effects and HUD with OpenGL over Isaac's picture, and plays League's sounds |
| `scripts/` | The build steps above, plus tests that play champions against a mock of Isaac (`pip install lupa`, then `python scripts\smoke_test.py missfortune`) |
| `docs/` | [Architecture](docs/ARCHITECTURE.md), [design](docs/DESIGN.md), and a per-champion [effects audit](docs/EFFECTS_AUDIT.md) of what's still approximate |

## Credits

- League of Legends is © Riot Games. The Binding of Isaac is © Edmund McMillen and Nicalis. This is an unofficial fan
  project, not affiliated with or endorsed by any of them.
- League's files are read with [CDTB](https://github.com/CommunityDragon/CDTB) and
  [CommunityDragon](https://github.com/CommunityDragon/Data)'s name lists, pyritofile and wem2ogg.
- Sounds are decoded with [stb_vorbis](https://github.com/nothings/stb) by Sean Barrett.
