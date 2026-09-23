# Code contracts

Every signature here is binding. Agents working in parallel code against this
file, not against each other's source. Change a signature only by changing this
file first and saying so in your report.

Engine: Godot 4.7, GDScript, **3D**. Godot 4 typed signals and `class_name` throughout.

## Layer rule

```
bridge process -> input/adapters -> InputManager -> AccessibilityManager
    -> input/gestures -> components -> minigame controllers -> GameManager
    -> ui + FeedbackEmitter
```

An arrow is the only permitted direction of dependency. Concretely:

- Nothing outside `input/adapters/` may mention UDP, JSON, `kinect_v1`, or `kinect_v2`.
- Nothing in `components/`, `minigames/`, `world/`, or `ui/` may read raw joints.
  They consume normalized values and signals.
- No script may use `get_node("../../..")`. Wire with `@export`, groups, or signals.

## input/models/generic_joint.gd

```gdscript
class_name GenericJoint
enum Id { HEAD, TORSO, HIP_CENTER, SHOULDER_LEFT, SHOULDER_RIGHT,
          ELBOW_LEFT, ELBOW_RIGHT, WRIST_LEFT, WRIST_RIGHT,
          HAND_LEFT, HAND_RIGHT }
enum Tracking { NOT_TRACKED = 0, INFERRED = 1, TRACKED = 2 }

static func id_from_wire(key: String) -> int      # "hand_left" -> Id.HAND_LEFT, -1 unknown
static func wire_from_id(id: int) -> String
```

## input/models/joint_data.gd

```gdscript
class_name JointData
var position: Vector3          # metres, sensor space
var tracking: int              # GenericJoint.Tracking
func is_usable() -> bool       # tracking >= INFERRED
```

## input/models/player_input_state.gd

The single value object every adapter produces and every consumer reads.

```gdscript
class_name PlayerInputState
var player_tracked: bool
var joints: Dictionary            # int (GenericJoint.Id) -> JointData
var source_id: StringName         # &"kinect_v1" | &"kinect_v2" | &"mouse_keyboard"
var body_id: int
var timestamp_ms: int

func get_joint(id: int) -> JointData          # null when absent
func has_joint(id: int) -> bool
func shoulder_center() -> Vector3             # midpoint; falls back to torso, then origin
func best_hand(preferred: int, auto: bool) -> JointData   # falls back to the other hand
func duplicate_state() -> PlayerInputState
```

`PlayerInputState` carries raw metres only. Normalization is AccessibilityManager's
job, never an adapter's.

## input/adapters/input_adapter.gd

```gdscript
class_name InputAdapter extends RefCounted

signal device_announced(info: Dictionary)   # the hello payload
signal device_lost()

func initialize() -> bool
func shutdown() -> void
func is_available() -> bool
func poll(delta: float) -> void             # called once per frame by InputManager
func get_player_state() -> PlayerInputState
func get_priority() -> int                  # kinect 100, mouse_keyboard 0
func get_source_id() -> StringName
func get_device_info() -> Dictionary        # {} until a hello arrives
```

Implementations: `kinect_bridge_adapter.gd` (shared UDP client, parameterized by
expected `dev`), `kinect_v1_adapter.gd`, `kinect_v2_adapter.gd`,
`mouse_keyboard_adapter.gd`.

The v1 and v2 adapters subclass the shared bridge adapter and differ only in the
device compensation they declare:

```gdscript
func get_smoothing_default() -> float     # v1 0.35 (noisier), v2 0.20
func get_min_player_distance() -> float   # v1 0.8, v2 0.5
func get_expected_dev() -> StringName
```

That is the whole of the v1/v2 difference on the game side. Joint counts, SDK
calls, FOV, and depth resolution are absorbed by the bridge and the protocol.

## autoload/input_manager.gd  (autoload name `InputManager`)

```gdscript
signal player_detected()
signal player_lost()
signal adapter_changed(source_id: StringName)
signal swipe_left()
signal swipe_right()
signal dwell_started(target_id: StringName)
signal dwell_progress_changed(target_id: StringName, progress: float)
signal dwell_completed(target_id: StringName)
signal dwell_cancelled(target_id: StringName)
signal lean_changed(direction: int)        # -1 left, 0 centre, +1 right

func is_player_tracked() -> bool
func get_player_state() -> PlayerInputState
func get_hand_position() -> Vector3              # raw metres
func get_normalized_hand_position() -> Vector2   # 0..1, calibrated, smoothed
func get_normalized_hands() -> Dictionary         # left/right -> calibrated 0..1; mouse exposes one
func get_torso_position() -> Vector3
func get_active_source() -> StringName
func get_device_info() -> Dictionary
func set_cursor_owner(target_id: StringName) -> void
```

