# Energy Slice

A Kinect game in the style of Fruit Ninja. Oil, gas and coal fly up from the
bottom of the screen as 3D props, and you sweep your hands through them to cut
them. Water, wind and solar fly up too, and you leave those alone.

Built for players with intellectual disabilities, limited range of movement,
seated play, and one-arm play. One hand is enough to play. Two hands work at
once if you have them: each hand has its own cursor on every screen, and
either one can hold an option.

The Godot project and the exported executable are still named "City Power".
The save folder under `user://` follows that name, so renaming the project
would reset saved settings.

## Rules

- Cutting oil, gas or coal scores points. Cuts less than 1.4 seconds apart
  build a combo, and the points per cut rise from 10 to 50.
- Cutting water, wind or solar costs a life. So does letting a fossil target
  fall off the screen.
- You start with three lives. Below three, twelve fossil cuts without cutting
  a renewable give one back.
- Targets arrive faster over the first 95 seconds. After 11 seconds fossil
  targets start arriving in pairs, and after 38 seconds sometimes in threes, so
  one long sweep can cut several.
- An arc at the bottom of the screen shows where the next target will come
  from, amber for fossil and teal for renewable.
- If the sensor loses you, the game freezes until it sees you again, so a lost
  track never costs a life.

## Requirements

- Godot 4.7.2 or newer
- Optional: Kinect for Xbox 360 (v1) with the Kinect for Windows Runtime 1.8,
  or Kinect for Xbox One (v2) with Runtime 2.0. The addon ships prebuilt
  bridges in `addons/utfpr_kinect/bridge/prebuilt/`, so the SDKs are only
  needed to rebuild a bridge
- The game runs fully on mouse and keyboard with no sensor attached

The Kinect module, `addons/utfpr_kinect/`, is a git submodule with its own
repository. Clone with submodules, or fetch them after a plain clone:

```bash
git clone --recurse-submodules <url-of-this-repository>
git submodule update --init
```

Without the submodule the folder is empty and the project cannot load its
autoloads. `addons/utfpr_kinect/README.md` explains the submodule url and how
to work on the module.

## Running it

```bash
godot --path .
```

The first run opens calibration. Every later run opens Energy Slice directly.
Press Space or Enter to skip calibration and use standard settings. Skipping
saves a default profile, so a mouse player sees calibration once.

With no Kinect connected, the mouse/keyboard adapter takes over. Hold the left
mouse button and drag across a target to cut it. Buttons on the start, pause
and game-over panels can be clicked, or selected by holding the hand cursor
over them for the hold time set in Settings. A button that is under the hand
when a panel opens waits for the hand to leave it first. `Esc` pauses, and so
does holding a still hand on the Pause button in the top-right corner (a hand
moving fast across it does not count). `F1` opens the input debug overlay and
`F2` reruns calibration.

Each round, and each return from pause, starts with a short check: the game
waits until it has seen your hand (or the mouse) for a second, then counts
down from 3 before targets move.

The start and game-over panels have a Settings button. The first settings
page covers hold time, movement distance, seated or standing, and hand
steadying, plus a tile that reruns calibration. The second page covers
language, spoken instructions, calmer screen, timers and reset, plus a Game
look tile. That opens a third page with the hand trail colour and the
background. A setting with more than two values opens a picker with every
choice on screen; a two-value setting flips with one hold. "Voltar ao jogo"
returns to Energy Slice.

There is no setting for which hand plays. Both hands always have their own
cursor.

The start panel also has a Play together button. It opens a lobby that asks
each player in turn to raise a hand: Player 1 first, then Player 2, up to six
with Kinect v2. Each seated player keeps a coloured hand cursor and player
label during menus and play, and any participant can hold Start. You play
together on one board with a shared score and lives. Both-hands mode lets each
player slice with both hands. Kinect body shadows show the active participants,
and the round keeps going if one player loses tracking while another remains.
The participant with the lowest player number controls pause during play.

To test with a simulated sensor, start the simulator bridge first:

```bash
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --dev kinect_v1 --reach 0.10
```

The game detects it over the wire and switches adapters on its own. A `--reach`
of 0.10 simulates a player who can move their hand about ten centimetres, which
is the case calibration exists for. With real hardware, run the bridge for your
sensor generation instead. See `addons/utfpr_kinect/bridge/README.md`.

## How it is put together

Hardware-specific code stops at the input adapter. Each Kinect generation gets
its own bridge process that links only its own SDK and streams normalized
joints over loopback UDP. The game never links either SDK.

Everything above that layer sees the same eleven joints and the same 0..1
normalized hand position, whichever sensor is attached or none at all.

```
bridge process -> input adapter -> UTFKctInputManager -> UTFKctAccessibilityManager
    -> Energy Slice (minigames/energy_slice/) -> GameManager
```

- `docs/ARCHITECTURE.md` covers layers, the folder map and the scene flow.
- `docs/CONTRACTS.md` lists every public class, signal and method.
- `addons/utfpr_kinect/docs/PROTOCOL.md` is the Kinect bridge wire format.
- `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md` shows how to build a new Kinect-driven scene,
  with a worked example in `addons/utfpr_kinect/examples/four_corners/`.
- `addons/utfpr_kinect/docs/MULTIPLAYER.md` covers the player roster, the Play together lobby,
  per-player pointers and what is still missing for several players.
