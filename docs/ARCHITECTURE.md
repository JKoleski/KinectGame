# Energy Slice architecture

A set of Kinect minigames behind one hub. It is designed first for people
with intellectual disabilities, limited range of movement, seated play, and
one-arm play. Calibration maps whatever range the player can move to the whole
screen, so no game asks for a big reach.

| Id | Title | What the player does |
| --- | --- | --- |
| `energy_slice` | Energy Slice | Cuts flying oil, gas and coal and leaves water, wind and solar alone, in the style of Fruit Ninja. |
| `sort_it` | Sort it | Moves waste from a belt into the bin of the right colour. |
| `plant_city` | Plant the city | Shares a limited stock of trees and solar panels across a generated city's districts. |
| `traffic` | Traffic conductor | Switches the lights of a growing city to keep the traffic jam small. Endless. |
| `ecobot` | EcoBot | Sorts recyclable items into the right bin across three city sectors, with no timers or lives. |
| `salvar_e_descartar` | Salvar e Descartar | Carries clean energy to its structure and discards the bad energy, over three phases. |

Every game plays on Kinect v1, Kinect v2 and the mouse. Open and closed hands,
which Kinect v2 and the mouse report, are an optional shortcut in Sort it,
Plant the city and Traffic conductor, never a requirement.

Engine: Godot 4.7.2, GDScript. Each minigame draws its 3D props in a
SubViewport beneath a 2D layer of labels, cursors and HUD. EcoBot is the
exception, with 2D art only.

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

Later, a shared minigame shell, a registry and a hub turned the single game
back into a set. Energy Slice moved onto the shell first, and Sort it, Plant
the city and Traffic conductor followed.

The Kinect code then moved into `addons/utfpr_kinect/`, a module that runs in
a game without any of this game's autoloads. It reaches the host only
through `UTFKctHost` hooks, its own signals and `utfpr_kinect/*` project
settings. `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md` describes how a
host wires it up. This game pins the profile and bridge config to
`user://profile.cfg` and `user://bridge.cfg` and the module theme to its own
`game_theme.tres`, so it looks and saves as before.

EcoBot and Salvar e Descartar came last. The owner's two groupmates built them
on an older state of the project, and they were merged here. They keep their
own start, pause and result screens on purpose, so they do not use the shell.

## Layers

| Layer | Folder | Knows about |
| --- | --- | --- |
| Device input | `addons/utfpr_kinect/core/adapters`, `addons/utfpr_kinect/core/models`, `addons/utfpr_kinect/core/bridge_supervisor.gd` | UDP, JSON, Kinect generations, bridge processes |
| Normalized input | `addons/utfpr_kinect/core/input_manager.gd`, `addons/utfpr_kinect/core/accessibility_manager.gd`, `addons/utfpr_kinect/core/gestures`, `addons/utfpr_kinect/core/hand_motion_filter.gd` | metres, 0..1 ranges, gesture thresholds |
| Game | `minigames/common/`, `minigames/<id>/`, `data/minigames.gd` | the round flow, targets, rules, score |
| Session state | `autoload/game_manager.gd`, `autoload/scene_manager.gd`, `autoload/save_manager.gd`, `addons/utfpr_kinect/core/profile_store.gd` | rounds played and best score per minigame, which screen is open and where to return, the profile and game settings on disk |
| Presentation | `ui/`, `addons/utfpr_kinect/ui/`, `autoload/audio_manager.gd`, `autoload/localization_manager.gd` | how it looks, sounds and reads |

Hardware-specific code stops at `addons/utfpr_kinect/core/adapters/`. If a
game script mentions a Kinect, that is a bug. A game asks
`UTFKctInputManager.supports_hand_states()` whether hand shapes exist, never
which sensor is attached.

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
  /common      minigame_base.gd (the shell) stage_viewport.gd (3D stage builders)
               shaders/energy_orb.gdshader (used by Energy Slice and Salvar e Descartar)
  /energy_slice energy_slice.gd energy_slice_rules.gd energy_slice_visuals.gd
               energy_slice_throws.gd energy_slice_fire.gd hand_trail.gd shaders/
  /sort_it     sort_it.gd sort_it_rules.gd
  /plant_city  plant_city.gd plant_city_rules.gd plant_city_stage.gd plant_city_life.gd
               plant_city_forest.gd plant_city_batch.gd plant_city_catalog.gd (generated)
  /traffic     traffic.gd traffic_rules.gd traffic_stage.gd traffic_config.gd
  /ecobot      ecobot.gd ecobot_catalog.gd ecobot_session.gd ecobot_assets.gd
               ecobot_scanner.gd smart_bin_tile.gd
  /salvar_e_descartar salvar_e_descartar.gd
