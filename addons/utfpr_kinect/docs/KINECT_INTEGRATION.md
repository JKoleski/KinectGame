# Kinect integration guide

This guide is for a Godot developer who wants to build a new scene driven by a
Kinect. It covers the sensor setup, how the game starts the bridge, how to work
without a sensor, the `UTFKctInputManager` calls a scene uses, calibration, and
debugging. It ends with a walkthrough of `addons/utfpr_kinect/examples/four_corners/`, a small
scene you can copy from.

The related documents go deeper on single topics:

- `addons/utfpr_kinect/bridge/README.md`: building and running each bridge, per-variant flags,
  and what has been verified on hardware.
- `addons/utfpr_kinect/docs/PROTOCOL.md`: the UDP wire format between a bridge and the game.
- `docs/ARCHITECTURE.md` and `docs/CONTRACTS.md` in the KinectGame repository:
  layers, the folder map, and every public class, signal, and method.

Where this guide says "this game", it means Energy Slice, the game in the
KinectGame repository that uses the module.

## How the pieces fit

The game never links a Kinect SDK. A separate bridge process reads the sensor
and sends joints to the game as JSON over loopback UDP, port 27015 by default
(`utfpr_kinect/bridge/udp_port`). On the
Godot side the chain looks like this:

```
bridge process -> input adapter -> UTFKctInputManager -> UTFKctAccessibilityManager -> your scene
```

- A bridge (`addons/utfpr_kinect/bridge/KinectV1Bridge`, `addons/utfpr_kinect/bridge/KinectV2Bridge`, or
  `addons/utfpr_kinect/bridge/SimBridge`) announces which sensor generation it is and streams
  eleven joints in metres.
- An adapter in `addons/utfpr_kinect/core/adapters/` turns the datagrams into a
  `UTFKctPlayerInputState`. `kinect_v1_adapter.gd` and `kinect_v2_adapter.gd` share
  `kinect_bridge_adapter.gd`. `mouse_keyboard_adapter.gd` is the fallback.
- `UTFKctInputManager` (`addons/utfpr_kinect/core/input_manager.gd`) picks the highest-priority
  adapter that has a live source, filters the joints, and runs the gestures.
  A Kinect adapter has priority 100 and the mouse adapter 0.
- `UTFKctAccessibilityManager` turns metres into a 0..1 position using the player's
  calibrated reach.

Your scene talks to `UTFKctInputManager` only. It gets the same numbers from a v1
sensor, a v2 sensor, SimBridge, or the mouse, so you do not write a branch per
device.

## Prerequisites

You need Godot 4.7.2 or newer for the game. To build the bridges you need the
.NET SDK (`dotnet`). The sensor bridges target .NET Framework 4.8 and SimBridge
targets .NET 7.

| Sensor | SDK | Notes |
| --- | --- | --- |
| Kinect v1 (Xbox 360 or Kinect for Windows) | Kinect for Windows SDK 1.8 | The installer sets `KINECTSDK10_DIR`. Near mode (`--near`) needs a Kinect for Windows sensor. |
| Kinect v2 (Xbox One with adapter, or Kinect for Windows v2) | Kinect for Windows SDK 2.0 | The installer sets `KINECTSDK20_DIR`. Needs a USB 3.0 port and the KinectMonitor service. |

Install one SDK at a time on a machine that runs a sensor. With both runtimes
present the sensor can bind to the wrong driver, and the SDK then reports no
sensor while Device Manager shows it as healthy.

The addon ships prebuilt bridges in `addons/utfpr_kinect/bridge/prebuilt/`,
so you only need the SDK runtime to play and the full SDK to rebuild. To build
a bridge yourself, in Release:

```
dotnet build addons/utfpr_kinect/bridge/KinectV2Bridge -c Release
dotnet build addons/utfpr_kinect/bridge/KinectV1Bridge -c Release
dotnet build addons/utfpr_kinect/bridge/SimBridge -c Release
```

Each sensor project checks for its SDK first and fails with a readable message
when the SDK is missing. `addons/utfpr_kinect/bridge/README.md` has the full build notes, the
export layout, and the list of hardware checks that are still open.

## Add the module to a game

The module lives in `addons/utfpr_kinect/` and names nothing outside that
folder. This game's `tests/test_module_boundary.gd` scans every `.gd`,
`.tscn`, and `.tres` in the addon for the game's autoloads and for `res://`
paths outside the addon. `addons/utfpr_kinect/tests/test_module_screens.gd`
builds the calibration, lobby, cursor, and settings scenes with no host hooks
set.

### Enable the plugin

1. Add `addons/utfpr_kinect/` to your project, as a git submodule or a copy.
   The module README covers both.
2. Open **Project > Project Settings > Plugins** and enable **UTFPR Kinect**.

Enabling the plugin does three things and saves `project.godot`:

- It adds the autoloads `UTFKctAccessibilityManager` and `UTFKctInputManager`,
  in that order. The input manager reads the profile in its own `_ready()`, so
  the accessibility manager must load first. If a project already lists the
  input manager first, enabling the plugin moves it after the other.
- It adds the input actions `debug_swipe_left` (A, Left), `debug_swipe_right`
  (D, Right), `debug_toggle_overlay` (F1), `debug_recalibrate` (F2), and
  `calibration_skip` (Space, Enter). An action your project already has keeps
  your bindings. The module checks `InputMap.has_action()` before every read,
  so a missing action only turns that key off.
- It registers the `utfpr_kinect/` project settings below, with their defaults
  and inspector hints.

Disabling the plugin removes the two autoloads when they still point at the
addon. It leaves the input actions and the settings in place.

### Project settings

Every setting lives under `utfpr_kinect/` in Project Settings.
`UTFKctSettings` (`addons/utfpr_kinect/core/settings.gd`) reads each one with
`ProjectSettings.get_setting(name, default)`, so a project that never enabled
the plugin still gets the defaults.

