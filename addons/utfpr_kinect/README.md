# UTFPR Kinect

A Godot 4 addon that turns a Kinect into accessible body input. It reads a
Kinect v1 or v2 through a small bridge process, smooths the joints, and gives
your scenes one 0..1 hand position per hand, scaled to each player's own
calibrated reach. Someone who can move a hand ten centimetres gets the same
play area as someone who can move eighty.

It also ships the screens most Kinect games need: calibration, a settings
panel that works with one hand, dwell buttons, per-player cursors, a Play
together lobby for up to six players, and an F1 debug overlay. With no sensor
attached, the mouse and keyboard take over, so you can build and test a scene
on any machine.

Energy Slice, the game this module was built for, lives in the KinectGame
repository. It is the largest working example of every hook below.

## Requirements

- Godot 4.7 or newer. The tests run on 4.7.2.
- Windows, to run the real bridges. On other systems the module still loads
  and the mouse adapter drives everything.
- To play with a sensor, the Kinect for Windows Runtime for your sensor:
  1.8 for a Kinect v1, 2.0 for a Kinect v2. The runtime installs
  `Microsoft.Kinect.dll`, so the addon does not ship it.
- To rebuild a bridge, the .NET SDK and the matching Kinect for Windows SDK
  (1.8 or 2.0). Nobody needs an SDK just to use the addon.

## Install

As a git submodule:

```bash
git submodule add <url-of-this-repository> addons/utfpr_kinect
git submodule update --init
```

A clone of a game that already uses the submodule needs
`git clone --recurse-submodules`, or `git submodule update --init` after a
plain clone. Without it, `addons/utfpr_kinect/` is an empty folder and the
project fails to load the autoloads.

As a copy: put this folder at `addons/utfpr_kinect/` in your project. The path
matters, because the module's scenes and defaults use
`res://addons/utfpr_kinect/`.

### How KinectGame points at this repository

KinectGame's `.gitmodules` sets the submodule url to `../utfpr_kinect.git`, a
path relative to KinectGame's own remote. Once both repositories sit next to
each other on the same host, a fresh clone finds the module with no edits.

On the machine where the split happened, `.git/config` in KinectGame points the
submodule at the local folder `C:/Users/Lucas/Desktop/utfpr_kinect` instead,
because neither repository has a remote yet. Git reads `.git/config` first, so
local work keeps going. After pushing both repositories, run
`git submodule sync` to copy the relative url into `.git/config`.

Git refuses local file urls for submodules by default. Add or update the
submodule from a local folder with
`git -c protocol.file.allow=always submodule update --init`.

## Enable the plugin

Open Project > Project Settings > Plugins and enable UTFPR Kinect. That adds
the autoloads `UTFKctAccessibilityManager` and `UTFKctInputManager`, in that
order, the debug and calibration input actions, and the `utfpr_kinect/`
project settings. Disabling it removes the autoloads and keeps the rest.
`docs/KINECT_INTEGRATION.md` lists exactly what the plugin adds.

## Settings

Every setting lives under `utfpr_kinect/` in Project Settings and has a
working default: where the profile and bridge config are saved, the bridge
folder, the UDP port, bridge autostart and variant, the multiplayer seat
count, join mode and cursor mode, and the UI theme. The full table is in
`docs/KINECT_INTEGRATION.md`, under "Project settings".

## Hooks

The module never names your game. Module screens ask `UTFKctHost`
(`core/host.gd`) for words, narration and sounds, and your game replaces each
hook with `UTFKctHost.set_hook(hook, callable)`:

- `HOOK_TEXT` and `HOOK_HAS_TEXT`. By default the module reads its own tables
  in `locales/` (English, German and Brazilian Portuguese).
- `HOOK_PLAY_INSTRUCTION` and `HOOK_STOP_INSTRUCTION`, silent by default.
  Narration ids are semantic, such as `calibrate_left` or `lobby_raise_p2`.
  `UTFKctHost.narration_text(id)` returns the words the screen shows for that
  id, so a text-to-speech hook can say exactly what is on screen.
- `HOOK_SET_NARRATION_ENABLED`. No module screen calls it yet. A game with its
  own voice toggle calls it, or ignores it.
- `HOOK_PLAY_SFX`, silent by default.

Screens never change scenes. Each one emits a signal, such as `finished` on
calibration or `closed` on the lobby, and your game decides where to go.
`docs/KINECT_INTEGRATION.md` has the hook table, the signal table and examples.

## Ready-made screens

| Scene | Class | What it is |
| --- | --- | --- |
| `ui/calibration.tscn` | `UTFKctCalibrationUI` | Measures the player's reach left, right, up and down. One arm is enough. |
| `ui/accessibility_ui.tscn` | `UTFKctAccessibilityUI` | Settings panel driven by holding a hand still. Games add tiles and pages to it. |
| `ui/lobby.tscn` | `UTFKctPlayLobby` | Play together lobby. Players raise a hand in turn to take a seat. |
| `ui/cursor.tscn` | `UTFKctHandCursor` | A hand cursor with a dwell ring. |
| `ui/debug_overlay.gd` | `UTFKctDebugOverlay` | F1 shows live input state. F2 emits `recalibrate_requested`. |
| `examples/four_corners/four_corners.tscn` | | A small game to copy from: touch four corners with each hand. |