/ui            boot hub credits settings_host game_settings_pages
/data          minigames.gd (the registry) ui_icons.gd narration_texts.gd game_settings.gd
/locales       en.json (authoritative), de.json, pt-br.json
/scenes        main.tscn hub.tscn credits.tscn settings.tscn
  /minigames   energy_slice.tscn sort_it.tscn plant_city.tscn traffic.tscn
               ecobot.tscn salvar_e_descartar.tscn
/assets
  /models      Kenney GLBs (industrial, nature, food_kit, car-kit, train-kit,
               mini-characters, city-kit-roads, commercial, suburban, survival-kit,
               mini-forest), each with Textures/colormap.png, stylized/ (model
               set B), and sort_it/, generated by a script in /tools
  /kenney      pack licences, carries .gdignore so Godot skips it
  /ui          Kenney cursor and UI copies, the game theme and backgrounds
  /ecobot      EcoBot's 2D art
  /salvar_e_descartar Salvar e Descartar's 2D art
  /audio       sfx/ and narration/
/tools         build_sfx.py build_music.py build_ui_vectors.py build_ui_theme.gd build_models.py
               build_sort_it_models.py build_plant_city_catalog.py
/tests         headless SceneTree suites plus fixtures/
/docs          this file, CONTRACTS.md, ASSETS.md
```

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

`ui/boot.gd` installs the debug overlay, applies the saved profile, and routes
on the next frame. Module screens never change scenes themselves. Calibration
emits `finished`, the lobby emits `closed`, the settings panel emits `closed`
and `calibration_requested`, and the overlay emits `recalibrate_requested` on
F2. SceneManager and SettingsHost turn those signals into the flow above.
Calibration hands off to the hub whether the player finishes or skips it.

The return target is the hub or the last minigame opened. Every
`SceneManager` scene change to the hub or to a registry id sets it, so
Settings and the lobby send the player back to the screen they came from.
The shell's overlays offer Settings and Games. Play together appears on
the title panel only. Play again starts a fresh round in the same scene.
EcoBot and Salvar e Descartar build their own screens, call
`SceneManager.open_settings()` and `SceneManager.open_hub()` directly, and have
no Play together button. The
lobby seats players one at a time; see
`addons/utfpr_kinect/docs/MULTIPLAYER.md`.

At the end of a round a game calls the shell's `_finish_round(score)`, which
calls `GameManager.finish_round(score, minigame_id)`. `GameManager` keeps
rounds played, the last score and the best score per minigame for the session
and shows them in the debug overlay's SESSION section. It does not persist
scores. A round left through Settings, Games or Play together is not counted.
EcoBot and Salvar e Descartar call `GameManager.finish_round(score, id)`
themselves when their last phase ends.

## Minigames

### The registry

`data/minigames.gd` lists the minigames in hub order. Each entry has an `id`,
a `scene` path under `scenes/minigames/` and an `icon`. An optional `music` key
names the track when it differs from the id. EcoBot uses `plant_city` and Salvar
e Descartar uses `sort_it`. `available()` returns
only the entries whose scene file exists, so a registered game with no scene
yet leaves no tile. Each entry gets `title_key` and `tagline_key`, which are
always `ui.<id>.title` and `ui.<id>.tagline`. The game lists both keys in its
own `_text_keys()`, which is where `tests/test_localization.gd` finds them.

### The hub

`scenes/hub.tscn` runs `ui/hub.gd`. It shows one large dwell tile per
available minigame, then Play together and Settings. Up to four games share one
row. With more than four, the hub lays them out in two even rows. The layout is built at
1920x1080 or larger and scaled down to fit a smaller window, so every tile
keeps the 280 px floor of `UTFKctDwellTile` in layout units. When wrapped
text still needs more room, as it does with the dyslexia font, the hub
measures itself over the next few frames and scales down further. No tile
sits in the top 15 percent of the screen, because with the mouse that strip
counts as a raised hand. That strip holds the build name ("UTFPR Kinect Examples v0.1-A", `NAME` in
`data/build_info.gd`) and the heading.
Each game tile shows its icon in a badge of the registry's `accent` colour,
its title and tagline, and its best score of the session once a round has
been played (`GameManager.get_scores`). A dwell or a click on a game tile
calls `SceneManager.open_minigame(id)`.

### The shell

Energy Slice, Sort it, Plant the city and Traffic conductor extend
`minigames/common/minigame_base.gd` by path. EcoBot and Salvar e Descartar do
not. They integrate through `SceneManager` and `GameManager.finish_round` alone.
The shell owns the title, pause and game-over overlays, the pause corner, the
readiness check and countdown, the seated players' cursors, pointer reading
and the HUD row. The overlay buttons are real `Button`s that also fire through
the module's per-pointer holds. A game fills in hooks:

- `_minigame_id()` and `_text_keys()` are required.
- `_build_game()` adds the play area. `_build_hud_items(row)` adds HUD panels.
- `_on_round_started()`, `_on_round_process(delta)`, `_on_round_paused()`
  and `_on_game_over(score)` follow the round. `_on_round_process` runs only
  in play, unpaused, with a player tracked.
- `_on_frame(delta)`, `_on_layout_changed()` and `_on_hud_refresh()` run
  every frame, on resize and on `_update_hud()`.

A game never overrides `_ready`, `_process` or `_exit_tree`, and an `_input`
override calls `super(event)`. Shared helpers keep the games consistent:
`_is_round_live()` is the one "play is live" check, `_claim_game_target()`
claims a game-owned hold target for one hand per frame,
`_release_holds_with_prefix()` frees a game's holds, `_seat_count()` gives
the active seats in Play together, and `_reduced_motion()` reads the Calmer
screen setting. `CONTRACTS.md` has the signatures.

`minigames/common/stage_viewport.gd` builds a game's 3D layer: a full-rect
SubViewport, an orthographic camera, a flat environment and a directional
light. Its `load_model(path)` never returns null. A missing or unimported
model becomes an empty `MissingModel` node with one warning per path, so a
game still runs before its GLBs are imported.

### Adding a minigame

1. Add an entry to `ALL` in `data/minigames.gd`.
2. Create `scenes/minigames/<id>.tscn` with a full-rect `Control` root whose
   script extends `res://minigames/common/minigame_base.gd`.