| Setting | Default | What it controls |
| --- | --- | --- |
| `storage/profile_path` | `user://utfpr_kinect/profile.cfg` | Where the comfort profile is saved. |
| `storage/bridge_config_path` | `user://utfpr_kinect/bridge.cfg` | Where the bridge and multiplayer settings are saved. |
| `bridge/editor_root` | `addons/utfpr_kinect/bridge` | The bridge folder when running from the editor. |
| `bridge/export_subfolder` | `bridge` | The bridge folder next to an exported executable. |
| `bridge/udp_port` | `27015` | The loopback port the game listens on and passes to the bridge. |
| `bridge/autostart` | `true` | Whether the supervisor launches a bridge at startup. `bridge.cfg` overrides it. |
| `bridge/default_variant` | `auto` | `auto`, `v2`, `v1`, or `sim`. `bridge.cfg` overrides it. |
| `multiplayer/max_players` | `6` | Seats in the roster, 1 to 6. |
| `multiplayer/join_mode` | `raise_hand` | `raise_hand`, `stand_still`, or `either`. `bridge.cfg` overrides it. |
| `multiplayer/cursor_mode` | `follow` | `follow` or `both_hands`. `bridge.cfg` overrides it. |
| `ui/theme` | `res://addons/utfpr_kinect/ui/theme/utfpr_kinect_theme.tres` | The theme the module screens apply. Empty means no theme of their own. |

The module creates the parent folder of each storage path when it saves. This
game pins the old locations so existing saves keep working:

```
[utfpr_kinect]

storage/profile_path="user://profile.cfg"
storage/bridge_config_path="user://bridge.cfg"
ui/theme="res://assets/ui/theme/game_theme.tres"
```

### Give the module words, a voice, and sounds

Module screens call the static functions on `UTFKctHost`
(`addons/utfpr_kinect/core/host.gd`). Each one runs a hook your game can
replace with `UTFKctHost.set_hook(hook, callable)`:

| Hook | Called as | Default |
| --- | --- | --- |
| `HOOK_TEXT` | `text(key) -> String` | The module tables in `addons/utfpr_kinect/locales/<code>.json`: the current language, then English, then the key. |
| `HOOK_HAS_TEXT` | `has_text(key) -> bool` | Whether those tables have the key. |
| `HOOK_PLAY_INSTRUCTION` | `play_instruction(id)` | Silent. |
| `HOOK_STOP_INSTRUCTION` | `stop_instruction()` | Silent. |
| `HOOK_SET_NARRATION_ENABLED` | `set_narration_enabled(on)` | Nothing. |
| `HOOK_PLAY_SFX` | `play_sfx(id)` | Silent. |

Narration ids are semantic, for example `calibrate_left` and
`lobby_raise_p2`. `UTFKctHost.NARRATION_KEYS` maps every id the calibration
screen and the lobby narrate to the text key that screen shows, and
`UTFKctHost.narration_text(id)` returns those words through your text hook. A
hook that speaks `narration_text(id)` says exactly what is on screen. Your hook
can still say something else for an id, or play a recording.

The default text hook follows `TranslationServer.get_locale()`, mapped to
`en`, `pt-br`, or `de`. To pin a language, call `UTFKctHost.set_locale(code)`.
If your game has its own language switch, call
`UTFKctHost.notify_locale_changed(code)` after the switch. Open module screens
listen to `UTFKctHost.events.locale_changed` and re-read their words.

This game sets the hooks in two autoloads. `LocalizationManager` merges the
module tables under its own `locales/<code>.json`, so a game key overrides the
module's words for that key, and then sets `HOOK_TEXT` and `HOOK_HAS_TEXT`.
`AudioManager` sets the narration and sound hooks. Its id map,
`data/narration_texts.gd`, falls back to `UTFKctHost.narration_key(id)`, so the
game only lists ids of its own or ones it wants to say differently.

```gdscript
UTFKctHost.set_hook(UTFKctHost.HOOK_TEXT, LocalizationManager.text)
UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_INSTRUCTION, AudioManager.play_instruction)
```

### Decide where each screen goes next

Module screens never change scenes. Each one emits a signal, and your game
connects it:

| Screen | Signal | When |
| --- | --- | --- |
| `UTFKctCalibrationUI` (`ui/calibration.tscn`) | `finished(skipped: bool)` | After the profile is saved. `skipped` is true for Space or Enter. |
| `UTFKctPlayLobby` (`ui/lobby.tscn`) | `closed(start: bool)` | After the lobby session is closed. Start keeps the seats, Back frees them. |
| `UTFKctAccessibilityUI` (`ui/accessibility_ui.tscn`) | `closed()` | The player picked Done. |
| `UTFKctAccessibilityUI` | `calibration_requested()` | The player picked the calibrate tile. |
| `UTFKctAccessibilityUI` | `defaults_restored()` | The reset tile put the module profile back to defaults. Reset your own settings here. |
| `UTFKctDebugOverlay` | `recalibrate_requested()` | F2 was pressed. |

In this game, `SceneManager.connect_screen()` routes calibration and the lobby
back to Energy Slice after every scene change, `ui/settings_host.gd` connects
the settings panel, and `ui/boot.gd` connects F2 to
`SceneManager.open_calibration()`.

If nothing is connected when calibration finishes or the lobby closes, for
example when you run `calibration.tscn` on its own with F6, the screen stays
put and logs one warning that names the signal to connect.

To add rows to the debug overlay, register a block. The callable returns a
`Dictionary` of label to value and runs on every refresh:

```gdscript
UTFKctDebugOverlay.add_section("SESSION", func() -> Dictionary:
	return {"best score": str(best_score)})
```

### Store the profile