`UTFKctDwellTile` and `UTFKctDwellProgress` are the building blocks the
screens use for their buttons. The default look is
`ui/theme/utfpr_kinect_theme.tres`. Set `utfpr_kinect/ui/theme` to use your
own.

## Multiplayer

With a Kinect v2 the module tracks up to six bodies. The lobby seats players,
each seated player gets a coloured cursor on menus, and any of them can press
a dwell button. Every single-player call, such as `get_hand_*`, follows the
lead seat, so a game written for one player keeps working. With multiplayer
off, nothing changes for a single player. `docs/MULTIPLAYER.md` covers the
roster, the lobby, per-player pointers and what is still missing.

## Bridges

The game never links a Kinect SDK. A separate bridge process reads the sensor
and sends JSON over loopback UDP to `UTFKctInputManager`, which starts the
bridge for you.

```
bridge/
  KinectV1Bridge/   source, .NET Framework 4.8 x86, Kinect SDK 1.8
  KinectV2Bridge/   source, .NET Framework 4.8 x64, Kinect SDK 2.0
  SimBridge/        source, .NET 7, a fake sensor for testing
  prebuilt/         committed Release builds of all three
  build.ps1         rebuilds prebuilt/
  build.cmd         the same, from cmd
```

In the editor, the supervisor looks for each bridge in this order and runs the
first one it finds:

1. `bridge/<Name>/bin/Release/<tfm>/<Name>.exe`, your own Release build
2. `bridge/<Name>/bin/Debug/<tfm>/<Name>.exe`
3. `bridge/prebuilt/<Name>/<Name>.exe`, the committed build
4. `bridge/<Name>/<Name>.exe`

A path in `bridge.cfg` (`exe_path`) or `--bridge-path` on the command line
beats all of these. `bridge/` has a `.gdignore`, so Godot never imports it.

### Prebuilt bridges

`bridge/prebuilt/` holds Release builds of SimBridge, KinectV1Bridge and
KinectV2Bridge, so a fresh checkout runs without the .NET SDK or a Kinect SDK.
`Microsoft.Kinect.dll` is not there. The Kinect runtime puts it in the global
assembly cache, and Microsoft does not list it as redistributable. A sensor
bridge started without the runtime prints which runtime to install and exits.
SimBridge needs a .NET 7 or newer runtime.

To rebuild them after changing a bridge:

```
bridge\build.cmd
bridge\build.cmd -Bridge KinectV2Bridge
bridge\build.cmd -KinectSdk10Dir "C:\Program Files\Microsoft SDKs\Kinect\v1.8"
```

The script builds in Release and replaces `prebuilt/<Name>/`. It reads the SDK
folders from `KINECTSDK10_DIR` and `KINECTSDK20_DIR` unless you pass them. A
bridge whose SDK is missing is skipped with an error, and the script exits 1.
Commit the new files in `prebuilt/` afterwards.

### Exporting a game

Godot does not export `bridge/`. After exporting, copy
`bridge/prebuilt/<Name>/` to `bridge/<Name>/` next to the game executable, for
every bridge you want to ship. The exported game looks there first.
`bridge/README.md` has the export layout, the bridge command-line flags and
the hardware notes.

The module's tests are exported with the game unless you exclude them. Add
`addons/utfpr_kinect/tests/*` to the export preset's exclude filter.

## Tests

The suites in `tests/` are headless `SceneTree` scripts. This repository has
no `project.godot`, so the runner copies the addon into a temporary host
project, enables the plugin there, imports, and runs every suite:

```powershell
$env:GODOT = "C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
tests\run_tests.ps1
tests\run_tests.ps1 -Suite test_four_corners -Keep
```

```bash
GODOT=/path/to/godot tests/run_tests.sh
```

A suite fails on a nonzero exit code or any `SCRIPT ERROR` line. `-Keep` (or
`--keep`) leaves the host project in place for a closer look. The runner
imports twice, because the first import in a fresh project sometimes crashes
in Godot while importing the font.

Two scripts stay out of the runner. `test_bridge_integration.gd` needs
SimBridge running first, and `smoke_bridge_supervisor.gd` launches SimBridge
itself. Each one's header has its command line.

From a game that uses the module, run any suite directly:

```bash
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_four_corners.gd
```

## Documentation

- `docs/KINECT_INTEGRATION.md`: adding the module to a game and building a
  Kinect scene, with a walkthrough of the four corners example.
- `docs/MULTIPLAYER.md`: the roster, the lobby and per-player pointers.
- `docs/PROTOCOL.md`: the UDP wire format between a bridge and the game.
- `bridge/README.md`: building, running and exporting each bridge.

## License

This repository has no license file yet, so no reuse terms are granted. The
third-party fonts, icons and panels keep their own licences, which sit next to
them under `ui/theme/` and `assets/`.