3. Implement `_minigame_id()` and `_text_keys()`. List `ui.<id>.title` and
   `ui.<id>.tagline` and at least `instructions` and `gesture`. A
   `game_over_hint` holds exactly one `%d`.
4. Add the words to every file in `locales/`.
5. Keep the rules in a scene-free script, as `sort_it_rules.gd` does, and
   test it headless under `tests/`.
6. Make the game playable with dwell, raise or lean alone. Read hand states
   only after `supports_hand_states()` returns true, and release grabs on
   `HAND_STATE_UNKNOWN` before any early return.

`minigames/energy_slice/energy_slice.gd` is the reference implementation.
Use these steps for a new game. EcoBot and Salvar e Descartar do not follow them,
because they were built before the merge.

## Energy Slice interaction

The player sweeps a hand through a target. The game samples each tracked
hand's calibrated screen position every frame and tests the segment between the
last two samples against every target's circle. A segment shorter than about
1.2 percent of the screen width does not count, so a hand held still over a
target never cuts it. With a mouse, only a drag with the left button held cuts.
Both hands cut at once when both are tracked. One hand is
enough.

The next paragraph describes the shell, so it holds in every game built on it.

Buttons on the start, pause and game-over panels accept a click or a dwell of
either hand for the player's hold time. Each button is a claimable target for
UTFKctInputManager's per-pointer holds, the same holds every dwell tile uses.
One hand holds a button at a time; if it leaves, the other hand can start its
own hold. During together play only the lead seat presses pause, and during a
mouse override the mouse can. A button under the hand when its
panel opens, or one that has just fired, waits for the hand to leave. `Esc` or
the Pause corner button toggles pause; the corner only charges while the hand
moves slower than 420 px/s, so a slice across it does not pause. Starting or
resuming goes through a readiness check (at least one hand TRACKED, or the
mouse, for 1 s) and a
3-second countdown. If the sensor
loses the player, the round freezes until tracking returns, so a lost track
never costs a life or a second of the clock.

A target leaves play when it falls past the board bottom or when its orb's
glow is fully past the left or right edge. Either way, a fossil that leaves
counts as a miss and a renewable that leaves costs nothing.

Extra graphics (`GameSettings.extra_graphics`, off by default) adds a rim
light and a stronger outline to every prop and creates the `ComboFire` node
from `energy_slice_fire.gd`. Combo heat starts at combo
`HEAT_START_COMBO` (2) and is full at `HEAT_FULL_COMBO` (8). It drops to 0
once `EnergySliceRules.COMBO_WINDOW` (1.4 s) passes without a cut. The scene
eases its heat toward that target at a rate of `HEAT_RISE` (4.0 per second)
going up and `HEAT_FALL` (1.8 per second) going down. A pause holds the heat.
Heat drives flame tongues from each hand trail head, fire on the pieces of a
fossil cut made above 0.05 heat, embers off those pieces, a flame glow over the
bottom `GLOW_HEIGHT` (34 percent) of the screen, and a burst of
`BURST_EMBERS` (12) embers on each fossil cut at `HEAT_BURST` (0.65) heat or
more. The glow sits under the orbs and props. Particles live in fixed arrays
of `CAPACITY` (160), so a frame allocates nothing. With reduced motion on
(Calmer screen), `set_calm(true)` drops every particle and spawns no more,
the glow freezes, and burning pieces stop flickering. The flicker in
`model_rim.gdshader` stays at or below about 1.3 Hz.

