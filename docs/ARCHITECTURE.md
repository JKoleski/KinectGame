# Energy Slice architecture

A Kinect game in the style of Fruit Ninja. The player cuts flying oil, gas and
coal and leaves water, wind and solar alone. It is designed first for people
with intellectual disabilities, limited range of movement, seated play, and
one-arm play. Calibration maps whatever range the player can move to the whole
screen, so the game itself never asks for a big reach.

Engine: Godot 4.7.2, GDScript. Energy Slice renders Kenney 3D props in a
SubViewport beneath a 2D blade trail, labels and HUD.

Read `CONTRACTS.md` before writing code. Read `addons/utfpr_kinect/docs/PROTOCOL.md` before touching
anything under `addons/utfpr_kinect/core/adapters/` or `addons/utfpr_kinect/bridge/`.

## History

The project started as "City Power", a five-minute story across seven
renewable-energy minigames with Energy Slice as an optional side game. The
story, the city scene and the other minigames were removed. Energy Slice is now
the whole game. The input stack, calibration, settings, localization and audio
survived the cut unchanged, which is the point of keeping hardware code below a
normalized interface. The Godot project name and the `user://` save folder are
still "City Power" so existing profiles keep loading.

The Kinect code then moved into `addons/utfpr_kinect/`, a module that runs in
a game without any of this game's autoloads. It reaches the host only
through `UTFKctHost` hooks, its own signals and `utfpr_kinect/*` project
settings. `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md` describes how a
host wires it up. This game pins the profile and bridge config to
`user://profile.cfg` and `user://bridge.cfg` and the module theme to its own
`game_theme.tres`, so it looks and saves as before.

## Layers

| Layer | Folder | Knows about |
| --- | --- | --- |
| Device input | `addons/utfpr_kinect/core/adapters`, `addons/utfpr_kinect/core/models`, `addons/utfpr_kinect/core/bridge_supervisor.gd` | UDP, JSON, Kinect generations, bridge processes |
| Normalized input | `addons/utfpr_kinect/core/input_manager.gd`, `addons/utfpr_kinect/core/accessibility_manager.gd`, `addons/utfpr_kinect/core/gestures`, `addons/utfpr_kinect/core/hand_motion_filter.gd` | metres, 0..1 ranges, gesture thresholds |
| Game | `minigames/energy_slice/` | targets, cuts, score, lives |
| Session state | `autoload/game_manager.gd`, `autoload/scene_manager.gd`, `autoload/save_manager.gd`, `addons/utfpr_kinect/core/profile_store.gd` | rounds played, best score, which screen is open, the profile and game settings on disk |
| Presentation | `ui/`, `addons/utfpr_kinect/ui/`, `autoload/audio_manager.gd`, `autoload/localization_manager.gd` | how it looks, sounds and reads |

Hardware-specific code stops at `addons/utfpr_kinect/core/adapters/`. If the game script mentions
a Kinect, that is a bug.

## Folder map

```
/autoload      AudioManager SaveManager LocalizationManager GameManager SceneManager
/addons/utfpr_kinect   the Kinect module (UTFKct* globals)
  plugin.cfg plugin.gd  editor plugin: autoloads, project settings, input actions
  /core        accessibility_manager.gd (UTFKctAccessibilityManager)
               input_manager.gd (UTFKctInputManager) accessibility_profile.gd
               bridge_supervisor.gd hand_motion_filter.gd pointer_holds.gd
               control_handoff.gd joint_smoother.gd
               host.gd (UTFKctHost) settings.gd (UTFKctSettings)
               profile_store.gd (UTFKctProfileStore)
    /adapters  input_adapter.gd kinect_bridge_adapter.gd
               kinect_v1_adapter.gd kinect_v2_adapter.gd mouse_keyboard_adapter.gd
    /models    generic_joint.gd joint_data.gd player_input_state.gd
    /gestures  swipe_detector.gd dwell_detector.gd movement_detector.gd lean_detector.gd
    /multiplayer player_roster.gd player_slot.gd multiplayer_settings.gd
               (opt-in, see addons/utfpr_kinect/docs/MULTIPLAYER.md)
  /ui          calibration_ui accessibility_ui cursor dwell_progress dwell_tile
               debug_overlay lobby, with calibration.tscn lobby.tscn
               cursor.tscn accessibility_ui.tscn beside their scripts
    /theme     utfpr_kinect_theme.tres with its icons, fonts and panels
  /assets      dwell ring, aim mark, cursor hint panel and hand art
  /locales     en.json de.json pt-br.json, the module's own words
  /bridge      KinectV1Bridge/ KinectV2Bridge/ SimBridge/ Shared/ Tests/
               (C#, outside the game; .gdignore keeps Godot out)
  /docs        PROTOCOL.md KINECT_INTEGRATION.md MULTIPLAYER.md
  /examples    four_corners/ (worked example for KINECT_INTEGRATION.md)
/minigames
  /energy_slice energy_slice.gd energy_slice_rules.gd energy_slice_visuals.gd
               hand_trail.gd shaders/
/ui            boot settings_host game_settings_pages
/data          narration_texts.gd game_settings.gd
/locales       en.json (authoritative), de.json, pt-br.json
/scenes        main.tscn settings.tscn minigames/energy_slice.tscn
/assets
  /models      Kenney GLBs (industrial, nature), each with Textures/colormap.png
  /kenney      raw downloaded packs, carries .gdignore so Godot skips them
  /ui          Kenney cursor and UI copies, the game theme and backgrounds
  /audio       sfx/ and narration/
/tools         build_audio.py build_ui_vectors.py build_ui_theme.gd
/tests         headless SceneTree suites plus fixtures/
/docs          this file, CONTRACTS.md, ASSETS.md
```

