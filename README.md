# Energy Slice

**English** | [Português (Brasil)](README.pt-BR.md)

[![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478CBF?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Language: GDScript](https://img.shields.io/badge/language-GDScript-355570)](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/index.html)
[![Renderer: GL Compatibility](https://img.shields.io/badge/renderer-GL%20Compatibility-5A6B7B)](project.godot)
[![Platform: Windows](https://img.shields.io/badge/platform-Windows-0078D6)](export_presets.cfg)
[![Input: Kinect v1, Kinect v2, mouse](https://img.shields.io/badge/input-Kinect%20v1%20%7C%20Kinect%20v2%20%7C%20mouse-2E7D32)](#requirements)
[![License: MIT](https://img.shields.io/badge/license-MIT-yellow)](LICENSE)
[![Docs: en-US, pt-BR](https://img.shields.io/badge/docs-en--US%20%7C%20pt--BR-8A4FFF)](README.pt-BR.md)
[![Game text: en, de, pt-BR](https://img.shields.io/badge/game%20text-en%20%7C%20de%20%7C%20pt--BR-8A4FFF)](locales)
[![Last commit](https://img.shields.io/github/last-commit/lucthesloth/KinectGame)](https://github.com/lucthesloth/KinectGame/commits/main)

Six Kinect minigames about a cleaner city, picked from one hub:

- **Energy Slice.** Sweep your hands through flying oil, gas and coal, and
  leave water, wind and solar alone.
- **Sort it.** Move each piece of waste from the belt into the bin of the
  right colour.
- **Plant the city.** Share out a limited stock of trees and solar panels so
  that every district of a generated city reaches its goals.
- **Traffic conductor.** Switch the lights of a growing city and keep the
  traffic jam small for as long as you can.
- **EcoBot.** Pick each recyclable item up and carry it to the right bin across three city
  sectors, with no timer and no lives.
- **Salvar e Descartar.** Carry clean energy to its structure and discard the
  bad energy, over three phases.

Every minigame plays on Kinect v1, Kinect v2 and the mouse. Kinect v2 and the
mouse also report open and closed hands. Sort it, Plant the city and Traffic
conductor use a closed hand as a shortcut, and each one has a full path
without it.

The game is built for players with intellectual disabilities, a limited range
of movement, seated play, or one working arm. One hand is enough. If you have
two, each hand gets its own cursor on every screen and either one can press a
button. Calibration maps whatever range you can move onto the whole screen, so
a player who reaches ten centimeters gets the same play area as one who
reaches eighty.

The Godot project and the exported executable are still named "City Power".
The save folder under `user://` follows that name, so renaming the project
would reset saved settings.

## How to play

The hub shows one large tile per minigame, plus Play together, Settings and Credits.
Hold a hand still on a tile, or click it, to open it. Energy Slice, Sort
it, Plant the city and Traffic conductor start on a title panel with their
instructions and a Start button. EcoBot and Salvar e Descartar keep their own
start screens, with a Play button. Every game's start, pause and end panels
have a Games button that goes back to the hub.

The Difficulty setting applies to every minigame except EcoBot and Salvar e
Descartar. The [KinectGame wiki](https://github.com/lucthesloth/KinectGame/wiki)
has each game's rules and difficulty levels.

### Energy Slice

- Cut OIL, GAS and COAL to score. Cuts less than 1.4 seconds apart build a
  combo, and the points per cut rise from 10 to 50.
- Cutting WATER, WIND or SOLAR costs a life. So does letting a fossil target
  fall off the bottom or leave through a side edge.
- You start with three lives. Below three, twelve fossil cuts without cutting
  a renewable give one back.
- Targets arrive faster over the first 95 seconds. After 11 seconds fossil
  targets can come in pairs, and after 38 seconds in threes, so one long sweep
  can cut several.
- The Difficulty setting changes how targets fly. On Easy, targets rise to
  different heights and slow until they are almost still, then speed back up. Normal throws them
  up and lets them fall back. Hard mixes in angled throws that cross from a
  side edge and high throws that go off the top and fall back.
- An arc at the bottom of the screen shows where the next target comes from:
  amber for fossil, teal for renewable. Every target also carries a written
  label, so you never need to tell colors apart.
- If the sensor loses you, the game freezes until it sees you again. A lost
  track never costs a life.
- At zero lives the round ends with "Run over", your score and a Play again
  button.

## Requirements

- Godot 4.7.2 or newer. The project is GDScript only, so the standard build
  works.
- Optional: a Kinect for Xbox 360 (v1) with the Kinect for Windows Runtime 1.8,
  or a Kinect for Xbox One (v2) with the Runtime 2.0, on Windows with .NET
  Framework 4.8. The bridges come prebuilt, so you need an SDK only to rebuild
  one.
- Without a sensor the mouse adapter drives everything, on any system Godot
  runs on.
- Kinect v1 supports every minigame. It cannot tell an open hand from a
  closed one, so the closed-hand shortcuts need a Kinect v2 or the mouse.

## Getting started

### Clone with the submodule

The Kinect code lives in `addons/utfpr_kinect/`, a git submodule from
[lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect).
Clone with submodules:

```bash
git clone --recurse-submodules https://github.com/lucthesloth/KinectGame.git
```

If you already cloned without them, fetch the submodule:

```bash
git submodule update --init
```

Without the submodule the folder is empty and the project cannot load its
autoloads.

### Open and run

Open the folder in the Godot editor and press Play, or run it from a terminal:

```bash
godot --path .
```

The first run opens calibration, then the hub. Every later run opens the hub
directly.

### Play with a Kinect

Plug in the sensor and start the game. The game launches the bridge itself,
trying the v2 bridge first and then the v1 bridge. In calibration, if one hand
never shows up, the other fills in after a few seconds.

### Play with the mouse

With no Kinect connected, the mouse and keyboard adapter takes over. Press
Space or Enter to skip calibration and use standard settings. Skipping saves a
default profile, so you see calibration only once. Add `-- --no-bridge` to
the command to skip the bridge launch.

### Test without a sensor

SimBridge sends a synthetic skeleton over the real protocol:

```bash
godot --path . -- --bridge-variant=sim
```

[Getting Started](https://github.com/lucthesloth/KinectGame/wiki/Getting-Started)
in the wiki shows how to run it by hand with a chosen reach or motion.

## Controls

| Input | What it does |
| --- | --- |
| Sweep a hand through a target | Cuts it. A hand held still never cuts. |
| Hold the left mouse button and drag | Cuts with the mouse. |
| Hold a hand still on a button or a hub tile | Presses it after your selection time. A click works too. |
| Close your hand, or hold the left mouse button | Sort it: grabs an item, and opening the hand over a bin drops it. Plant the city: places a tree or a solar panel on the tile under the hand. Traffic conductor: picks the traffic light under the hand. Kinect v2 and mouse only. |
| Hold a hand on a traffic light | Traffic conductor: gives green to that light's road. |
| Arrow keys, `Space` | Traffic conductor, at the crossroad nearest the hand or mouse: Left or Right for the left-right road, Up or Down for the up-down road, Space to switch. |
| `Esc`, or a still hand on the Pause corner | Pauses and resumes. A hand moving faster than 420 px/s does not count. |
| `Space` or `Enter` in calibration | Skips calibration and uses standard settings. |
| Touch your head with your right hand for 0.3 s | Kinect only: you become the player the game follows. In Play together this waits for no round to be running: a seated player becomes the lead, and anyone else takes the lead's seat. |
| `F1` | Opens the input debug overlay. |
| `F2` | Reruns calibration. |

Each round, and each return from pause, waits one second for your hand or the
mouse, then counts down from 3.

## Accessibility settings

The hub and every minigame's start and pause panels have a Settings button.
So do the end panels of Energy Slice, Sort it, Plant the city and Traffic
conductor. You choose an option by
holding your hand still on it. A setting with more than two values opens a
picker with every choice on screen. A two-value setting flips with one hold.

| Page | Tiles |
| --- | --- |
| Movement and selection | Selection time, Movement distance, Position (sitting or standing), Steady my hand, Calibrate movement, and Pointers in a group while Play together is on |
| Difficulty, sound and language | Language, Difficulty (Easy, Normal, Hard), Sound (volume, music and voice instructions), Dyslexia font, Calmer screen, Restore defaults, Options by game |
| Options by game | Hand trail color, Item style (Classic (A), Stylized (B)), Extra graphics, Hand size, Background, Remove hard items, One big signal |

The first page comes from the Kinect module. The second holds settings for the
whole game, but Difficulty does not change EcoBot or Salvar e Descartar. Hand
trail color, Item style, Extra graphics and Hand size change Energy Slice only.
Background changes Energy Slice, Sort it and the start screen of Salvar e
Descartar. Remove hard items changes Sort it, and One big signal changes Traffic
conductor. Item style picks the 3D models: the Kenney set or a stylized set made
for this game, and the picker shows a 3D sample of each. Extra graphics is
off by default. Turn it on for a rim light, a stronger outline and combo fire that
starts at a combo of 2 and burns hottest at 8. With Calmer screen on, the fire
is a still glow with no flames or embers.

Leaving Settings returns to the hub or to the minigame you opened it from.
There is no setting for which
hand plays, because both hands always have their own cursor. Calibration
prompts are spoken by the system's text-to-speech voice unless a recording
exists in `assets/audio/narration/`.

## Play together

The hub and the start panels of Energy Slice, Sort it, Plant the city and
Traffic conductor have a Play together button. EcoBot and Salvar e Descartar
do not have one. It opens
a lobby that asks each
player in turn to raise a hand: Player 1 first, then Player 2, up to 6 players
with Kinect v2, 2 with Kinect v1 and 1 with the mouse.

- Every seated player keeps a colored cursor with a "P1" style badge. Any of
  them can hold Start.
- In Energy Slice everyone plays on one board with a shared score and shared
  lives. Sort it brings items faster for each extra player, and Traffic
  conductor starts with one crossroad per player, and anyone can switch any light.
- The Both hands pointer mode lets each player use both hands.
- Kinect body shadows show who is playing. The round keeps going if one player
  loses tracking while another is still seen.
- The lead controls pause during play. That is the player with the lowest number,
  until someone touches their head with their right hand between rounds.

Lobby, roster and bridge details are in the
[utfpr_kinect wiki](https://github.com/lucthesloth/utfpr_kinect/wiki).

## Running the tests

Each suite is a headless `SceneTree` script that exits 0 on success. The
runners import the project once, run the game's 17 suites in `tests/` and the
module's 12 suites in `addons/utfpr_kinect/tests/`, and point `user://` at a
temporary folder so your saved profile stays untouched.

```bash
GODOT=/path/to/godot tests/run_tests.sh
GODOT=/path/to/godot tests/run_tests.sh test_lobby.gd test_shadow_receiver.gd
```

```powershell
./tests/run_tests.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
./tests/run_tests.ps1 -Suite test_lobby.gd, test_shadow_receiver.gd -Keep
```

`--keep` or `-Keep` keeps the logs even when every suite passes. The runners
skip `test_bridge_integration.gd`, which needs SimBridge running first.

## Exporting a build

`export_presets.cfg` has one preset, "Windows Desktop". It builds an x86_64
`City Power.exe` in the project root with the game data embedded in the
executable.

For one exe that carries the bridges, run the release script on Windows or
Linux. It rebuilds the bridges and writes `utility-scripts/dist/City Power.exe`.

```
utility-scripts\build_release.cmd -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
GODOT=/path/to/godot utility-scripts/build_release.sh
```

It needs the Godot export templates that match your editor version and the .NET
SDK 7.0 or newer. A sensor bridge whose Kinect SDK is missing keeps its committed
build in `prebuilt/`, and the script prints a warning. The Kinect runtime is
still a separate install on the game machine.

The game unpacks the bridges to `bridge/<Name>/` beside the exe before launching
one, or into its user data folder if the exe's folder is read-only. A file
already there stays, so delete a `bridge/` folder you copied by hand before
running a new build next to it.

To export without the script:

1. Install the Godot export templates that match your editor version.
2. In the editor, open **Project > Export**, select "Windows Desktop", and
   export.
3. For each bridge you want to ship, copy
   `addons/utfpr_kinect/bridge/prebuilt/<Name>/` to `bridge/<Name>/` next to
   the executable. Godot does not pack the bridge folder.

The preset's exclude filter is empty, so the module's tests ship with the
game. Add `addons/utfpr_kinect/tests/*` to the filter to leave them out.

## Project layout

```
addons/utfpr_kinect/   Kinect module, a git submodule
utility-scripts/       release build script, hidden from Godot
autoload/              AudioManager, SaveManager, LocalizationManager, GameManager, SceneManager
minigames/common/      the minigame shell, the 3D stage builders and shared shaders
minigames/<id>/        one folder per minigame: gameplay, rules, stage
ui/                    boot scene, the hub and the game's settings pages
scenes/                main.tscn, hub.tscn, credits.tscn, settings.tscn, minigames/<id>.tscn
data/                  the minigame registry, icon lookup, narration text and game settings
locales/               en.json, de.json, pt-br.json
assets/                Kenney and generated models, UI theme, backgrounds, audio, each group game's art
tools/                 scripts that generate the theme, vectors, sounds and models
tests/                 headless suites and the two runners
docs/                  architecture, contracts and asset log
```

## Documentation

- The [KinectGame wiki](https://github.com/lucthesloth/KinectGame/wiki) is a
  guide in English and Portuguese.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) covers layers, the folder map
  and the scene flow.
- [docs/CONTRACTS.md](docs/CONTRACTS.md) lists every public class, signal and
  method.
- [docs/ASSETS.md](docs/ASSETS.md) says where each asset came from and its
  license.
- The [utfpr_kinect wiki](https://github.com/lucthesloth/utfpr_kinect/wiki)
  covers the input API, the bridges, the wire protocol and multiplayer.

## Credits

Lucas Ribeiro de Carvalho, student, and
[UTFPR](https://www.utfpr.edu.br). The sound effects are CC0 files from
[OpenGameArt.org](https://opengameart.org) by qubodup, artisticdude, Robin Lamb,
rubberduck, themightyglider, looneybits, PWL and Kenney. The music is from there
too: Eye of the Storm by Joth and Summer Park by Scribe (CC0), and Drum Dirty Loop
by Gega, Mysterious Calm by bart and Happy Land by Retimer of
[WrathGames Studio](http://wrathgames.com/blog) (CC BY 3.0). Which track plays where,
with links, is in [docs/ASSETS.md](docs/ASSETS.md).

The 3D props, cursor, panels, fonts and icons come from
[Kenney](https://kenney.nl) and are CC0 1.0 Universal:
[City Kit Industrial](https://kenney.nl/assets/city-kit-industrial) 2.0,
[Nature Kit](https://kenney.nl/assets/nature-kit) 2.1,
[Car Kit](https://kenney.nl/assets/car-kit) 3.1,
[Train Kit](https://kenney.nl/assets/train-kit) 1.1,
[Mini Characters](https://kenney.nl/assets/mini-characters) 1.0,
[City Kit Roads](https://kenney.nl/assets/city-kit-roads) 2.2,
[City Kit Commercial](https://kenney.nl/assets/city-kit-commercial) 2.1,
[City Kit Suburban](https://kenney.nl/assets/city-kit-suburban) 2.0,
[Survival Kit](https://kenney.nl/assets/survival-kit) 2.0,
[Mini Forest](https://kenney.nl/assets/mini-forest) 1.0,
[Food Kit](https://kenney.nl/assets/food-kit) 2.0,
[Cursor Pack](https://kenney.nl/assets/cursor-pack) 1.1,
[UI Pack](https://kenney.nl/assets/ui-pack) 2.0,
[Game Icons](https://kenney.nl/assets/game-icons) 1.0 and
[Board Game Icons](https://kenney.nl/assets/board-game-icons).

The leaf backgrounds were supplied for this project. Scripts in `tools/`
generate the aim mark, the dwell ring, the sound effect files, Energy Slice's
stylized models, and Sort it's items that the Food Kit lacks and its bins. The full list,
with file paths, is in [docs/ASSETS.md](docs/ASSETS.md).

EcoBot and Salvar e Descartar were made by group classmates João K. and Lucas Stadler. Their art under
`assets/ecobot/` and `assets/salvar_e_descartar/` came with the games, with no
source or license information. See [docs/ASSETS.md](docs/ASSETS.md).

## License

The code in this repository is under the [MIT License](LICENSE). Third-party
assets keep their own licenses, which sit next to them under `assets/` or in
[docs/ASSETS.md](docs/ASSETS.md). The MIT License does not cover the music. The
origin and license of the art under `assets/ecobot/` and
`assets/salvar_e_descartar/` are not confirmed yet. The
`addons/utfpr_kinect` module is a separate repository, also under the
[MIT License](https://github.com/lucthesloth/utfpr_kinect/blob/main/LICENSE).