Reduced motion also slows the stylized turbine's
rotor from `ROTOR_TURNS_PER_SECOND` (1.5) to `CALM_ROTOR_TURNS_PER_SECOND`
(0.25) turns per second.

Energy Slice reads no hand shapes. No game asks for crouching or jumping.

## Hand states

Kinect v2 reports each hand as open, closed or lasso. Kinect v1 cannot, so a
hand state is an optional extra and every game has a path without it. The
mouse counts too: its left button held is a closed right hand, with no
debounce. `UTFKctInputManager.supports_hand_states()` answers for the source
behind `get_pointer_ids()`, and `supports_hand_states_for(pointer)` answers
for one pointer. `get_hand_state(pointer)`, `is_hand_closed(pointer)` and the
`hand_state_changed(pointer, state)` signal carry the state.

| Game | Without hand states | With hand states |
| --- | --- | --- |
| Sort it | Hold a hand on an item to pick it up, then hold it over a bin to drop it. | Close the hand on an item to grab it and open it over a bin. |
| Plant the city | Hold a hand on a roof for panels, or on open ground for trees. Hold it on the undo button to take the last item back. | Close the hand over a tile to place at once. |
| Traffic conductor | Hold a hand on a traffic light, or use the keys. | Close the hand over a light to pick that road at once. |

A pointer that is removed or hidden while its state was known first emits
`hand_state_changed(pointer, HAND_STATE_UNKNOWN)`. On that signal Sort it
puts a grabbed item back on the belt. The module's `docs/KINECT_INTEGRATION.md`, "Hand shapes", has
the debounce and confidence rules.

## Two hands

UTFKctInputManager keeps a left and a right hand, each with its own cursor, filter,
dwell and claimed target. A hand's cursor moves only on TRACKED samples, so an
INFERRED frame freezes that hand alone and can never move the other cursor or
swap them. A hand below 10 percent of the calibrated height is resting and is
ignored until it rises past 16 percent. Menus, calibration, the hub and
the minigame overlays take either hand; a target is held by one hand at a time, so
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
seats playing now. The scene draws no per-body legacy masks.

## Energy Slice rules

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

Throw physics lives in `energy_slice_throws.gd`, plain math on target
dictionaries. `GameSettings.difficulty` picks the throw. The scene reads it
when a round starts, so a change applies from the next round. Difficulty
changes only flight. Scoring, lives and spawn pacing are the same at every
level.

- Normal is the original parabola. Gravity is `GRAVITY_PER_HEIGHT` (0.91)
  screen heights per second squared at pace 1, with the screen height taken
  as at least 420 px.
- Easy picks each throw's force from a peak height in the band from
  `EASY_PEAK_TOP_SHARE` to `EASY_PEAK_BOTTOM_SHARE`, away from the last throw's
  peak and clear of every floating item. Gravity depends only on the item's speed:
  full outside a window of `EASY_SLOW_WINDOW_SECONDS` (0.22 s) of gravity, easing
  to `EASY_SLOW_MIN_GRAVITY` (8 percent) at speed 0 and back on the way down, so the
  item drifts through its peak for about 1.2 s and never stops. Each item
  keeps its lane until it has gone, and a throw with no clear height waits.
- Hard rolls each throw: `HARD_ANGLED_SHARE` (30 percent) angled,
  `HARD_HIGH_SHARE` (25 percent) high, and the remaining 45 percent straight.
  An angled throw starts `HARD_EDGE_MIN` to `HARD_EDGE_MAX` (3 to 8 percent)
  of the screen width in from the left or right edge, in that side's edge
  lane, and crosses `HARD_CROSS_MIN` to `HARD_CROSS_MAX` (0.5 to 1.0) of the
  screen width toward the far side over its flight. When neither edge lane is
  safe, the throw goes straight. A crossing throw updates its lane as it
  moves, so the lane-safety check keeps fossils and renewables apart. A high
  throw peaks `HARD_HIGH_OVER_MIN` to `HARD_HIGH_OVER_MAX` (10 to 40 percent)
  of the screen height above the top edge.