InputManager owns adapter selection and arbitration: it polls every registered
adapter, and the available adapter with the highest `get_priority()` wins. The
mouse/keyboard adapter is always registered and always available, so the game
runs with no sensor attached. A sensor appearing mid-session takes over; a sensor
disappearing hands control straight back to mouse/keyboard.

## autoload/accessibility_manager.gd  (`AccessibilityManager`)

```gdscript
signal profile_changed(profile: AccessibilityProfile)
signal calibration_completed(profile: AccessibilityProfile)

func get_profile() -> AccessibilityProfile
func normalize_hand(state: PlayerInputState) -> Vector2   # clamped 0..1
func normalize_joint(state: PlayerInputState, id: int) -> Vector2  # -1,-1 if absent
func get_dwell_duration() -> float
func get_swipe_threshold() -> float      # normalized units, not metres
func get_swipe_max_duration() -> float
func get_movement_sensitivity() -> float
func get_smoothing() -> float
func get_dead_zone() -> float
func is_reduced_motion() -> bool
func is_seated_mode() -> bool
func begin_calibration(axis: int) -> void            # 0 horizontal, 1 vertical
func record_calibration_extreme(axis: int, edge: int) -> void   # edge -1 min, +1 max
func finish_calibration() -> void
func apply_device_defaults(info: Dictionary) -> void  # called on adapter_changed
```

Normalization is body-relative, never sensor-absolute:

```gdscript
var rel := hand.position - state.shoulder_center()
var nx := inverse_lerp(profile.left_limit, profile.right_limit, rel.x)
var ny := inverse_lerp(profile.down_limit, profile.up_limit, rel.y)
return Vector2(clampf(nx, 0.0, 1.0), clampf(ny, 0.0, 1.0))
```

Because the limits come from the player's own demonstrated range, a 10 cm reach
and an 80 cm reach both map to the full 0..1 span, and the result is identical on
v1 and v2. Calibration must also enforce a minimum span (about 6 cm) so a player
who barely moves during calibration does not end up with a hair-trigger cursor.

## data/accessibility_profile.gd

```gdscript
class_name AccessibilityProfile extends Resource
@export var preferred_hand: int = GenericJoint.Id.HAND_RIGHT
@export var auto_hand: bool = true          # use whichever hand is better tracked
@export var left_limit: float = -0.35       # metres, relative to shoulder centre
@export var right_limit: float = 0.35
@export var down_limit: float = -0.30
@export var up_limit: float = 0.25
@export var movement_sensitivity: float = 1.0
@export var dwell_duration: float = 1.4     # seconds
@export var input_smoothing: float = 0.25   # 0 none .. 0.9 heavy
@export var swipe_threshold: float = 0.32   # normalized units; shorter setting available
@export var swipe_max_duration: float = 1.2
@export var dead_zone: float = 0.02
@export var seated_mode: bool = true
@export var reduced_motion: bool = false
@export var voice_instructions: bool = true
@export var timers_enabled: bool = false
```

## input/gestures

Plain `Node`s. Each reads its thresholds from AccessibilityManager on `_ready()`
and again on `profile_changed`. None of them know what a minigame is.

```gdscript
class_name SwipeDetector extends Node
signal swiped(direction: int)                  # -1 left, +1 right
@export var cooldown: float = 0.6
func feed(normalized: Vector2, delta: float) -> void
```

```gdscript
class_name DwellDetector extends Node
signal dwell_started()
signal dwell_progress_changed(progress: float)
signal dwell_completed()
signal dwell_cancelled()
@export var cancel_tolerance: float = 0.12     # normalized units of drift allowed
func feed(inside: bool, normalized: Vector2, delta: float) -> void
func reset() -> void
var progress: float
```

```gdscript
class_name MovementDetector extends Node
signal moved(normalized_delta: Vector2)
func feed(normalized: Vector2, delta: float) -> void
var horizontal_direction: int
var vertical_direction: int
var normalized_delta: Vector2
```

```gdscript
class_name LeanDetector extends Node
signal lean_changed(direction: int)
func feed(state: PlayerInputState, delta: float) -> void
```

Swipe uses normalized, calibrated, body-relative displacement, so a small gesture
from a seated player with limited reach clears the same threshold as a large one.
Swipe never scales its effect by speed or distance: one detected swipe is one
discrete event, and the receiver decides how far the object moves.

Dwell tolerates drift up to `cancel_tolerance` without cancelling, and drops
progress gradually rather than snapping to zero when the cursor slips out, so a
tremor does not undo a second of held effort.

## components

Every component is a `Node3D` or `Node` added as a child of the thing it serves.
No component reaches for its siblings by path; wiring is `@export` or signal.