## Scene flow

```
main.tscn (ui/boot.gd)
  |-- no saved profile --> calibration.tscn --> energy_slice.tscn
  |-- saved profile ------------------------> energy_slice.tscn

energy_slice.tscn
  Start or Play again --> new round in place
  Settings       --> settings.tscn --> energy_slice.tscn
  Play together  --> lobby.tscn (Start or Back) --> energy_slice.tscn
F2 (debug)       --> calibration.tscn --> energy_slice.tscn
```

`ui/boot.gd` installs the debug overlay, applies the saved profile, and routes
on the next frame. Module screens never change scenes themselves. Calibration
emits `finished`, the lobby emits `closed`, the settings panel emits `closed`
and `calibration_requested`, and the overlay emits `recalibrate_requested` on
F2. SceneManager and SettingsHost turn those signals into the flow above. Calibration hands off to Energy Slice whether the player
finishes or skips it. Closing settings always returns to Energy Slice. A round
ends at zero lives, the overlay shows the score with Play again and Settings, and
Play again starts a fresh round in the same scene. There is no menu to navigate.
The start panel's Play together button opens the lobby, which seats players
one at a time and returns to Energy Slice on Start or Back; see
`addons/utfpr_kinect/docs/MULTIPLAYER.md`.

`energy_slice.gd` calls `GameManager.start_round()` when a round begins and
`GameManager.finish_round(score)` at game over. `GameManager` keeps rounds
played, the last score and the best score for the session. It does not persist
scores.

## Interaction

The player sweeps a hand through a target. The game samples each tracked
hand's calibrated screen position every frame and tests the segment between the
last two samples against every target's circle. A segment shorter than about
1.2 percent of the screen width does not count, so a hand held still over a
target never cuts it. With a mouse, only a drag with the left button held cuts.
Both hands cut at once when both are tracked. One hand is
enough.

Buttons on the start, pause and game-over panels accept a click or a dwell of
either hand for the player's hold time. One hand holds a button at a time;
if it leaves, the other hand can start its own hold. A button under the hand when its
panel opens, or one that has just fired, waits for the hand to leave. `Esc` or
the Pause corner button toggles pause; the corner only charges while the hand
moves slower than 420 px/s, so a slice across it does not pause. Starting or
resuming goes through a readiness check (at least one hand TRACKED, or the
mouse, for 1 s) and a
3-second countdown. If the sensor
loses the player, spawning and movement freeze until tracking returns, so a
lost track never costs a life.

No grabbing, closed hand, crouching or jumping. Hand open or closed is Kinect v2
only, so the protocol leaves it out and dwell does that job everywhere.

## Two hands

UTFKctInputManager keeps a left and a right hand, each with its own cursor, filter,
dwell and claimed target. A hand's cursor moves only on TRACKED samples, so an
INFERRED frame freezes that hand alone and can never move the other cursor or
swap them. A hand below 10 percent of the calibrated height is resting and is
ignored until it rises past 16 percent. Menus, calibration and the Energy
Slice overlays take either hand; a target is held by one hand at a time, so
two hands on one tile fire it once. There is no single-cursor API. Swipes and
the movement detector read one hand UTFKctInputManager picks internally. The mouse
is the right hand.