`UTFKctAccessibilityManager.load_profile()` reads the profile from
`storage/profile_path` and makes it active. `save_profile()` writes the active
one. `has_saved_profile()` tells a first run from a later one. The profile
holds only the module's settings: the four reach limits, `input_smoothing`,
`smoothing_chosen`, `dwell_duration`, `swipe_threshold`, `swipe_max_duration`,
`dead_zone`, `movement_sensitivity`, `seated_mode`, and `reduced_motion`.

A save keeps keys the module does not read, so a game can share the file. It
drops the retired keys `preferred_hand`, `auto_hand`, and `timers_enabled`.

While no file exists at `storage/profile_path`, the module reads
`user://profile.cfg`, where builds before the module split saved the profile.
Changing the path therefore keeps an existing player's calibration. The next
save writes the new path and leaves the old file alone.

### Change the look

Set `utfpr_kinect/ui/theme` to your own theme. The module screens read these
type variations and colours, so your theme needs all of them:

- Tiles: `TileSetting`, `TileNav`, `TilePrimary`, `TileChoice`, with the
  `selected`, `focus`, and `waiting` styleboxes and the `charge` and
  `charge_track` colours.
- Labels: `TileTitleLabel`, `TileValueLabel`, `CaptionLabel`, `NavLabel`,
  `PrimaryLabel`, `AccentLabel`, `ScreenTitleLabel`, `BodyLabel`,
  `HeadingLabel`, and `PageLabel`.
- Chips and panels: `ChipOn`, `ChipOff`, `ChipOnLabel`, `ChipOffLabel`,
  `Card`, and `DwellBar`.
- Colours of the `GameColors` type: `text`, `text_dark`, `text_soft`,
  `accent`, `ok`, `background`, and `background_glow`.

`addons/utfpr_kinect/ui/theme/utfpr_kinect_theme.tres` has every one and is a
working starting point. A screen whose own `theme` is already set keeps it.
If the path does not load as a theme, the module logs one warning and uses its
own theme. To have the module screens inherit your project theme instead, set
`utfpr_kinect/ui/theme` to an empty string.

### Add your own settings

The settings panel owns two pages. A game adds tiles to them and adds pages of
its own:

```gdscript
var panel := $Panel as UTFKctAccessibilityUI
var look := panel.add_page(&"ui.accessibility.subtitle_look", 2)
panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
	"id": &"acc_look", "role": &"action", "icon": "res://icons/leaf.svg",
	"opens_page": look,
})
panel.add_tile(look, {
	"id": &"acc_trail", "role": &"setting", "icon": "res://icons/comet.svg",
	"state": func() -> Dictionary: return {"label": trail_name(), "index": trail},
	"choices": trail_choices,
	"choose": set_trail,
})
```

`add_tile(page, entry, position)` puts the tile at grid `position`, or at the
end with `-1`. A host page gets its own back and Done tiles, and its back tile
returns to the page that opened it. The page cue counts module and host pages
together. The `entry` keys:

| Key | Role | Meaning |
| --- | --- | --- |
| `id` | all | Unique id. The tile node is `Tile_<id>`. |
| `role` | all | `setting` opens a picker, `toggle` flips on one hold, `action` does one thing. |
| `icon` | all | Full `res://` path, or a file name from the module's icon folder. |
| `title_key` | all | Title text key. Default: `ui.accessibility.tiles.<id>`. |
| `note_key` | toggle | Line under the title. |
| `toggle_keys` | toggle | `[on_key, off_key]`. Default: On and Off. |
| `value` | toggle | `Callable() -> bool`. |
| `toggle` | toggle | `Callable()` that flips and saves the value. |
| `explain_key` | setting | Line under the picker title. |
| `state` | setting | `Callable() -> Dictionary` with `label`, `index`, and an optional `detail`. |
| `choices` | setting | `Callable() -> Array` of `{name, detail, visual}`. `visual` is an optional `Control` drawn above the name. |
| `choose` | setting | `Callable(index)` that applies and saves the choice. |
| `activate` | action | `Callable()`. |
| `opens_page` | action | A page index from `add_page()`, instead of `activate`. |

This game adds its language picker, its voice toggle, and its look page in
`ui/game_settings_pages.gd`.

## How the bridge starts

You do not start a bridge by hand. `UTFKctInputManager` creates a bridge supervisor
(`addons/utfpr_kinect/core/bridge_supervisor.gd`) in its `_ready()`. Because `UTFKctInputManager` is an
autoload, the supervisor runs for every scene, including a scene you start
directly with F6 in the editor.

At startup the supervisor:

1. Listens for 1.2 s. If datagrams already arrive, it adopts that bridge and
   leaves it alone.
2. Otherwise it launches a bridge. With the `auto` variant it tries the v2
   bridge first. When that exits without sending anything, as it does with no
   sensor attached, the next attempt uses the v1 bridge.
3. Restarts a bridge that exits or goes silent for 3 s, with a delay of 1, 2,
   4, 8, and then 15 s between attempts.
4. Stops the bridge when the game quits.

From the editor, the supervisor looks for
`addons/utfpr_kinect/bridge/<Name>/bin/Release/<framework>/<Name>.exe`, then the `Debug` folder.
An exported game looks beside its own executable. `addons/utfpr_kinect/bridge/README.md` lists the
exact search order.

The supervisor is off in a headless run, so tests never launch a bridge.

### Command-line arguments

Put these game arguments after `--`:

| Argument | Effect |
| --- | --- |
| `--no-bridge` | Do not launch a bridge this run. |
| `--bridge` | Launch a bridge even in a headless run. |
| `--bridge-variant=<auto, v2, v1, sim>` | Use this bridge for this run. |
| `--bridge-path=<file>` | Use this executable for this run. |
| `--bridge-verbose` | Pass `--verbose` to the bridge for this run. |
| `--bridge-players=<1..6>` | Players SimBridge simulates in multiplayer (`--players N`). Saved as `sim_players`. Left out when the extra args hold `--intruder` or `--motion lost`, which SimBridge will not combine with it. |
| `--multiplayer`, `--no-multiplayer` | Turn the player roster on or off for this run. On, bridges also get `--multi`. |
| `--join-mode=<raise_hand, stand_still, either>` | How a new player joins, for this run. |
| `--max-players=<1..6>` | Most players at once, for this run. The device count caps it too. |

