[Português](Arquitetura)

This page is a short tour. The binding reference is
[docs/ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md)
for the structure and
[docs/CONTRACTS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/CONTRACTS.md)
for every public class, signal and method. Read CONTRACTS before you change
code.

## One rule: hardware stops at the adapter

Each Kinect generation has its own bridge process. A bridge links only its own
SDK and sends normalized joints over loopback UDP. The game never links a
Kinect SDK. Everything above the adapter sees the same eleven joints and the
same 0 to 1 hand position, whichever sensor is attached, or none.

```
bridge process -> input adapter -> UTFKctInputManager -> UTFKctAccessibilityManager
    -> minigame shell (minigames/common/) -> a minigame (minigames/<id>/) -> GameManager
```

Dependencies point only along those arrows. If the game script mentions a
Kinect, that is a bug.

## Layers

| Layer | Where | Knows about |
| --- | --- | --- |
| Device input | `addons/utfpr_kinect/core/adapters/`, `core/models/`, `core/bridge_supervisor.gd` | UDP, JSON, Kinect generations, bridge processes |
| Normalized input | `addons/utfpr_kinect/core/input_manager.gd`, `accessibility_manager.gd`, `gestures/`, `hand_motion_filter.gd` | meters, 0 to 1 ranges, gesture thresholds |
| Game | `minigames/common/`, `minigames/<id>/`, `data/minigames.gd` | the round flow, targets, rules, score |
| Session state | `autoload/game_manager.gd`, `scene_manager.gd`, `save_manager.gd` | rounds played and best score per minigame, the open screen and where to return, settings on disk |
| Presentation | `ui/`, `addons/utfpr_kinect/ui/`, `autoload/audio_manager.gd`, `localization_manager.gd` | how it looks, sounds and reads |

The Kinect module is a separate repository,
[lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect). It
never names a game autoload or a `res://` path outside the addon. It reaches
the game only through `UTFKctHost` hooks, its own signals and the
`utfpr_kinect/*` project settings. `tests/test_module_boundary.gd` fails if
that rule breaks.

## Scene flow

```
main.tscn (ui/boot.gd)
  |-- no saved profile --> calibration.tscn --> hub.tscn
  |-- saved profile ------------------------> hub.tscn

hub.tscn
  a game tile      --> scenes/minigames/<id>.tscn
  Play together    --> lobby.tscn (Start or Back) --> return target
  Settings         --> settings.tscn --> return target

scenes/minigames/<id>.tscn
  Start or Play again --> new round in place
  Play together  --> lobby.tscn (Start or Back) --> return target
  Settings       --> settings.tscn --> return target
  Games          --> hub.tscn
F2 (debug)       --> calibration.tscn --> hub.tscn
```

Module screens never change scenes. Calibration emits `finished`, the lobby
emits `closed`, and the settings panel emits `closed` and
`calibration_requested`. `SceneManager` and `ui/settings_host.gd` turn those
signals into the flow above. The return target is the hub or the last
minigame opened, so Settings and the lobby send the player back where they
came from.

`GameManager` keeps rounds played, the last score and the best score for each
minigame and shows them in the `F1` overlay. It does not save scores.

## The minigames

Three pieces hold the set together:

- `data/minigames.gd` is the registry. It lists each game's id, scene,
  icon and accent colour in hub order, plus a `music` key when the track differs
  from the id. A game shows up in the hub only once its scene file
  exists.
- `scenes/hub.tscn` with `ui/hub.gd` is the hub. It draws one large dwell
  tile per available game, then Play together and Settings, and calls
  `SceneManager.open_minigame(id)`. With more than four games it uses two even
  rows.
- `minigames/common/minigame_base.gd` is the shell. It owns the title, pause
  and end panels, the pause corner, the readiness check and countdown, the
  players' cursors and the HUD row. A game extends it and fills in hooks
  such as `_build_game()` and `_on_round_process(delta)`, and ends a round
  with `_finish_round(score)`. EcoBot and Salvar e Descartar do not use the shell.
  They keep their own start, pause and result screens, and integrate through
  `SceneManager` and `GameManager.finish_round(score, id)`.

`minigames/common/stage_viewport.gd` builds a game's 3D layer, and its
`load_model(path)` never returns null, so a game runs before its models are
imported.

| Game | Folder | Rules script | Suite |
| --- | --- | --- | --- |
| Energy Slice | `minigames/energy_slice/` | `energy_slice_rules.gd` | `tests/test_energy_slice.gd` |
| Sort it | `minigames/sort_it/` | `sort_it_rules.gd` | `tests/test_sort_it.gd` |
| Plant the city | `minigames/plant_city/` | `plant_city_rules.gd` | `tests/test_plant_city.gd` |
| Traffic conductor | `minigames/traffic/` | `traffic_rules.gd` | `tests/test_traffic.gd` |
| EcoBot | `minigames/ecobot/` | `ecobot_catalog.gd`, `ecobot_session.gd` | `tests/test_ecobot.gd` |
| Salvar e Descartar | `minigames/salvar_e_descartar/` | in `salvar_e_descartar.gd` | `tests/test_salvar_e_descartar.gd` |