```gdscript
class_name Interactable extends Node3D
signal focus_entered()
signal focus_exited()
signal interacted()
@export var enabled: bool = true
@export var interaction_radius: float = 96.0
func set_enabled(v: bool) -> void
func contains_cursor(cursor: Vector2) -> bool
```

```gdscript
class_name DwellTarget extends Interactable
signal activated()
signal progress_changed(progress: float)
@export var target_id: StringName = &""
@export var duration_override: float = 0.0     # 0 means use the profile
@export var radius: float = 140.0
```

```gdscript
class_name SwipeReceiver extends Node
enum Accept { LEFT, RIGHT, BOTH }
signal swiped(direction: int)
@export var accepts: int = Accept.BOTH
@export var enabled: bool = true
```

```gdscript
class_name RotatableTarget extends Node
signal alignment_changed(score: float)          # 0..1
signal target_reached()
signal target_lost()
@export var visual_path: NodePath               # node whose rotation is driven
@export var min_angle: float = -75.0
@export var max_angle: float = 75.0
@export var target_angle: float = 0.0
@export var success_tolerance: float = 22.0     # degrees, deliberately generous
@export var input_sensitivity: float = 1.0
var current_angle: float
func set_from_normalized(nx: float) -> void
func alignment_score() -> float
```

`RotatableTarget` is the only place rotation logic exists. Solar and wind both
use it; neither writes its own.

```gdscript
class_name MovableTarget extends Node
signal moved(step: int)
signal departed()
@export var visual_path: NodePath
@export var step_distance: float = 260.0        # fixed px per swipe, never speed-scaled
@export var steps_to_clear: int = 2
func push(direction: int) -> void
```

```gdscript
class_name Highlightable extends Node
@export var visual_path: NodePath
func highlight() -> void
func unhighlight() -> void
func pulse(times: int = -1) -> void             # -1 is indefinite
```

```gdscript
class_name EnergyProducer extends Node
signal output_changed(output: float)
@export var source_kind: StringName = &"solar"   # solar | wind | hydro | battery
@export var maximum_output: float = 100.0
@export var active: bool = true
var current_efficiency: float                     # 0..1, setter emits output_changed
func output() -> float                            # maximum_output * current_efficiency
```

```gdscript
class_name EnergyConsumer extends Node
signal powered_changed(powered: bool)
@export var energy_required: float = 20.0
@export var priority: int = 0
var powered: bool
```

```gdscript
class_name EnergyStorage extends Node
signal stored_changed(stored: float, capacity: float)
signal emptied()
signal filled()
@export var capacity: float = 200.0
@export var charge_rate: float = 40.0
@export var discharge_rate: float = 30.0
var stored_energy: float
func charge(delta: float) -> void
func discharge(delta: float) -> float
func fill_ratio() -> float
```

```gdscript
class_name CompletionTrigger extends Node
signal completed()
signal progress_changed(done: int, required: int)
@export var required_count: int = 1
func report(amount: int = 1) -> void
func reset() -> void
```

```gdscript
class_name FeedbackEmitter extends Node
enum Kind { SUCCESS, PROGRESS, ERROR, ENERGY_ON, ENERGY_OFF, FOCUS, HINT }
signal feedback(kind: int, strength: float)
func emit_feedback(kind: int, strength: float = 1.0) -> void
```

`FeedbackEmitter` never touches a tween, a particle, or the UI itself. Presentation
nodes listen to `feedback` and decide what that means visually. This is what lets
the look change without gameplay edits.

```gdscript
class_name TutorialPrompt extends Node
signal prompt_shown(prompt_id: StringName, text: String)
signal prompt_hidden(prompt_id: StringName)
@export var prompt_id: StringName = &""
@export_multiline var text: String = ""
@export var audio_id: StringName = &""       # semantic id for AudioManager
@export var once_per_player: bool = true
@export var auto_show: bool = false
@export var auto_hide_after: float = 0.0    # 0 stays up until something hides it
func show_prompt(force: bool = false) -> void
func hide_prompt() -> void
func mark_seen() -> void
func has_been_seen() -> bool
func is_showing() -> bool
```

`TutorialPrompt` emits words and asks AudioManager for narration by id. It never
draws anything and does not know the instruction panel exists. `once_per_player`
reads and writes `SaveManager`, which is what stops the same gesture being
re-explained on a fourth visit to the same site.

### Additive members