- `docs/ASSETS.md` says where each asset came from and its licence.

## Using this project as a template

This game is the reference integration of `addons/utfpr_kinect`. Everything the
module needs from a host is in these files, in the order a new game would add
them:

1. `project.godot`. The plugin is enabled, the two `UTFKct*` autoloads come
   before the game's own, and the `[utfpr_kinect]` section pins the profile
   and bridge config paths and the UI theme.
2. `ui/boot.gd`. The first scene installs the F1 debug overlay, connects its
   F2 signal to calibration, loads the saved profile, and opens calibration or
   the game depending on `has_saved_profile()`.
3. `autoload/scene_manager.gd`. Module screens never change scenes. Calibration
   emits `finished` and the lobby emits `closed`; `connect_screen()` routes both
   back to Energy Slice.
4. `autoload/localization_manager.gd` and `autoload/audio_manager.gd`. They
   install the `UTFKctHost` hooks, so module screens speak with the game's
   words, voice and sound effects.
5. `ui/settings_host.gd` and `ui/game_settings_pages.gd`. The module's settings
   panel is hosted in a game scene, which adds its own tiles and pages to it.
6. `minigames/energy_slice/energy_slice.gd`. Gameplay reads
   `get_pointer_ids()`, `get_hand_cursor()` and `is_hand_tracked()` for every
   hand, the roster for who may pause, and `get_shadow_frame()` for the body
   shadows. It never names a sensor.
7. `tests/test_module_boundary.gd`. Fails when a module source names a game
   autoload or a path outside the addon, so the module stays reusable.

`addons/utfpr_kinect/examples/four_corners/` is the smaller example: one
scene, no autoloads of its own.

## Tests

Each suite is a headless `SceneTree` script and exits 0 on success.
`tests/run_tests.sh` and `tests/run_tests.ps1` import the project once and run
every suite below with `user://` redirected, so saved profiles stay untouched:

```bash
GODOT=/path/to/godot tests/run_tests.sh
GODOT=/path/to/godot tests/run_tests.sh test_lobby.gd test_shadow_receiver.gd
```

The game's own suites live in `tests/`:

```bash
godot --headless --path . --script tests/test_energy_slice.gd
godot --headless --path . --script tests/test_energy_slice_multiplayer.gd
godot --headless --path . --script tests/test_calibration_flow.gd
godot --headless --path . --script tests/test_ui.gd
godot --headless --path . --script tests/test_audio.gd
godot --headless --path . --script tests/test_localization.gd
godot --headless --path . --script tests/test_input.gd
godot --headless --path . --script tests/test_lobby.gd
godot --headless --path . --script tests/test_shadow_gameplay.gd
godot --headless --path . --script tests/test_module_boundary.gd
```

The module's suites live in `addons/utfpr_kinect/tests/` and run from this
project too:

```bash
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_module_screens.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_hand_motion_filter.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_four_corners.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_bridge_supervisor.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_mouse_control.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_multiplayer.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_multiplayer_receiver.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_shadow_receiver.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_player_cursors.gd
```

`addons/utfpr_kinect/tests/run_tests.ps1` runs the same suites in a bare
host project with no game, which is how the module repository tests itself.
`test_bridge_integration.gd` there needs SimBridge running first.
`smoke_bridge_supervisor.gd` launches SimBridge and runs on Windows only; its
header gives the command line.

## Calibration

Calibration asks you to reach as far left as is comfortable with your left
hand, as far right with your right hand, then up and down with both hands.
Each edge is read from the hand it names, so the two hands never get mixed up.
If one hand never shows up, the other one fills in after a few seconds, so
one arm is enough. Whatever range you show becomes the full play area.
Someone who can move ten centimetres gets the same reach in the game as someone
who can move eighty. The measurement is relative to your own shoulders, so it
does not matter where you sit, how tall you are, or which Kinect generation is
watching.

Each step shows its number. After you hold still at one edge, the next step
waits until you move that step's hand toward the new edge, so a hand left at
the old edge cannot record the next limit.

## Sound and voice

Cuts, mistakes and a returned life each have a sound. Calibration speaks its
prompts. When no recorded voice file exists for a line, the operating system's
text-to-speech voice reads it, picked to match the line's language where the
system has one. To use a human recording instead, drop a file named after the
line's id (for example `assets/audio/narration/calibrate_left.ogg`) into
`assets/audio/narration/`. It replaces the synthesized voice for that line with
no code change. The sound files and their sources are listed in
`docs/ASSETS.md`.

## Languages

The game ships in English, German and Brazilian Portuguese. Every word on
screen and every spoken line comes from a JSON file in `locales/`. `en.json` is
the authoritative key set. To add a language, copy `en.json`, translate the
values, keep every key, and save it as `locales/<code>.json`. The game picks the
file up by its name, and `tests/test_localization.gd` fails if the key sets
differ.

A key missing from the chosen language falls back to the English value. A key
missing from every file shows the key itself and is logged once.

Change language on the second settings page by holding your hand on the
language tile, then on your language, which the picker lists in its own words.
The choice is saved to
`user://profile.cfg` (section `profile`, key `locale`). With nothing saved, the
game starts in Brazilian Portuguese. Locales that need CJK or right-to-left
scripts need a font added first.
