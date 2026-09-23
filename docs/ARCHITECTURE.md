# City Power — architecture

A Kinect game where the player keeps a small city's renewable energy running.
Designed first for people with intellectual disabilities, limited range of
movement, seated play, and one-arm play. Accessibility is the design, not a
settings menu bolted on at the end.

Engine: **Godot 4.7.2**, GDScript. The City Power story uses 3D. Energy Slice
renders Kenney 3D energy props beneath a 2D blade, labels, and HUD.

Read `CONTRACTS.md` before writing any code. Read `PROTOCOL.md` before touching
anything under `input/adapters/` or `bridge/`.

## Why 3D, and what the pivot cost

The project was first scaffolded in 2D with generated sprites, then moved to 3D
with Kenney models. The move touched the presentation and world layers and
nothing below them: `input/`, all seven autoloads, the accessibility profile, the
minigame definitions and the entire `bridge/` tree were not edited at all. They
speak in metres and a normalized 0..1 hand position, which has no dimension.

That is worth stating plainly because it is the clearest evidence the layering
was real rather than decorative. Changing the art direction of a Kinect game
after the input stack was finished cost nothing in the input stack.

What the pivot did discard: the generated world sprites (panels, turbines,
buildings, debris, clouds, dam, street lights). What it kept: every generated UI
sprite, because a 3D game still has a 2D interface, and the cursor, dwell ring,
energy pips, icons and stars were all built for that.

## Five layers

| Layer | Folder | Knows about |
| --- | --- | --- |
| Device / input | `input/adapters`, `input/models` | UDP, JSON, Kinect generations |
| Normalized input | `autoload/input_manager.gd`, `autoload/accessibility_manager.gd`, `input/gestures` | metres, 0..1 ranges, gesture thresholds |
| Gameplay components | `components/` | interaction, rotation, energy |
| Minigame orchestration | `minigames/` | objectives, completion |
| World and global state | `world/`, `autoload/game_manager.gd` | progression, city energy |
| Presentation | `ui/`, feedback nodes | how any of it looks and sounds |

Hardware-specific code stops dead at `input/adapters/`. A minigame that mentions
a Kinect is a bug.

## Folder map

```
/autoload      GameManager InputManager AudioManager SceneManager
               AccessibilityManager SaveManager LocalizationManager
/input
  /adapters    input_adapter.gd kinect_bridge_adapter.gd
               kinect_v1_adapter.gd kinect_v2_adapter.gd mouse_keyboard_adapter.gd
  /models      generic_joint.gd joint_data.gd player_input_state.gd
  /gestures    swipe_detector.gd dwell_detector.gd movement_detector.gd lean_detector.gd
/components    interactable dwell_target swipe_receiver rotatable_target
               movable_target highlightable energy_producer energy_consumer
               energy_storage completion_trigger feedback_emitter tutorial_prompt
/minigames
  /base        minigame_controller.gd objective.gd
  /hydro       hydro_blockage_controller.gd
  /solar       solar_alignment_controller.gd solar_cloud_controller.gd
  /wind        wind_alignment_controller.gd wind_obstruction_controller.gd
  /battery     battery_storage_controller.gd
  /smart_city  smart_lighting_controller.gd
  /energy_slice energy_slice.gd energy_slice_rules.gd energy_slice_visuals.gd
/world         city_controller.gd energy_network.gd renewable_site.gd
               city_building.gd day_night_controller.gd
/ui            cursor dwell_progress instruction_panel energy_meter
               accessibility_ui completion_screen calibration_ui
/data          *.gd resource scripts + *.tres minigame definitions
/locales       en.json (authoritative) plus one complete locale per language
/scenes        main.tscn city.tscn calibration.tscn minigames/*.tscn ui/*.tscn
/assets
  /models      Kenney GLBs by pack, each with its own Textures/colormap.png
  /kenney      raw downloaded packs, carries .gdignore so Godot skips them
  /sprites     2D interface art only (cursor, dwell ring, icons, pips, stars)
  /audio /fonts
/bridge        KinectV1Bridge/ KinectV2Bridge/ SimBridge/   (C#, outside the game)
/docs          this file, CONTRACTS.md, PROTOCOL.md, ASSETS.md
```

## Interaction vocabulary

The City Power story uses broad calibrated movement and three core hand
actions. Energy Slice adds continuous sweeps through moving 3D targets.

1. **Comfortable hand travel left/right** — aim solar panels and wind turbines.
2. **Broad swipe left/right** — ease logs and a branch out in visible steps;
   clear clouds. Direction and movement speed do not change the step size.
3. **Hold hand still over a large target** — select a district cabinet or use
   stored power. The active cabinet glows.
4. **Diagonal reach** — carry energy from up-left Solar to down-centre Battery,
   then to up-right City. Both hands can bridge two stations at once.

A small torso lean remains an optional binary choice and is never required.