Every signature above is implemented exactly as written. The components also
carry helpers that no other layer is obliged to use: cursor feeding and a
`normalized_to_screen` static on `Interactable`, `reset` on the targets and on
`CompletionTrigger`, `is_aligned` / `error_degrees` / `set_angle` / `nudge` on
`RotatableTarget`, `steps_taken` / `total_offset` on `MovableTarget`,
`add_energy` / `block_count` on `EnergyStorage`, and a `GROUP` constant on each
component that registers itself for the energy network to find.

Two behaviours that the signatures leave open, fixed here so both sides agree:

- `RotatableTarget.alignment_score()` is 1.0 on target and falls linearly to 0.0
  at the far end of the travel. It is never the pass condition. `is_aligned()`,
  which is `error_degrees() <= success_tolerance`, is what `target_reached`
  follows.
- `MovableTarget.moved(step)` carries the running count of pushes landed, 1, 2,
  3, which pairs with `steps_to_clear`. It is not a direction and not a distance.

## minigames/base/minigame_controller.gd

```gdscript
class_name MinigameController extends Node3D
enum State { INACTIVE, INTRO, WAITING_FOR_PLAYER, ACTIVE, SUCCESS, OUTRO, COMPLETE }
signal state_changed(state: int)
signal progress_changed(progress: float)
signal completed(minigame_id: StringName)

@export var definition: MinigameDefinition
func start_minigame() -> void
func complete_objective(amount: int = 1) -> void
func finish_minigame() -> void

# override points, all optional
func _on_intro() -> void
func _on_activate() -> void
func _on_deactivate() -> void
func _on_success() -> void
```

Subclasses override only `_on_activate` and, where needed, `_on_intro` /
`_on_success`. Start, instruction playback, player-presence gating, input disabling
after success, and the hand-back to GameManager live in the base and are never
reimplemented. A new minigame should be a scene plus a controller of roughly
40 to 80 lines.

## data/minigame_definition.gd

```gdscript
class_name MinigameDefinition extends Resource
@export var id: StringName
@export var title: String
@export var instruction_audio: StringName
@export var completion_audio: StringName
@export var required_actions: int = 3
@export var scene: PackedScene
@export var site_id: StringName
@export var concept_tags: PackedStringArray     # concept ids, for the summary
@export var dwell_duration_override: float = 0.0
@export var swipe_threshold_override: float = 0.0
```

## autoload/game_manager.gd  (`GameManager`)

```gdscript
signal city_energy_changed(value: float)         # 0..1
signal minigame_started(id: StringName)
signal minigame_completed(id: StringName)
signal site_restored(site_id: StringName)
signal session_complete(summary: Dictionary)

func start_session() -> void
func advance() -> void                 # picks and opens the next scripted step
func notify_minigame_completed(id: StringName) -> void
func get_completed() -> Array
func get_city_energy() -> float
func get_summary() -> Dictionary       # {sites: {...}, concepts: [...], stars: int}
```

GameManager holds no Kinect code, no tween, no UI node, and no minigame mechanic.

## autoload/audio_manager.gd  (`AudioManager`)

```gdscript
func play_instruction(id: StringName) -> void    # queues, never overlaps narration
func play_sfx(id: StringName) -> void
func play_music(id: StringName) -> void
func stop_instruction() -> void
func set_narration_enabled(v: bool) -> void
```

Callers pass semantic ids only. A missing id logs once and is otherwise silent,
so absent audio never blocks play.

## data/narration_texts.gd  (`NarrationTexts`)

The map from narration id to localization key.

```gdscript
class_name NarrationTexts extends RefCounted
const KEYS: Dictionary                              # narration id -> localization key
static func key_for(id: StringName) -> String       # "" when the id is unknown
static func line_for(id: StringName) -> Dictionary  # {"text", "locale"}, {} when unwritten
static func text_for(id: StringName) -> String      # "" when the id has no words
```

`line_for` is what the narration pump consumes: `locale` is the code whose
table actually served the words, which is what picks the TTS voice. The
words themselves live in `locales/en.json` (plus one other complete locale);
this table maps, it does not hold sentences. The spoken words and the words
on screen are the same words by construction — everything that narrates an
id also shows the text for the key this table maps it to. `tests/test_audio.gd`
fails if an id referenced anywhere in code, scenes or data is missing from
the map, if a map entry is referenced nowhere, or if a mapped key stops
following the `gameplay.<site>.<id>.<kind>` / `calibration.<edge>.prompt`
conventions. `tests/test_localization.gd` guards the words.

## autoload/localization_manager.gd  (`LocalizationManager`)

Player-facing words, one JSON file per language under `locales/`.

```gdscript
signal locale_changed(code: String)

func text(key: String) -> String                  # the words, or the key itself
func lookup(key: String) -> Dictionary            # {"text": String, "locale": String}
func has(key: String) -> bool
func set_locale(code: String) -> void             # persists via SaveManager
func get_locale() -> String
func get_available_locales() -> PackedStringArray
```