For example, to run the four corners example with SimBridge:

```
godot --path . res://addons/utfpr_kinect/examples/four_corners/four_corners.tscn -- --bridge-variant=sim
```

The debug overlay saves its settings to the bridge config file
(`utfpr_kinect/storage/bridge_config_path`, `user://bridge.cfg` in this game) in the `[bridge]`
section: `autostart`, `auto_restart`, `variant`, `mask_size`, `verbose`,
`exe_path`, `extra_args`, and `sim_players`. The `[multiplayer]` section holds
`enabled` and `join_mode`, written by F11 and Shift+F11. Each key writes only
its own setting, so a command-line override is never saved by accident. The
supervisor appends `extra_args` to the bridge
command line, for example `--hand left --motion sweep` for SimBridge. Set
`autostart` to false on a machine that only uses the mouse.

## Work without a sensor

You have two options, and both reach your scene through the same
`UTFKctInputManager` calls.

### The mouse and keyboard adapter

`mouse_keyboard_adapter.gd` is always available, so it takes over whenever no
bridge streams. It builds a synthetic upper body in metres from the pointer
position and sends it through the normal pipeline. Calibration, filtering,
dwell, and swipes all run on it.

Know its limits before you rely on it:

- The pointer drives the right arm only. The left arm hangs at the side, and
  rises above the head while the left mouse button is held. That raise exists
  only for the multiplayer join rule. With the mouse only `&"right"` is ever
  tracked (`is_hand_tracked(&"left")` stays false), and the left hand never
  gets a cursor.
- The synthetic head sits 6 cm above the highest point the pointing hand
  reaches (`HEAD_CLEARANCE`), so the pointer never counts as a raised hand,
  even in the top strip of the window.
  A scene that needs a left hand has to offer its own stand-in. The four
  corners example uses Tab for that.
- With no Kinect connected the player is always tracked, so `player_lost`
  never fires.
- `A` or Left arrow and `D` or Right arrow (the `debug_swipe_left` and
  `debug_swipe_right` actions) move the synthetic hand sideways fast enough to
  fire a swipe.
- There is no silhouette.

### The mouse with a Kinect connected

When a Kinect adapter is active, `UTFKctInputManager` hands control between the
sensor and the mouse. `get_control_state()` returns `CONTROL_KINECT` or
`CONTROL_MOUSE`, and `control_state_changed` fires on every change.

- KINECT starts when a tracked body has at least one TRACKED hand and the
  mouse has not moved or clicked for `CONTROL_MOUSE_STILL_SECONDS` (1.5 s).
  The OS cursor is hidden. Every mouse event is swallowed in
  `UTFKctInputManager._input`, so no Control and no `_unhandled_input` sees it.
- KINECT ends when no Kinect hand has been on screen for
  `CONTROL_HANDS_GONE_SECONDS` (1 s), on any mouse button press, or when the
  mouse travels `CONTROL_MOUSE_TRAVEL_FRACTION` (4%) of the viewport diagonal
  within `CONTROL_MOUSE_TRAVEL_WINDOW_SECONDS` (0.5 s). A desk bump moves a
  few pixels and does not count. The click that takes control is swallowed.
- In MOUSE the mouse adapter drives the cursors and `get_active_source()`
  returns `&"mouse_keyboard"`. The Kinect adapter stays active, so the roster
  keeps reading Kinect bodies and `get_roster_source()` still names the
  sensor. Seats survive a hand-off in both directions. A seat drops only
  through the roster's own lost-player timing, or when the bridge goes away.
- If control falls to the mouse without anyone touching it, nobody is
  tracked until the mouse moves or clicks. That happens when the Kinect player
  has been gone for 1 s, or when a Kinect has just connected. Any motion
  counts here, with no travel threshold. Until then `is_player_tracked()` is
  false, no cursor is drawn, nothing can be pressed, and calibration takes no
  sample. This matches a Kinect with nobody in front of it. Taking control on
  purpose (a click, or real travel while hands are on screen) tracks the mouse
  at once.
- With no Kinect connected, control is always MOUSE and nothing changes.

`_input` runs in reverse tree order, so a scene's own `_input` sees a mouse
event before `UTFKctInputManager` swallows it. If your scene reads mouse buttons in
`_input`, check `UTFKctInputManager.is_mouse_ignored()` first. Energy Slice does
this for its drag blade.

### SimBridge

SimBridge sends a synthetic seated skeleton over the real protocol, so the
Kinect adapter path runs with no sensor. Start it with
`-- --bridge-variant=sim`, press F7 in the debug overlay until the variant
reads `sim`, or run it yourself before the game:

```
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --motion sweep
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --hand left --motion dwell
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --dev kinect_v1 --motion lost
```

- `--dev kinect_v2` is the default. `--dev kinect_v1` selects the v1 adapter
  and v1 jitter. The game has no adapter for `--dev sim`, so with that value
  the game stays on the mouse.
- `--hand left|right` picks the hand the motion drives. The other hand rests.
- `--motion lost` alternates 4 s tracked and 3 s untracked. Use it to test
  your `player_lost` handling.
- `--reach 0.10` reproduces a player who can move a hand 10 cm.

SimBridge moves one hand at a time and does not send a silhouette. See
`addons/utfpr_kinect/bridge/README.md` for every motion and flag.

## Read input in a scene

Call `UTFKctInputManager` from `_process()`. It runs with `process_priority = -100`,
so its values are already updated for the current frame when your scene reads
them.

### Coordinate spaces

The API uses three spaces. Know which one each call returns.