Every rules script has no scene, so its suite drives it directly. Salvar e
Descartar keeps its rules in its scene script.

## Adding a minigame

1. Add an entry with an `id`, a `scene`, an `icon` and an `accent` (the hub
   badge colour) to `ALL` in `data/minigames.gd`. Add `music` if the game reuses
   another game's track.
2. Create `scenes/minigames/<id>.tscn` with a full-rect `Control` root.
   Its script extends `res://minigames/common/minigame_base.gd`.
3. Implement `_minigame_id()` and `_text_keys()`. The keys include
   `ui.<id>.title`, `ui.<id>.tagline`, `instructions` and `gesture`.
4. Build the play area in `_build_game()` and run a frame of play in
   `_on_round_process(delta)`. Never override `_ready`, `_process` or
   `_exit_tree`.
5. Add the words to every file in `locales/`.
6. Put the rules in a scene-free script and test it under `tests/`.
7. Make the game playable with dwell, a raised hand or a lean alone. A
   closed hand may be a shortcut once `supports_hand_states()` returns true.

`docs/ARCHITECTURE.md`, "Adding a minigame", and `docs/CONTRACTS.md` have the
full hook list and the rules.

## Inside Energy Slice

Only `energy_slice.gd` touches the scene. It extends the shell like Sort it,
Plant the city and Traffic conductor. The other scripts in
`minigames/energy_slice/` hold one job each. The rules and throws scripts are
plain math, so the tests drive them without a scene.

| Script | Job |
| --- | --- |
| `energy_slice.gd` | spawning, hand sampling, cuts, drawing and the overlays |
| `energy_slice_rules.gd` | score, lives and combo |
| `energy_slice_throws.gd` | throw physics for Easy, Normal and Hard, as plain math |
| `energy_slice_visuals.gd` | the 3D props of both model sets, their outline glow and the extra-graphics materials |
| `energy_slice_fire.gd` | combo fire particles and the bottom-edge glow. It exists only while Extra graphics is on. |
| `hand_trail.gd` | one hand's trail |

`energy_slice.gd` reads Difficulty, Item style and Extra graphics from
`SaveManager` and reads them again on every `settings_changed`. Difficulty
applies from the next round and Item style from the next throw. Extra graphics
switches every prop on screen at once.

## Using the game as a template

Energy Slice is the reference integration of the module. A new game would add
these pieces in this order:

1. `project.godot`: enable the plugin, list the two `UTFKct*` autoloads before
   the game's own, and set the `[utfpr_kinect]` section. This game pins the
   profile to `user://profile.cfg`, the bridge config to `user://bridge.cfg`,
   and the UI theme to `assets/ui/theme/game_theme.tres`.
2. `ui/boot.gd`: install the `F1` overlay, connect its `F2` signal to
   calibration, load the saved profile, and open calibration or the hub
   depending on `has_saved_profile()`.
3. `autoload/scene_manager.gd`: `connect_screen()` routes the module screens'
   signals back to the game.
4. `autoload/localization_manager.gd` and `autoload/audio_manager.gd`: install
   the `UTFKctHost` hooks, so module screens use the game's words, voice and
   sounds.
5. `ui/settings_host.gd` and `ui/game_settings_pages.gd`: host the module's
   settings panel and add the game's own tiles and pages.
6. `minigames/common/minigame_base.gd` and each minigame: read
   `get_pointer_ids()`, `get_hand_cursor()` and `is_hand_tracked()` for every
   hand, the roster for who may pause, `get_shadow_frame()` for body shadows,
   and `supports_hand_states()` before any hand-state shortcut. They never
   name a sensor.
7. `tests/test_module_boundary.gd`: keep the module reusable.

The module also has a smaller example, `examples/four_corners/`, with one
scene and no autoloads of its own.

## History

The project started as "City Power", a five-minute story across seven
renewable-energy minigames, with Energy Slice as a side game. The story, the
city and the other minigames were removed, and Energy Slice became the whole
game. The input stack, calibration, settings, localization and audio survived
unchanged, because hardware code sat below a normalized interface. The Kinect
code then moved into the `utfpr_kinect` module. The project name and the save
folder are still "City Power" so existing profiles keep loading. Later, the
shell, the registry and the hub turned the game back into a set, and Sort it,
Plant the city and Traffic conductor joined Energy Slice.