Key naming. Keys are named after what the words are, never after the
language, and flattened from the nested JSON to dot keys at load. The domain
nesting is fixed:

- `ui.*` — labels, hints, settings titles (`ui.energy_meter.title`,
  `ui.accessibility.tiles.<tile_id>`, `ui.count` for any "%d of %d")
- `gameplay.<site>.<minigame_id>.instruction | completion` — the words a
  definition shows; `give_back` and `night` are the two scene prompts'
  extra kinds
- `calibration.<edge>.prompt | hint` plus the calibration screen's own
  labels (`calibration.skip`, `calibration.got_it`, ...)
- `completion.*` — the end screen (`completion.sites.<site_id>`,
  `completion.concepts.<concept_id>`, `completion.session_complete`)

Fallback rule. Resolution is active locale -> `en` -> the key itself. A key
missing from the active locale resolves to the English value for that same
key, so a half-finished translation still shows real words everywhere. A key
with no words in any locale is logged once for the life of the process and
resolves to the key string. `lookup` reports which locale served the answer
(`locale == ""` exactly when the key itself was returned), which is what the
narration path uses to pick a voice.

Locale selection. At boot: the value saved through SaveManager wins, matched
by exact code only. Then the OS language (`OS.get_locale_language()`) is
matched against the shipped codes: an exact code wins first, then the single
shipped locale whose code starts with the OS language plus `-` (a pt-BR
system reports `pt` and finds `pt-br`). If two or more shipped locales share
that prefix, prefix matching is skipped and boot falls back to `en` rather
than guessing a regional variant. Boot never writes. `set_locale` refuses
unknown codes with a warning,
persists the choice through `SaveManager.save_locale` immediately, and emits
`locale_changed`. The settings panel's language tile is the production path
to `set_locale`: it cycles `get_available_locales()`, and the panel
re-renders on `locale_changed`. Nothing in the game hardcodes a locale code
except the fallback constant `en`.

Godot's own `Object.tr()` and the CSV translation server are unused by this
project; this system replaces nothing and must not collide with them.

## Narration resolution and the TTS fallback

`play_instruction` resolves each queued id in three steps, and the queue never
stalls at any of them:

1. **Recording wins.** A file in `assets/audio/narration/<id>.ogg` (or `.wav`,
   `.mp3`) is played on the narration player, exactly as before. Dropping a
   recording in later silences the TTS for that id with no code change.
2. **Text-to-speech.** With no file, the words for the id's key are spoken
   through `DisplayServer.tts_speak`, slightly slowed, on the system voice
   that matches the locale that served the words (`LocalizationManager.lookup`
   reports it): preference order is a voice whose language matches, then any
   English voice, then the first voice. A line that fell back to English is
   therefore read by an English voice even when the active locale is not.
   The utterance end is what pumps the queue: `tts_set_utterance_callback` for
   `TTS_UTTERANCE_ENDED` and `TTS_UTTERANCE_CANCELED` both release it, and
   stale callbacks from an utterance `stop_instruction` killed are ignored by
   utterance id, so a late cancel can never cut off a newer line. A watchdog
   releases the queue itself if the engine reports idle for over a second
   without any end callback, and stops the engine first, so a slow-starting
   utterance cannot begin speaking under the next line.
3. **Logged silence.** An id with neither file nor sentence logs
   "no audio for ... continuing silently" once per process and is skipped.
   Text-backed ids are never logged as missing.

Where TTS does not exist at all — the headless/dummy display server of every
test run, or a machine with no voices — `tts_get_voices` comes back empty, TTS
is never initialised, and a text-backed id counts as said immediately: the
queue drains in the same frame it is filled, `_speaking` returns to false, and
no error is printed. That behaviour is asserted by `tests/test_audio.gd`.

`stop_instruction` and `set_narration_enabled(false)` stop both the recorded
player and the TTS engine, and keep their existing meanings. One voice at a
time is unchanged: recorded narration and TTS share the single queue and never
overlap.

## autoload/scene_manager.gd  (`SceneManager`)

```gdscript
signal transition_started(to: StringName)
signal transition_finished(to: StringName)
func open_minigame(id: StringName) -> void
func return_to_city() -> void
func open_calibration() -> void
func open_menu() -> void
func open_settings() -> void
func open_energy_slice() -> void
func open_completion() -> void
```

## autoload/save_manager.gd  (`SaveManager`)

```gdscript
func load_profile() -> AccessibilityProfile
func save_profile(p: AccessibilityProfile) -> void
func mark_tutorial_seen(id: StringName) -> void
func has_seen_tutorial(id: StringName) -> bool
func get_saved_locale() -> String                 # "" when none was saved
func save_locale(code: String) -> void
```