| Space | Range | Axes | Where you get it |
| --- | --- | --- | --- |
| Sensor metres | metres | `+X` player's right, `+Y` up, `+Z` away from the sensor | `get_player_state()` |
| Normalized | 0..1 | x toward the player's right, y **up** | `get_hand_cursor(hand)` |
| Screen | pixels | x right, y **down** | `UTFKctHandCursor.to_screen(normalized, size)` |

Normalized values are body relative. `UTFKctAccessibilityManager` measures each hand
from the player's shoulder centre and scales it by the calibrated limits, then
clamps the result to 0..1. A player with 10 cm of reach and a player with 80 cm
both cover the whole screen.

`UTFKctHandCursor.to_screen()` (`addons/utfpr_kinect/ui/cursor.gd`) flips y and nothing else. Do not flip
x. With x unchanged, the screen acts as a mirror: when the player raises the
right hand, the right cursor moves to the right side of the screen. Energy
Slice and the hand cursor both map hands this way.

### Hands

```gdscript
for hand in UTFKctInputManager.get_hand_ids():
	if UTFKctInputManager.is_hand_tracked(hand):
		var px := UTFKctHandCursor.to_screen(UTFKctInputManager.get_hand_cursor(hand), size)
```

- `get_hand_ids()` returns `[&"left", &"right"]`. They name the player's own
  hands, not screen sides.
- `is_hand_tracked(hand)` is true only while that hand's joint is `TRACKED`.
  An inferred hand, for example one hidden behind the body, is not tracked,
  and neither hand is while nobody is tracked.
- With the mouse adapter only `&"right"` is ever tracked.
- `get_hand_cursor(hand)` returns one hand's cursor, calibrated and smoothed.
  It moves only on TRACKED samples and freezes otherwise, so an inferred frame
  on one hand never moves the other hand's cursor. Ask `is_hand_pointing(hand)`
  (TRACKED and raised) before you let a hand charge anything, and
  `is_any_hand_tracked()` for "a hand is found". A hand hanging at the
  player's side is resting and never points.
- For a hand in sensor metres, read its joint from `get_player_state()`.

### Joints

`get_player_state()` returns the current `UTFKctPlayerInputState`
(`addons/utfpr_kinect/core/models/player_input_state.gd`). Use it when you need more than hands.

```gdscript
var state := UTFKctInputManager.get_player_state()
var head := state.get_joint(UTFKctGenericJoint.Id.HEAD)
if head != null and head.tracking == UTFKctGenericJoint.Tracking.TRACKED:
	print(head.position)  # metres, sensor space
```

- `UTFKctGenericJoint.Id` lists the eleven joints the game knows: `HEAD`, `TORSO`,
  `HIP_CENTER`, the two shoulders, elbows, wrists, and hands. Both sensor
  generations track all of them. Ask for nothing else.
- `UTFKctJointData.tracking` is `NOT_TRACKED` (0), `INFERRED` (1), or `TRACKED` (2).
  `UTFKctJointData.is_usable()` is true for `INFERRED` and `TRACKED`.
- `get_joint()` returns null for an absent joint.
- `state.player_tracked`, `state.body_id`, and `state.source_id` describe the
  frame. `body_id` changes when the sensor locks onto a different person.
- `state.shoulder_center()` falls back to one shoulder, then the torso, so you
  never need a null check for it.

Treat the state as read-only. `UTFKctInputManager` replaces it every frame.

### Inferred joints and filtering

With a Kinect source, `UTFKctInputManager` runs a One Euro filter
(`addons/utfpr_kinect/core/hand_motion_filter.gd`) on every joint once per frame, before anything
reads the state. The filter follows a fast reach closely and smooths a resting
hand harder. Its strength is `UTFKctAccessibilityManager.get_smoothing()`. The device
sets the default (0.35 for v1, 0.20 for v2) until the player changes it in
Settings.

An inferred joint is a guess by the sensor, not a measurement. The filter keeps
an inferred joint at its last tracked, filtered position instead of following
the guess. When the joint is tracked again the filter restarts from the new
sample. The mouse adapter skips joint filtering because the pointer has no
noise.

Rules of thumb:

- Score, hit, or select only with `TRACKED` data. Check
  `is_hand_tracked(hand)` before you read `get_hand_cursor(hand)`.
- Inferred data is fine for something that only has to look continuous, such
  as a drawn arm.
- Reset your own per-hand state when `is_hand_tracked(hand)` turns false.

### Tracking signals

| Signal | When it fires |
| --- | --- |
| `player_detected()` | A body becomes tracked. |
| `player_lost()` | The tracked body is lost. |
| `adapter_changed(source_id: StringName)` | The active source changes, for example a bridge starts streaming. |

`is_player_tracked()` returns the current state. The signals only report
changes, so read `is_player_tracked()` once in `_ready()` as well. Freeze
scoring and timers while nobody is tracked, and tell the player. A frozen
cursor looks like a working one.

`get_active_source()` returns `&"kinect_v2"`, `&"kinect_v1"`, or
`&"mouse_keyboard"`. SimBridge reports as one of the Kinect sources. While the
mouse has control over a connected Kinect, it returns `&"mouse_keyboard"` and
`get_roster_source()` returns the Kinect source.
`get_device_info()` returns the bridge's `hello` fields plus the adapter's
`smoothing_default`, for example `dev`, `rate`, `fov`, `min_dist`, and
`seated`. Gameplay rarely needs either. Energy Slice uses the source only to
treat the mouse differently.

### Gestures

`UTFKctInputManager` runs the swipe and lean detectors on one hand it picks
internally (the right hand, until it has been unable to point for 0.4 s while
the left one can), and a dwell hold on every hand.

