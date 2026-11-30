[Português](Testes)

Every suite is a headless `SceneTree` script that exits 0 when it passes. No
CI runs them, so run them yourself before you push.

## Run everything

```bash
GODOT=/path/to/godot tests/run_tests.sh
```

```powershell
./tests/run_tests.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
```

Point `GODOT` or `-Godot` at the Godot 4.7 console executable. The runner:

1. imports the project once,
2. runs every `tests/test_*.gd` and `addons/utfpr_kinect/tests/test_*.gd`,
3. points `APPDATA`, and `XDG_DATA_HOME` on Linux, at a temporary folder, so
   `user://` files never touch your real profile,
4. deletes that folder when every suite passes, or keeps it with the logs when
   one fails.

A suite passes when it exits 0 and prints no `SCRIPT ERROR` line. The runner
exits 0 when every suite passes, 1 when any fails, and 2 when it cannot find
Godot.

## Run some suites

```bash
GODOT=/path/to/godot tests/run_tests.sh test_lobby.gd test_shadow_receiver.gd
GODOT=/path/to/godot tests/run_tests.sh --keep test_ui.gd
```

```powershell
./tests/run_tests.ps1 -Suite test_lobby.gd, test_shadow_receiver.gd -Keep
```

`--keep` and `-Keep` keep the temporary folder and logs even when everything
passes.

To run one suite without the runner:

```bash
godot --headless --path . --script tests/test_energy_slice.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_four_corners.gd
```

## The suites

The game has 17 suites in `tests/`:

- `test_energy_slice.gd`
- `test_energy_slice_multiplayer.gd`
- `test_sort_it.gd`
- `test_plant_city.gd`
- `test_traffic.gd`
- `test_ecobot.gd`
- `test_salvar_e_descartar.gd`
- `test_hub.gd`
- `test_navigation.gd`
- `test_calibration_flow.gd`
- `test_ui.gd`
- `test_audio.gd`
- `test_localization.gd`
- `test_input.gd`
- `test_lobby.gd`
- `test_shadow_gameplay.gd`
- `test_module_boundary.gd`

The module has 12 more in `addons/utfpr_kinect/tests/`, and they run from this
project too:

- `test_module_screens.gd`
- `test_hand_motion_filter.gd`
- `test_four_corners.gd`
- `test_bridge_supervisor.gd`
- `test_mouse_control.gd`
- `test_multiplayer.gd`
- `test_multiplayer_receiver.gd`
- `test_shadow_receiver.gd`
- `test_player_cursors.gd`
- `test_hand_states.gd`
- `test_bridge_unpacker.gd`
- `test_input_regressions.gd`

`test_navigation.gd` walks every registered game through its hub tile, its
Settings button and back, and its Games button to the hub.

`test_module_boundary.gd` is worth knowing about. It fails when a module
source names a game autoload or a path outside the addon, which keeps the
module reusable in other games.

## Suites the runner skips

- `test_bridge_integration.gd` needs SimBridge running first.
- `smoke_bridge_supervisor.gd` launches SimBridge itself and runs on Windows
  only. Its header gives the command line.

The module repository tests itself with `addons/utfpr_kinect/tests/run_tests.ps1`,
which runs the same suites in a bare host project with no game.

## Checks before a release

From [ARCHITECTURE.md, "Verification"](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md):

- `godot --headless --path . --quit` imports with no script errors.
- A round of every minigame is playable from start to end with mouse and
  keyboard alone, and with hand states turned off.
- SimBridge drives the game with the sensor adapters selected.
- Every suite above exits 0.