Gameplay must run correctly when the save file is missing or corrupt.

## world

```gdscript
class_name RenewableSite extends Node3D
signal problem_activated(site_id: StringName)
signal problem_resolved(site_id: StringName)
signal energy_output_changed(site_id: StringName, output: float)
@export var site_id: StringName
@export var display_name: String
@export var associated_minigames: Array[StringName]
func activate_problem() -> void
func resolve_problem() -> void
func set_energy_output(v: float) -> void
```

```gdscript
class_name EnergyNetwork extends Node
signal totals_changed(generation: float, demand: float, city_energy: float)
func register_producer(p: EnergyProducer) -> void
func register_consumer(c: EnergyConsumer) -> void
func register_storage(s: EnergyStorage) -> void
func get_city_energy() -> float        # clamp(generation / demand, 0, 1)
func get_surplus() -> float            # generation - demand, may be negative
```

No grid simulation. Sum the producers, compare against demand, clamp. The point
is visible cause and effect, not electrical realism.

`EnergyNetwork` also carries `register_*`'s counterpart `collect_from_groups()`,
a deferred `queue_recalculation()`, a synchronous `recalculate()`, and
`get_generation()` / `get_demand()`. Three exported switches: `feed_game_manager`
pushes the result into `GameManager.set_city_energy`, `auto_collect` picks
members up from the component groups at ready, and `storage_covers_shortfall`
lets batteries fill the gap.

**Zero demand returns 1.0.** A city that wants nothing is a city whose needs are
met, and the division that would otherwise be a crash lives here. Generation with
no demand is also 1.0, never infinity.

Consumers are served highest `priority` first until the budget runs out, which is
the whole of the allocation. `RenewableSite.set_energy_output(v)` takes absolute
units matching `EnergyProducer.maximum_output`, and derives the producer's
efficiency from it so nothing has to hold the same number twice.

```gdscript
class_name CityBuilding extends Node3D
signal lit_changed(lit: bool)
@export var lit_texture: Texture2D
@export var unlit_texture: Texture2D
@export var energy_required: float = 20.0
@export var priority: int = 0
@export var fade_time: float = 0.45
@export var draw_ground_shadow: bool = true
func get_consumer() -> EnergyConsumer
func is_lit() -> bool
```

The building builds its own `EnergyConsumer` and its own two stacked sprites, so
placing one is a position and two textures. It **cross-fades between two
textures** and must never be reduced to dimming one: the lit and unlit pairs
differ in window shape, solid against hollow, and that is a colour-blindness
requirement from `ASSETS.md`.

```gdscript
class_name DayNightController extends Node
signal phase_changed(phase: float)
signal night_changed(is_night: bool)
@export var sky_path: NodePath
@export var world_modulate_path: NodePath
@export var day_sky: Color = Color("2FA8E0")
@export var night_sky: Color = Color("2A3140")
@export var transition_time: float = 2.0
@export var auto_cycle: bool = false
@export var cycle_duration: float = 40.0
var phase: float                      # 0 day .. 1 night
func set_night(night: bool) -> void
func set_phase(value: float) -> void
func snap_phase(value: float) -> void
func is_night() -> bool
```

Under `AccessibilityManager.is_reduced_motion()` there is no easing and no free
running cycle: the tint steps and then holds still. The tint is never the only
cue, because street lights and building windows change shape too.

```gdscript
class_name CityController extends Node3D
signal site_focused(site_id: StringName)
signal camera_arrived(site_id: StringName)
@export var ui_layer_path: NodePath
@export var camera_path: NodePath
@export var energy_network_path: NodePath
@export var day_night_path: NodePath
@export var pan_time: float = 0.9
func get_ui_layer() -> CanvasLayer
func get_energy_network() -> EnergyNetwork
func get_day_night() -> DayNightController
func get_site(site_id: StringName) -> RenewableSite
func get_sites() -> Array[RenewableSite]
func get_focused_site() -> StringName
```

`scenes/city.tscn` carries a `CanvasLayer` named `UILayer` at layer 10,
deliberately empty. The UI layer mounts into it through `get_ui_layer()`; nothing
in `world/` ever adds children to it or reads them. The camera pans to the site
the session script is on, and there is no site selection interaction, because the
player never navigates to an activity.

## Hard rules

- No lives, no game over, no failure state, no score from speed or accuracy.
- Timers exist only when `profile.timers_enabled` is true, and default to off.
- One task on screen at a time.
- Every interactive target is at least 140 px radius at 1920x1080.
- Text always accompanies an icon; an icon never carries meaning alone.
- Either hand works. Nothing requires two hands, a closed hand, or a raised arm.
- Retry is always available and never announced as a failure.