| API | Meaning |
| --- | --- |
| `swipe_left()`, `swipe_right()` | A fast sideways flick past the profile's swipe threshold. |
| `lean_changed(direction: int)` | The torso leans past a small threshold: -1 left, 1 right, 0 back to centre. Never make a lean required. |
| `hand_dwell_started`, `hand_dwell_progress_changed`, `hand_dwell_completed`, `hand_dwell_cancelled` | A hold on a target your scene claimed. Each carries the hand id, then the target id. |

Each hand runs its own dwell. A target claims a hand while that hand is over
it, and releases it with an empty id. A target belongs to one hand at a time:
`set_hand_owner` returns false while the other hand holds it, so two hands on
one button cannot press it twice.

```gdscript
for hand in UTFKctInputManager.get_hand_ids():
	var point := UTFKctHandCursor.to_screen(UTFKctInputManager.get_hand_cursor(hand), size)
	var over := UTFKctInputManager.is_hand_present(hand) and button_rect.has_point(point)
	if over and UTFKctInputManager.get_target_hand(&"my_button").is_empty():
		UTFKctInputManager.set_hand_owner(hand, &"my_button")
	elif not over and UTFKctInputManager.get_hand_owner(hand) == &"my_button":
		UTFKctInputManager.set_hand_owner(hand, &"")
```

While a hand owns the target and points, `get_hand_dwell_progress(hand)` runs
from 0 to 1 over `UTFKctAccessibilityManager.get_dwell_duration()` (1.4 s by
default), and then `hand_dwell_completed(hand, &"my_button")` fires. Release every hand in
`_exit_tree()`. `UTFKctInputManager` outlives your scene. `UTFKctDwellTile` does all of
this for you.

For a game rule that needs a specific hand, as in the four corners example,
keep your own timer per hand.

### Silhouette

`get_player_silhouette()` returns the tracked player's body mask from the
sensor, or an empty dictionary. Both the v1 and v2 bridges send one.

| Key | Value |
| --- | --- |
| `width`, `height` | Mask size in pixels. `64x53` by default. |
| `bits` | `PackedByteArray`, one bit per pixel, row-major, least significant bit first in each byte. A set bit is the player. |
| `body_id` | The body the mask belongs to. |
| `timestamp_ms` | When the game received the mask, in `Time.get_ticks_msec()` time. |
| `sensor_timestamp_ms` | The bridge's timestamp for the frame. |

The dictionary is empty with the mouse, with SimBridge, when nobody is
tracked, when the mask belongs to another body, or when the newest mask is more
than 200 ms old. Handle the empty case every frame. The mask size can change
while the game runs: press F8 in the debug overlay, or pass `--mask-size` to
the bridge. Rebuild your texture when `width` or `height` changes.
`_apply_silhouette()` in `minigames/energy_slice/energy_slice.gd` shows one way
to turn the bits into a texture. `addons/utfpr_kinect/bridge/README.md` describes how each bridge
builds its mask and which sizes it supports.

### Several players

Multiplayer is off by default. Turn it on with F11 in the debug overlay,
`-- --multiplayer`, or `UTFKctInputManager.set_multiplayer_enabled(true)`. The
supervisor then relaunches a bridge it started with `--multi`, and SimBridge
also gets `--players N`. Everything above stays single-player: the calls in
this guide still follow the one locked body.

The players live in `UTFKctInputManager.get_roster()`, a `UTFKctPlayerRoster` of
`UTFKctPlayerSlot` seats. Each slot has an `index`, a `label` (`P1`..`P6`), a
`color`, a `status` and the bound `body_id`, and `state` holds that body's
latest `UTFKctPlayerInputState` in raw metres. The roster is capped by
`get_device_max_bodies()` (6 for Kinect v2, 2 for v1, N for SimBridge), which
the bridge announces in `hello`. With the mouse the one synthetic body joins.

```gdscript
func _ready() -> void:
    UTFKctInputManager.roster_player_joined.connect(_on_joined)

func _on_joined(slot: UTFKctPlayerSlot) -> void:
    print("%s joined on body %d" % [slot.label, slot.body_id])

func _process(_delta: float) -> void:
    for slot in UTFKctInputManager.get_roster().get_active_slots():
        var cursor := UTFKctInputManager.get_roster().normalize_joint(slot.index, UTFKctGenericJoint.Id.HAND_RIGHT)
```

A new player joins by the route `get_join_mode()` names, cycled with Shift+F11:

| Mode | Join by |
| --- | --- |
| `raise_hand` | Holding a tracked hand above the head for 0.6 s. The default. |
| `stand_still` | Staying inside the play area (1.0 to 3.5 m away, within 1 m of centre) without moving more than 12 cm for 2 s, while holding a tracked hand out in front of the torso and above the hip. Works seated or in a wheelchair. Only counts while a seat is free. |
| `either` | Whichever finishes first. |

`get_roster().get_join_progress()` maps each waiting body id to 0..1 for a join
ring.

Joins only count while `UTFKctInputManager.is_accepting_joins()` is true. The Play
together lobby (`addons/utfpr_kinect/ui/lobby.tscn`) opens that
gate with `open_lobby_session()` and seats players one at a time. Start closes
it with `close_lobby_session(true)` and keeps the seats; Back calls
`close_lobby_session(false)`, which frees them. Pass `-- --accept-joins` to
leave the gate open without the lobby.

Once a seat is taken, `UTFKctInputManager.get_pointer_ids()` returns one pointer id
per seated player instead of `[&"left", &"right"]`. Every per-hand call
(`get_hand_cursor`, `is_hand_present`, dwell) accepts those ids, so a menu
that loops over `get_pointer_ids()` works for one player or six. The cursor
mode (`follow` or `both_hands`, the `acc_cursors` tile or `-- --cursor-mode=`)
decides whether each seat gets one pointer or two. The single-player calls,
such as `get_player_state()`, follow the lead seat. Energy Slice still plays
with that player only; see `addons/utfpr_kinect/docs/MULTIPLAYER.md`.

## Calibration