No grabbing, no closed hand, no crouching, and no jumping. Two-hand use is
optional in the battery activity and Energy Slice.
Hand open/closed is Kinect v2 only with no v1 equivalent, so it is absent from the
protocol entirely and dwell does its job everywhere. The standalone Energy
Slice game uses score and lives; those rules do not affect the story session.
All main-story movement uses the player's calibrated range. There is no
deadline or speed score. The small-swipe setting remains available for players
who prefer a shorter movement.

## Session script

`GameManager` drives a fixed sequence. Roughly five minutes. The camera moves the
player between activities; the player never navigates a menu to get anywhere.

| Step | Site | Minigame | Action and idea |
| --- | --- | --- | --- |
| 0 | — | calibration | set the player's comfortable movement range |
| 1 | Hydro plant | `hydro_blockage` | ease logs out; flowing water turns turbines |
| 2 | Solar farm | `solar_alignment` | point panels at the sun for more power |
| 3 | Solar farm | `solar_clouds` | clear clouds and see solar output rise |
| 4 | Battery station | `battery_storage` | carry surplus solar power into storage, then to homes |
| 5 | Solar farm | `solar_clouds_battery` | draw on storage when sunlight falls |
| 6 | Wind farm | `wind_alignment` | aim three turbines into the wind |
| 7 | Wind farm | `wind_obstruction` | ease a branch free and restart generation |
| 8 | Smart city | `smart_lighting` | switch off daytime waste in three districts; watch night automation |
| 9 | — | completion | see the connected clean-energy city |

These actions connect affordable clean energy (SDG 7) to efficient, reliable
city services (SDG 11). The player sees generation, storage, and demand affect
the same city instead of receiving a score for physical performance.

Steps 3 and 5 share a scene and differ only by their `MinigameDefinition`: the
first lets the clouds be swept away, the second does not and routes the player to
the battery. That difference is data, not a second controller.

## Localization

Every string the player can read lives in `locales/<code>.json`, nested by
domain (`ui`, `gameplay.<site>`, `calibration`, `completion`) and flattened to
dot keys once at load. Components and minigames ask `LocalizationManager` for
a key and never hold a sentence; no minigame hardcodes a player-visible
string. Resolution is active locale -> English -> the key itself, per key, so
a half-finished translation still shows real words everywhere, and the
completion screen, the calibration screen, the settings panel and the boot
screen all follow the chosen language with no per-screen work.

The locale is chosen at boot: the value saved in `profile.cfg` wins, then
Brazilian Portuguese is used by default. The settings panel's language tile
cycles the shipped locales and saves the choice through
`set_locale` straight back to disk; it names each language in that language's
own words, so the switcher is findable no matter which language is active.
Narration follows the same tables, and the TTS voice is picked per line to
match the locale that served the words, so an English fallback line is read
by an English voice.

What stays English on purpose: the F1 debug overlay, the developer-facing
"scene not built yet" notice, which names internal ids and paths, and the
`title` field in each `data/minigames/*.tres`, which only reaches the screen
if a localization key has no words in any locale.

One font caveat before more languages ship: the default Godot font covers
Latin, Cyrillic and Greek. Locales needing CJK or right-to-left scripts need
a font addition (and an `ASSETS.md` entry) first.

## Progression and scoring

Stars measure how much of the session the player went through, never how well
they moved. A player who takes four minutes on one panel earns the same stars as
one who takes twenty seconds.

```
stars = 1 + (completed_minigames >= 3) + (completed_minigames >= 6)
```

The completion screen lists which systems are working and which concepts the
player met. No numbers about speed, accuracy, or range appear anywhere.

## Running without a Kinect

The mouse/keyboard adapter is registered permanently at priority 0 and reports
available at all times, so the project runs from the editor with no sensor and no
bridge. Mouse position maps straight to normalized 0..1 across the viewport;
`A`/`D` or arrow keys fire swipes; holding the cursor still performs dwell exactly
as a hand would. `F1` cycles a debug overlay showing the active adapter, the
normalized cursor, and the live calibration span.

`bridge/SimBridge` replays synthetic skeletons over the real UDP protocol,
announcing itself as `kinect_v1` or `kinect_v2`, which is how adapter switching
and device compensation get tested without hardware.

## Asset policy

1. Kenney.nl packs for everything in the 3D world. Six packs, all CC0, all in
   the same low-poly flat-shaded style so they sit together without clashing.
2. Aseprite-generated sprites for the 2D interface layer, which is unaffected by
   the world being 3D.
3. Procedural Godot primitives rather than blocking on a missing asset.

Every external asset gets a line in `docs/ASSETS.md` naming the pack, the file,
and the licence. Missing art never blocks gameplay work.

## Verification

- `godot --headless --path . --quit` must import with no script errors.
- The session must be completable end to end using mouse/keyboard alone.
- `bridge/SimBridge` must drive the game with the sensor adapters selected,
  proving the adapter switch and the protocol without hardware.