Menus loop over `UTFKctInputManager.get_pointer_ids()` rather than naming the two
hands. With nobody seated that list is the left and right hand. After Play
together seats players, it holds one pointer per seat (two in the
`both_hands` cursor mode), each tinted in its seat colour with a "P1" badge,
and the single-player calls follow the lead seat.

Energy Slice reads those seated pointers for slicing and keeps their labelled
cursors visible during the round. Participants share targets, score, and lives.
Readiness and the tracking hold consider all seated players, so losing the lead
does not stop another active player. A followed-hand switch or body-id rebind
clears that pointer's cut anchor. `get_shadow_frame()` supplies one label
image of every tracked body; `shadow.gdshader` shows only the labels of the
seats playing now. With an older bridge, `get_player_silhouettes()` supplies
one mask per seated body instead, and the scene draws those as separate layers.

## Rules

`energy_slice_rules.gd` holds the scoring and has no scene dependencies, so
`tests/test_energy_slice.gd` covers it directly.

- Three lives. Cutting a renewable or missing a fossil costs one.
- Fossil cuts less than 1.4 seconds apart build a combo. Points per cut are
  10 times the combo, capped at 50.
- Below three lives, twelve fossil cuts without cutting a renewable restore one.

Spawn pacing lives in `energy_slice.gd`. The gap between spawns shrinks from
1.55 to 0.57 seconds over the first 95 seconds. After 11 seconds fossil targets
can arrive in pairs, and after 38 seconds sometimes in threes. About 72 percent
of targets are fossil.

## Localization

Every string the player can read lives in `locales/<code>.json`, nested by
domain (`ui`, `calibration`) and flattened to dot keys once at load. The module
ships its own words in `addons/utfpr_kinect/locales/`. LocalizationManager
merges them under the game's tables, so a game key with the same name wins. Game code
asks `LocalizationManager` for a key and never holds a sentence. Resolution is
active locale, then English, then the key itself, per key, so a half-finished
translation still shows real words.

The locale is chosen at boot. The value saved in `settings.cfg` wins (or in
`profile.cfg` for a save from before the module split), and
Brazilian Portuguese is the default. The settings panel's language tile opens
a picker of the shipped locales and saves the choice. It names each language in its own
words, so it is findable whichever language is active. Narration follows the
same tables, and the TTS voice is picked per line to match the locale that
served the words.

The F1 debug overlay and the developer-facing "scene missing" notice stay in
English on purpose.

The default Godot font covers Latin, Cyrillic and Greek. Locales needing CJK
or right-to-left scripts need a font and an `ASSETS.md` entry first.

## Running without a Kinect

The mouse/keyboard adapter is registered at priority 0 and always reports
available, so the project runs from the editor with no sensor and no bridge.
Mouse position maps to normalized 0..1 across the viewport, holding the left
button draws a blade, and holding the cursor still performs dwell like a hand.
`F1` toggles a debug overlay with the active adapter, the control state
(`kinect` or `mouse`), the normalized cursor and the live calibration span.

With a Kinect connected, the mouse is hidden and ignored while Kinect hands
are on screen. Moving it well or clicking takes control back. The handover is
described in `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md`.

`addons/utfpr_kinect/bridge/SimBridge` replays synthetic skeletons over the real UDP protocol and
announces itself as `kinect_v1` or `kinect_v2`. That is how adapter switching
and device compensation get tested without hardware.

## Asset policy

1. Kenney CC0 packs for the 3D props, in one low-poly flat-shaded style.
2. Vector interface art generated by `tools/build_ui_vectors.py`.
3. Sound effects generated by `tools/build_audio.py` or taken from CC0 packs.
4. Procedural Godot primitives instead of blocking on a missing asset.

Every external asset gets a line in `docs/ASSETS.md` naming the pack, the file
and the licence.

## Verification

- `godot --headless --path . --quit` must import with no script errors.
- A round must be playable start to game over with mouse and keyboard alone.
- `addons/utfpr_kinect/bridge/SimBridge` must drive the game with the sensor adapters selected,
  proving the adapter switch and the protocol without hardware.
- Every suite listed in the README's Tests section exits 0, including
  `tests/test_lobby.gd`, `tests/test_energy_slice_multiplayer.gd`, and
  `addons/utfpr_kinect/tests/test_player_cursors.gd`.