A calibration profile (`UTFKctAccessibilityProfile`, `addons/utfpr_kinect/core/accessibility_profile.gd`)
stores the player's reach as metres from the shoulder centre:
`left_limit`, `right_limit`, `down_limit`, and `up_limit`. The defaults are
-0.35, 0.35, -0.30, and 0.25. The same profile holds `dwell_duration`,
`input_smoothing`, `swipe_threshold`, `seated_mode`, and the other comfort
settings. Older saves also hold `preferred_hand`, `auto_hand`, and
`timers_enabled`. Those keys are ignored on load and dropped on the next save,
so old profiles still open.

- The calibration screen (`addons/utfpr_kinect/ui/calibration.tscn`) asks the player to reach
  left with the LEFT hand, right with the RIGHT hand, then up and down with
  both hands, and records each edge from that hand
  (`UTFKctAccessibilityManager.calibration_sample`). Up and down take whichever hand
  went further, preferring a TRACKED hand over a frozen one and sticking with
  the chosen hand unless the other is 2.5 cm further. Only TRACKED samples
  count, so a flickering hand cannot record a wrong edge. If the named hand
  has not been seen for 3 s the other hand stands in and the prompt drops the
  hand name, so a player with one arm can still finish. The screen saves the
  profile to `utfpr_kinect/storage/profile_path` and emits `finished`.
- F2 makes the debug overlay emit `recalibrate_requested`. In this game,
  `ui/boot.gd` connects that signal to the calibration screen, so the overlay
  must be installed. When calibration ends, this game opens Energy Slice, not
  your scene, so start your scene again afterwards. Space or Enter skips
  calibration and saves the defaults. A scene that also runs on its own can
  connect F2 itself when nobody else has: `four_corners.gd` checks
  `recalibrate_requested.get_connections()` and, if it is empty, opens the
  calibration screen on top of itself and restarts the round on `finished`.
- `ui/boot.gd` loads the saved profile at startup. A scene you run directly
  skips boot, so load the profile yourself:

  ```gdscript
  UTFKctAccessibilityManager.load_profile()
  ```

- Both hands use the one calibrated range, measured from the shoulder centre.
  To reach the far right edge, the left hand has to cross the body. Keep
  targets away from the extreme edges if a player with limited reach must
  touch them with either hand.

## Debugging

Press F1 to open the debug overlay. It shows which adapter won, what the source
says about itself, the raw metres, the calibrated cursor, the calibration span,
and dwell progress. The right-hand panel shows the bridge state, PID, uptime,
restart count, last error, packets per second, and the last ten lines the
bridge printed.

While the overlay is open:

| Key | Action |
| --- | --- |
| F3 | Start the bridge |
| F4 | Stop the bridge. It stays stopped until you start it. |
| F5 | Restart the bridge |
| F6 | Toggle auto-restart |
| F7 | Cycle the variant: auto, v2, v1, sim |
| F8 | Cycle the mask size: 64x53, 48x40, 32x27 |
| F9 | Toggle the bridge's `--verbose` output |
| F10 | Toggle launching at startup |
| F11 | Toggle multiplayer. Saved. |
| Shift+F11 | Cycle the join mode: raise_hand, stand_still, either. Saved. |

Each key fires only with exactly its modifiers, so Shift+F11 never also
toggles multiplayer and Ctrl or Alt with any of them does nothing. F12 is left
free because Windows reserves it for debuggers.

With multiplayer on, the left panel lists every slot with its label, colour,
status and body id, plus a join bar for each waiting body. The adapter list
shows a `multi_body` line with frames completed, dropped and stale.

`ui/boot.gd` installs the overlay. A scene you run directly must install it:

```gdscript
UTFKctDebugOverlay.install(get_tree())
```

For more output, pass `-- --bridge-verbose` or press F9. The bridge then prints
one stats line per second, and the overlay shows it. The supervisor also prints
its state changes to stdout, for example
`Bridge supervisor: disabled, headless run; pass --bridge to launch`. Run the
console build of Godot to see them.

## Walkthrough: the four corners example

The example lives in `addons/utfpr_kinect/examples/four_corners/`. Four targets sit near the
corners of the screen. In phase 1 the player holds the left hand on each corner.
In phase 2 the player does the same with the right hand. The other hand never
scores. A done screen then shows the time for each phase and offers a restart.
The steps below build it in the order the script reads.

Run the finished example first:

```
godot --path . res://addons/utfpr_kinect/examples/four_corners/four_corners.tscn
```

With no sensor the mouse plays the right hand. Press Tab to make it play the
left hand.

### 1. Create the scene

Make a full-rect `Control` root with the script attached. Add `Label` nodes for
the instruction, a mouse hint, and the "No player tracked" message, a
`DonePanel` with a results label and a `RestartButton` panel, and last a
full-rect `Control` named `HandLayer`. Godot draws children in order, so the
cursors on `HandLayer` stay above every label and the done panel. Set
`mouse_filter` to ignore on the containers, so the mouse never has to click
through anything.

### 2. Do boot's work in `_ready()`

A scene started with F6 skips `ui/boot.gd`. Install the overlay and load the
profile yourself. Both calls are safe to repeat:

```gdscript
UTFKctDebugOverlay.install(get_tree())
UTFKctAccessibilityManager.load_profile()
```

The bridge needs nothing from you. The supervisor started with `UTFKctInputManager`.

### 3. Connect the tracking signals

```gdscript
UTFKctInputManager.player_detected.connect(_on_player_detected)
UTFKctInputManager.player_lost.connect(_on_player_lost)
UTFKctInputManager.adapter_changed.connect(_on_adapter_changed)
UTFKctInputManager.hand_dwell_completed.connect(_on_hand_dwell_completed)
_tracked = UTFKctInputManager.is_player_tracked()
```

Keep `_tracked` in a variable that the handlers update. The last line reads the
starting state, because the signals only report changes.

### 4. Read the hands and map them to the screen