# 3D revision

The project moved from 2D sprites to 3D Kenney models. This section is the
authority wherever it disagrees with anything above.

## The layers did not move

`input/`, all seven autoloads, `data/accessibility_profile.gd`, the minigame
`.tres` definitions and the whole `bridge/` tree are **unchanged**. They deal in
metres and a normalized 0..1 hand position, which never had a dimension. That
was the point of stopping hardware at the adapter and normalization at
AccessibilityManager, and the pivot is the test that it worked.

## Targets are hit in screen space, not world space

The hand cursor stays a 2D overlay. A target does **not** get picked by casting a
ray from the camera into the scene.

```gdscript
# Interactable, replacing normalized_to_canvas
static func normalized_to_screen(viewport: Viewport, normalized: Vector2) -> Vector2
func screen_position(camera: Camera3D) -> Vector2   # camera.unproject_position(global_position)
func contains_cursor(cursor: Vector2, camera: Camera3D) -> bool
@export var screen_radius: float = 140.0            # PIXELS at 1920x1080, not world units
```

This is an accessibility decision and not a shortcut. What a player with limited
motor control can actually hit is a number of pixels on the display. If targets
were spheres in world space, the same object would be easy to select up close and
nearly impossible further down the street, and a player's effective precision
requirement would change every time the camera moved. Projecting the target's
origin to the screen and testing a fixed pixel radius keeps every target the same
difficulty wherever it sits, which is what the 140 px floor is for.

A target whose origin projects behind the camera is never hittable; check
`camera.is_position_behind(global_position)` first.

## Component changes

- `RotatableTarget.visual_path` drives `rotation_degrees.y` on a `Node3D`. Yaw
  only. Solar panels and turbines both turn about the vertical axis, and no
  minigame asks a player to control two axes at once.
- `MovableTarget.step_distance` is now in **world units**, and moves along a
  configurable `@export var push_axis: Vector3 = Vector3.RIGHT`. It is still a
  fixed step per swipe, never scaled by how fast or far the player moved.
- `Highlightable` drives a `StandardMaterial3D` emission and an optional outline
  rather than a 2D modulate. It must not permanently mutate the shared Kenney
  material: duplicate the material on first highlight, or set
  `MeshInstance3D.material_override`. Kenney models in one pack share a single
  colormap material, so writing to it tints every building in the city.
- `CityBuilding` swaps lit and unlit state through emission on its window
  material, not by swapping a `Texture2D`. The lit and unlit states must still
  differ by more than brightness alone, so pair emission with a second cue.

## Camera

One `Camera3D` at a fixed pitch, moving between sites on the `CityController`'s
existing `site_focused` / `camera_arrived` signals. The player never controls it.
Keep the pitch and distance constant between sites so the pixel size of a target
does not drift as the camera travels.

## Models

`assets/models/<pack>/` with the pack's `Textures/colormap.png` kept at that
relative path, because Kenney GLBs reference the atlas externally and import
untextured without it. `assets/kenney/` holds the raw packs and carries a
`.gdignore` so Godot never walks them.

`windmill.glb` exposes its rotor as a child `MeshInstance3D` named `blades`,
which is what `TurbineAnimation` drives from `EnergyProducer.output()`.

## The minigame layer, as built

The signatures in `minigames/base/minigame_controller.gd` above are implemented
exactly as written, with `extends Node3D`. What follows is everything the seven
activities actually rely on that the original section did not name.

### data/minigame_definition.gd, two added fields

```gdscript
@export var clouds_removable: bool = true
@export var uses_stored_energy: bool = false
```

`clouds_removable` is the whole of the difference between session step 3 and
session step 5. True and the clouds over the solar farm can be swept off. False
and they cannot, and the player is routed to the battery instead.
`uses_stored_energy` records that an activity is resolved by drawing on storage
rather than by fixing the generator; it is a label for the summary and never a
branch. Both are read only by `solar_cloud_controller.gd`, and
`scenes/minigames/solar_clouds_battery.tscn` is an inherited scene whose sole
override is which definition the controller is handed.

`MinigameDefinition` also carries `instruction()` and `completion()`, which read
`gameplay.<site_id>.<id>.instruction` / `.completion` from `LocalizationManager`
(active locale, then English) and only then fall back to the resource's
`title`, then the id — completion falls to the shared `ui.done` sentence — so
a half-filled resource still puts words on screen instead of nothing.
`concept_tags` holds concept ids, not sentences; the completion screen reads
their words from `completion.concepts.<id>`.

### MinigameController, additive members