On Hard, the second and third props of a pair or a three always get a
straight throw.

## The other minigames

Each game on the shell keeps its rules in a scene-free `RefCounted` script with the
difficulty table at the top, and a headless suite drives that script
directly. The scene script reads `GameSettings.difficulty` when a round
starts. The wiki pages for each game list the tables in player terms.

| Game | Rules | Stage | Suite | Round ends |
| --- | --- | --- | --- | --- |
| Sort it | `sort_it_rules.gd` (`SortItRules`) | built in `sort_it.gd` | `tests/test_sort_it.gd` | every item is sorted, guided or missed, or the time limit passes |
| Plant the city | `plant_city_rules.gd` (`PlantCityRules`) | `plant_city_stage.gd` | `tests/test_plant_city.gd` | every district reaches its goals, the player finishes or runs out of moves, or the time limit passes on Normal and Hard |
| Traffic conductor | `traffic_rules.gd` (`TrafficRules`) | `traffic_stage.gd` | `tests/test_traffic.gd` | the jam or the furious pedestrians stay over their limit past their grace time; there is no time limit |

Sort it's bin colours follow CONAMA Resolution 275/2001: paper blue, plastic
red, glass green, metal yellow, organic brown. Easy uses one white recyclable
bin and an organic bin. Plant the city scores its weakest district's progress, so an unbalanced city scores low.
Traffic conductor never shows two conflicting greens: a change of road runs
green, amber, then all-red until the box and the next road's zebras are
empty, then green on the other road. The map is a grid with a crossroad where
every two roads meet, so vehicles queue back from one crossroad to the next.
Tuning lives in `traffic_config.gd`. In Play together the map starts with at
least one crossroad per seat, and any seat can switch any light.

EcoBot and Salvar e Descartar have no difficulty table and do not read
`GameSettings.difficulty`. EcoBot keeps its bins, items and phases in
`ecobot_catalog.gd` (`EcoTrashCatalog`) and the running state in
`ecobot_session.gd` (`EcoSessionState`). Its phases use 2, 3 and 4 of the 4 bins
and ask for 5, 8 and 12 sorted items from a catalog of 12. It has no timers or
lives, and it names the right bin from the second mistake on an item. Salvar e
Descartar keeps everything in `salvar_e_descartar.gd`. Each of its 3 phases has 6
orbs, 3 clean and 3 bad. A hold of `GRAB_HOLD_SECONDS` (1.25 s) picks one up, and
it lands when the hand enters a zone. `tests/test_ecobot.gd` and
`tests/test_salvar_e_descartar.gd` cover them.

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
button draws a blade in Energy Slice and counts as a closed hand elsewhere,
and holding the cursor still performs dwell like a hand.
`F1` toggles a debug overlay with the active adapter, the control state
(`kinect` or `mouse`), the normalized cursor and the live calibration span.

With a Kinect connected, the mouse is hidden and ignored while Kinect hands
are on screen. Moving it well or clicking takes control back. The handover is
described in `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md`.

`addons/utfpr_kinect/bridge/SimBridge` replays synthetic skeletons over the real UDP protocol and
announces itself as `kinect_v1` or `kinect_v2`. That is how adapter switching
and device compensation get tested without hardware.

## Asset policy

1. Kenney CC0 packs for the 3D props of model set A, in one low-poly
   flat-shaded style. `tools/build_models.py` generates model set B.
2. Vector interface art generated by `tools/build_ui_vectors.py`.
3. CC0 sound effects from OpenGameArt.org, trimmed and levelled by `tools/build_sfx.py`.
4. Procedural Godot primitives instead of blocking on a missing asset.

Every external asset gets a line in `docs/ASSETS.md` naming the pack, the file
and the licence. The art of EcoBot and Salvar e Descartar is still an open
exception, and `docs/ASSETS.md` says what the owner must confirm.

## Verification

- `godot --headless --path . --quit` must import with no script errors.
- A round of every minigame must be playable start to game over with mouse
  and keyboard alone, and with hand states turned off. A suite turns them
  off with `set_test_hand_states_supported(false)`.
- `addons/utfpr_kinect/bridge/SimBridge` must drive the game with the sensor adapters selected,
  proving the adapter switch and the protocol without hardware.
- Every suite listed in the README's Tests section exits 0, including
  `tests/test_lobby.gd`, `tests/test_energy_slice_multiplayer.gd`,
  `tests/test_hub.gd`, and `addons/utfpr_kinect/tests/test_player_cursors.gd`.
- `tests/test_navigation.gd` walks every registered game through its hub tile,
  its Settings button and back, and its Games button to the hub.