```gdscript
var normalized: Dictionary = {}
for side in UTFKctInputManager.get_hand_ids():
	if UTFKctInputManager.is_hand_tracked(side):
		normalized[side] = UTFKctInputManager.get_hand_cursor(side)
var screen: Dictionary = {}
for side in normalized:
	screen[side] = UTFKctHandCursor.to_screen(normalized[side], size)
```

`UTFKctHandCursor.to_screen()` flips y. Leave x alone so the screen mirrors the
player.

With the mouse, `normalized` holds only `&"right"`. The example relabels it
with a scene-local variable that Tab toggles:

```gdscript
if UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE and normalized.has(&"right"):
	normalized = {_mouse_plays: normalized[&"right"]}
```

This is a practice aid inside the example. The mouse adapter itself has no
left hand.

### 5. Score only the active hand, with a short hold

Put the game rules in a `step(hands, tracked, delta)` function that takes plain
data. `_process()` passes the live values, and a test can pass made-up ones.

```gdscript
func step(hands: Dictionary, tracked: bool, delta: float) -> void:
	if phase == Phase.DONE:
		return
	if not tracked:
		_reset_hold()
		return
	phase_times[phase] += delta
	var side := active_hand()
	if not hands.has(side):
		_reset_hold()
		return
	var corner := _corner_under(hands[side])
	if corner != holding_corner:
		holding_corner = corner
		hold_time = 0.0
	if corner < 0:
		return
	hold_time += delta
	if hold_time >= HOLD_SECONDS:
		corners_done[corner] = true
		_reset_hold()
		if not corners_done.has(false):
			_next_phase()
```

- `active_hand()` returns `&"left"` in phase 1 and `&"right"` in phase 2. The
  function never looks at the other key, so the wrong hand cannot score.
- `HOLD_SECONDS` is 0.4. A hand that only passes through a corner resets the
  timer and scores nothing.
- The phase clock stops while nobody is tracked, and a half-done hold is
  dropped.

### 6. Draw the cursors so the hands are easy to tell apart

The left cursor is blue with an "L" and the right one is orange with an "R", so
colour-blind players can use the letter. The hand the phase asks for is large
and outlined. The other hand is small and faded. The corner ring fills while
the hand holds, and a finished corner turns green with a check mark. The
instruction text takes the colour of the active hand.

### 7. Show the lost-player message

```gdscript
_lost.visible = not _tracked
```

To test it without a sensor, run SimBridge with `--motion lost`.

### 8. Restart with a dwell or a key

The done screen uses `UTFKctInputManager`'s per-hand dwell, so either hand can
press Restart:

```gdscript
for hand in UTFKctInputManager.get_hand_ids():
	var cursor := UTFKctHandCursor.to_screen(UTFKctInputManager.get_hand_cursor(hand), size)
	if UTFKctInputManager.is_hand_visible(hand) and button.has_point(cursor):
		UTFKctInputManager.set_hand_owner(hand, RESTART_ID)
	elif UTFKctInputManager.get_hand_owner(hand) == RESTART_ID:
		UTFKctInputManager.set_hand_owner(hand, &"")
```

`_on_hand_dwell_completed(hand, target_id)` restarts only when `target_id` is
`RESTART_ID`. Enter and R restart as well. `_exit_tree()` releases whichever
hand holds the button, found with `UTFKctInputManager.get_target_hand(RESTART_ID)`.

### 9. Test it headless

`tests/test_four_corners.gd` feeds made-up hand positions into `step()`. It
checks the phase order, that the wrong hand never scores, the short hold, the
frozen clock while untracked, both restart paths, and the tracking message. It
then drives the mouse adapter through its `set_normalized_for_test()` hook to
check the live `UTFKctInputManager` path.

```
godot --headless --path . -s res://addons/utfpr_kinect/tests/test_four_corners.gd
```

A `-s` script compiles before the autoloads exist. Reach `UTFKctInputManager` with
`root.get_node(^"UTFKctInputManager")`, and do not `preload` a script that names an
autoload.

## Troubleshooting

**The game stays on the mouse with a sensor attached.** Open the overlay with
F1. If the bridge state is `crashed`, read the last error and the bridge's log
lines. "no v2 bridge executable" means the bridge is not built. Build it in
Release. If the state is `disabled`, check for `--no-bridge`, `autostart` set
to false in the bridge config file, a headless run, or another program holding
the UDP port (`utfpr_kinect/bridge/udp_port`, 27015 by default).

**The bridge runs but no player is tracked.** Check the distance. The v1 sensor
needs about 0.8 m, or 0.4 m in near mode, and the v2 sensor about 0.5 m. Check
that only one Kinect SDK is installed. For v2, confirm the USB 3.0 port and the
KinectMonitor service.

**SimBridge runs but nothing moves.** A bridge started with `--dev sim`
matches no adapter. Use the default `kinect_v2` or `--dev kinect_v1`. Also check
the overlay: a bridge you started yourself shows as `external`.

**A hand flickers in and out of `is_hand_tracked()`.** The sensor is
inferring it, usually because the hand is behind the body or out of view. Keep
targets inside the player's calibrated reach, and treat a missing hand as "not
here right now" rather than as an error.

**The cursor covers only part of the screen, or overshoots.** The profile does
not match this player. Press F2 to recalibrate. If you run a scene directly,
check that it calls `UTFKctAccessibilityManager.load_profile()`.

**Left and right look swapped.** Do not flip x. `UTFKctHandCursor.to_screen()` and
the rest of the game draw a mirror image, which is what a player facing the
screen expects.

**The silhouette is always empty.** It is empty with the mouse and with
SimBridge. With a sensor, check the overlay for mask packets and see
`addons/utfpr_kinect/bridge/README.md` for the bridge's mask support.

**F1 does nothing.** The scene was started directly and did not call
`UTFKctDebugOverlay.install(get_tree())`.