```gdscript
@export var auto_start: bool = true          # off for a test that sets up first
@export var success_hold: float = 2.2        # seconds to watch the consequence
@export var hand_back_to_session: bool = true
var state: int

func minigame_id() -> StringName
func is_input_enabled() -> bool               # _input_enabled and state == ACTIVE
func feedback() -> FeedbackEmitter
func progress() -> float
func show_instruction() -> void
func instruct(text: String, audio_id: StringName = &"", site: StringName = &"") -> void
func clear_instruction() -> void
func power_city(root_path: NodePath, powered: bool = true) -> void
func point_at(highlight: Highlightable, on: bool) -> void

func _on_input_enabled(enabled: bool) -> void   # extra override point
```

`_on_input_enabled` is the fifth override point. The base's enable is blanket
and switches every `Interactable` and `SwipeReceiver` in the subtree at once; an
activity that deliberately shows one target at a time re-applies that here.

`power_city` and `point_at` were each written out longhand in three different
controllers before being moved here. They carry no activity-specific meaning:
one walks a node's children for `CityBuilding`s and sets their consumers, the
other is the pulse-or-stop pair that the one-task-at-a-time rule turns into.

`success_hold` is a pause to watch the water start flowing, not a clock. Nothing
is measured during it and nothing can be lost.

The battery activity reads the calibrated 2D hand position and accepts diagonal
visits to up-left Solar, down-centre Battery, and up-right City. Four
Solar-to-Battery trips fill the four gauge blocks; a Battery-to-City trip
delivers power after sunset. Two Kinect hands can bridge adjacent zones for a
trip, but one hand is sufficient. `visit_hand_position(point)` is gated by
active, tracked input, so a paused or lost player cannot complete a trip.
Parking a hand in one zone adds nothing.

Smart lighting exports `switch_paths: Array[NodePath]` for three district
cabinets. Only the current cabinet's large `DwellTarget` is enabled, and each
activation switches off only its own street lamps. The existing day/night
controller relights all lamps after the third district is complete. Hydro logs
and the turbine branch move a fixed step per swipe and show partial output
before the last step; their step count does not depend on hand speed or range.

### minigames/base, two shared presentation nodes

```gdscript
class_name BatteryGauge extends Sprite3D
@export var storage_path: NodePath
func watch(storage: EnergyStorage) -> void
func blocks() -> int          # 0..4
func refresh() -> void
```

```gdscript
class_name FlowingWater extends Node3D
@export var surfaces: Array[NodePath]         # MeshInstance3Ds to animate
@export var flow_speed: float = 0.35          # UV units per second
@export var flow_direction: Vector2 = Vector2(0.0, 1.0)
@export var water_color: Color
@export var foam_color: Color
@export_range(1, 24) var band_count: int = 6
@export var uv_tiling: Vector2 = Vector2(1.0, 1.0)
@export_range(0.0, 1.0) var softness: float = 0.65
@export var flowing: bool = true              # setter
func scroll_offset() -> float
static func build_band_texture(body: Color, band: Color, bands: int, soften: float) -> ImageTexture
```

Both are presentation with no gameplay in them, both are used by more than one
scene, and both follow the same material rule as `Highlightable`: duplicate the
material per mesh instance, never write to the one the scene file shares.
`FlowingWater` generates its own banded texture, because scrolling the UVs of a
plain coloured material shows nothing and no pack in the project ships water.
Reduced motion stops the scroll; the banding is shape, so the water still reads.

### Scene contract

- `scenes/minigames/<id>.tscn` for each of the eight session steps, which is the
  path `SceneManager` resolves from an id.
- `scenes/minigames/stage.tscn` carries the camera, sun, sky, ground, the
  day/night controller, the UI layer at 10 and the cursor at 80. Every activity
  instances it once and builds its site around the origin. **The camera lives
  there and nowhere else**: targets are picked against a fixed pixel radius, so
  a site that framed itself differently would quietly change how much precision
  the game demands. Pitch -27 degrees, distance 15, field of view 50, matching
  `CityController` and `ASSETS.md`.
- `scenes/minigames/waterwheel.tscn` and `scenes/minigames/street_lamp.tscn` are
  small procedural props shared between an activity and the city scene.
- The instruction panel owns the bottom third of the screen. Nothing the player
  has to see or hit belongs below roughly y 640 at 1920x1080.

### A trap in the .tscn format

A `Transform3D(...)` literal in a scene file lists the basis **row by row**,
which is the transpose of the x/y/z basis vectors. Writing the basis vectors
there instead produces a silently transposed rotation: a camera pitched -27
degrees ends up pitched +27 and renders nothing but sky. Every node added by
this layer uses `position` / `rotation_degrees` / `scale` instead, which cannot
be got backwards.
