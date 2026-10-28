# Code contracts

Every signature here is binding. Agents working in parallel code against this
file, not against each other's source. Change a signature only by changing this
file first and saying so in your report.

Engine: Godot 4.7, GDScript. Typed signals and `class_name` throughout.

## Layer rule

```
bridge process -> addons/utfpr_kinect/core/adapters -> UTFKctInputManager -> UTFKctAccessibilityManager
    -> addons/utfpr_kinect/core/gestures -> minigames/energy_slice -> GameManager
    -> ui + AudioManager
```

An arrow is the only permitted direction of dependency. Concretely:

- Nothing under `addons/utfpr_kinect/` may name a game autoload
  (`LocalizationManager`, `AudioManager`, `SceneManager`, `SaveManager`,
  `GameManager`) or a `res://` path outside the addon. Module screens reach the
  game through `UTFKctHost` hooks and their own signals.
  `tests/test_module_boundary.gd` enforces this.

- Nothing outside `addons/utfpr_kinect/core/adapters/` may mention UDP, JSON, `kinect_v1`, or `kinect_v2`.
- Nothing in `minigames/` or `ui/` may read raw joints. They consume normalized
  values and signals.
- No script may use `get_node("../../..")`. Wire with `@export`, groups, or signals.

## addons/utfpr_kinect/core/models/generic_joint.gd

```gdscript
class_name UTFKctGenericJoint
enum Id { HEAD, TORSO, HIP_CENTER, SHOULDER_LEFT, SHOULDER_RIGHT,
          ELBOW_LEFT, ELBOW_RIGHT, WRIST_LEFT, WRIST_RIGHT,
          HAND_LEFT, HAND_RIGHT }
enum Tracking { NOT_TRACKED = 0, INFERRED = 1, TRACKED = 2 }

static func id_from_wire(key: String) -> int      # "hand_left" -> Id.HAND_LEFT, -1 unknown
static func wire_from_id(id: int) -> String
```

## addons/utfpr_kinect/core/models/joint_data.gd

```gdscript
class_name UTFKctJointData
var position: Vector3          # metres, sensor space
var tracking: int              # UTFKctGenericJoint.Tracking
func is_usable() -> bool       # tracking >= INFERRED
```

## addons/utfpr_kinect/core/models/player_input_state.gd

The single value object every adapter produces and every consumer reads.

```gdscript
class_name UTFKctPlayerInputState
var player_tracked: bool
var joints: Dictionary            # int (UTFKctGenericJoint.Id) -> UTFKctJointData
var source_id: StringName         # &"kinect_v1" | &"kinect_v2" | &"mouse_keyboard"
var body_id: int
var timestamp_ms: int

func get_joint(id: int) -> UTFKctJointData          # null when absent
func shoulder_center() -> Vector3             # midpoint; falls back to torso, then origin
func duplicate_state() -> UTFKctPlayerInputState
```

`UTFKctPlayerInputState` carries raw metres only. Normalization is UTFKctAccessibilityManager's
job, never an adapter's.

## addons/utfpr_kinect/core/adapters/input_adapter.gd

```gdscript
class_name UTFKctInputAdapter extends RefCounted

signal device_announced(info: Dictionary)   # the hello payload
signal device_lost()

func initialize() -> bool
func shutdown() -> void
func is_available() -> bool
func poll(delta: float) -> void             # called once per frame by UTFKctInputManager
func get_player_state() -> UTFKctPlayerInputState
func get_all_player_states() -> Array[UTFKctPlayerInputState]  # every tracked body, fresh objects; base returns the one tracked state
func get_max_bodies() -> int                # bodies tracked at once; base 1, bridges read hello "bodies"
func get_priority() -> int                  # kinect 100, mouse_keyboard 0
func get_source_id() -> StringName
func get_device_info() -> Dictionary        # {} until a hello arrives
func get_player_silhouette() -> Dictionary  # {} when the source has no mask
func get_player_silhouettes() -> Dictionary # body id -> mask; base wraps the single mask
func get_shadow_frame() -> Dictionary       # one 1280x720 label image of every tracked body, {} without one
func is_fallback() -> bool                  # true only for mouse_keyboard

const SOURCE_MOUSE := &"mouse_keyboard"     # compare get_source_id() with these,
const SOURCE_KINECT_V1 := &"kinect_v1"      # never with string literals
const SOURCE_KINECT_V2 := &"kinect_v2"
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

## addons/utfpr_kinect/core/input_manager.gd  (autoload name `UTFKctInputManager`)

```gdscript
signal player_detected()
signal player_lost()
signal adapter_changed(source_id: StringName)
signal swipe_left()
signal swipe_right()
signal lean_changed(direction: int)        # -1 left, 0 centre, +1 right
# Dwell is per hand. Every signal names the hand and the target it holds.
signal hand_dwell_started(hand: StringName, target_id: StringName)
signal hand_dwell_progress_changed(hand: StringName, target_id: StringName, progress: float)
signal hand_dwell_completed(hand: StringName, target_id: StringName)
signal hand_dwell_cancelled(hand: StringName, target_id: StringName)

const HAND_LEFT := &"left"
const HAND_RIGHT := &"right"
const REST_ENTER_Y := 0.10     # normalized height below which a hand is resting
const REST_EXIT_Y := 0.16      # it must rise above this to point again

func is_player_tracked() -> bool
func get_player_state() -> UTFKctPlayerInputState
func get_active_source() -> StringName          # the source driving the cursors
func get_roster_source() -> StringName          # the arbitration winner; the roster reads it
func get_device_info() -> Dictionary

# Body shadows. See addons/utfpr_kinect/docs/KINECT_INTEGRATION.md, "Composed shadows".
func get_shadow_frame() -> Dictionary           # label image plus visible_labels for the seats playing now; {} with the mouse
func get_player_silhouettes() -> Dictionary     # body id -> legacy mask for those seats; {} with the mouse
func get_player_silhouette() -> Dictionary      # the single-player body's legacy mask

# Kinect / mouse hand-off. See addons/utfpr_kinect/docs/KINECT_INTEGRATION.md.
const CONTROL_KINECT := &"kinect"               # Kinect hands on screen: OS cursor hidden, mouse ignored
const CONTROL_MOUSE := &"mouse"                 # everything else; always this with no Kinect
signal control_state_changed(state: StringName)
func get_control_state() -> StringName
func is_mouse_ignored() -> bool                 # true in CONTROL_KINECT

# Per hand. `hand` is &"left" or &"right".
func get_hand_ids() -> Array[StringName]          # [&"left", &"right"]
func is_any_hand_tracked() -> bool                # "hand found": at least one hand TRACKED
func is_hand_tracked(hand) -> bool                # TRACKED this frame
func is_hand_resting(hand) -> bool                # hanging at the player's side
func is_hand_pointing(hand) -> bool               # TRACKED and not resting: may charge a hold
func is_hand_present(hand) -> bool                # pointing, or frozen < 0.6 s and not resting
func is_hand_visible(hand) -> bool                # draw a cursor for it
func get_hand_cursor(hand) -> Vector2             # 0..1, calibrated; frozen while not TRACKED
func set_hand_owner(hand, target_id) -> bool      # false if the other hand holds that target
func get_hand_owner(hand) -> StringName
func get_target_hand(target_id) -> StringName     # which hand holds a target, or &""
func get_hand_dwell_progress(hand) -> float

# Multiplayer roster (opt-in, off by default). See addons/utfpr_kinect/docs/MULTIPLAYER.md.
signal roster_player_joined(slot: UTFKctPlayerSlot)
signal roster_player_left(slot: UTFKctPlayerSlot)
signal roster_slot_changed(slot: UTFKctPlayerSlot, old_body_id: int)
signal roster_player_lost(slot: UTFKctPlayerSlot)
signal roster_player_restored(slot: UTFKctPlayerSlot)
signal multiplayer_changed(enabled: bool)
signal join_mode_changed(mode: StringName)

func get_roster() -> UTFKctPlayerRoster                 # always exists; idle while multiplayer is off
func is_multiplayer_enabled() -> bool
func set_multiplayer_enabled(enabled: bool, persist := false) -> void
func get_join_mode() -> StringName                # &"raise_hand", &"stand_still" or &"either"
func set_join_mode(mode: StringName, persist := false) -> bool
func cycle_join_mode(persist := false) -> StringName
func set_max_players(count: int) -> void          # 1..6, further capped by the device
func get_max_players() -> int
func get_device_max_bodies() -> int

# Per-player pointers and the Play together session. See addons/utfpr_kinect/docs/MULTIPLAYER.md.
const CURSOR_MODE_FOLLOW := &"follow"
const CURSOR_MODE_BOTH_HANDS := &"both_hands"
signal cursor_mode_changed(mode: StringName)
signal pointers_changed(ids: Array[StringName])
signal accepting_joins_changed(accepting: bool)
func get_pointer_ids() -> Array[StringName]       # [left, right], or seated pointers in slot order
func get_cursor_mode() -> StringName
func set_cursor_mode(mode: StringName, persist := false) -> bool
func is_together_active() -> bool                 # multiplayer on, a seat taken, no mouse override
func get_lead_slot() -> int                       # lowest occupied seat, -1 when none
func get_pointer_slot(pointer) -> int             # -1 for left/right
func get_pointer_hand(pointer) -> StringName      # the hand a pointer reads now
func get_pointer_color(pointer) -> Color          # slot colour, white for left/right
func get_pointer_label(pointer) -> String         # "P1".."P6", "" for left/right
func set_accepting_joins(accepting: bool) -> void
func is_accepting_joins() -> bool
func open_lobby_session() -> void                 # multiplayer on for this run, joins open
func close_lobby_session(start: bool) -> void     # start keeps seats; back frees and restores
func is_lobby_open() -> bool
```

Every per-hand call above also takes a pointer id from `get_pointer_ids()`.

Without a seated player, multiplayer never changes the single-player path.
`get_player_state()`, both hand cursors, dwell, gestures and Energy Slice read
the locked body exactly as before, and UTFKctInputManager feeds the roster after that
work each frame from `get_all_player_states()`, which builds separate state
objects. Once a seat is taken, the roster runs first and the lead seat's body
feeds the single-player path, so gameplay follows the lead player.

Both hands are always tracked as two separate cursors. Each hand has a fixed
identity, its own filter, its own dwell, and its own owner. An INFERRED or
missing sample freezes only that hand's cursor, so a flickering hand can never
move the other cursor or swap which cursor is which. With the mouse, only the
right hand exists.

A target belongs to at most one hand: `set_hand_owner` refuses a target the
other hand already holds, so two hands over one tile cannot fire it twice. A
resting hand (below REST_ENTER_Y, with hysteresis up to REST_EXIT_Y) is never
present or pointing, so an arm hanging at the player's side cannot charge
targets along the bottom edge. The mouse never rests.

Swipes and the movement detector read one hand, the primary, which is internal
to UTFKctInputManager. It starts as the right hand and moves to the left hand only
after the right hand has been unable to point for 0.4 s while the left hand
can. There is no single-cursor API any more; scenes use the per-hand calls.

UTFKctInputManager is a facade. Its rules live in helpers beside it in `addons/utfpr_kinect/core/`:
`pointer_holds.gd` (every pointer's record, claim and dwell hold),
`control_handoff.gd` (Kinect and mouse hand-off timing), `joint_smoother.gd`
(per-joint filtering) and `multiplayer/multiplayer_settings.gd` (saved
multiplayer settings and command-line flags). None of them has a
`class_name`; only UTFKctInputManager's own calls are the contract.

UTFKctInputManager owns adapter selection and arbitration: it polls every registered
adapter, and the available adapter with the highest `get_priority()` wins. The
mouse/keyboard adapter is always registered and always available, so the game
runs with no sensor attached. A sensor appearing mid-session takes over; a sensor
disappearing hands control straight back to mouse/keyboard.

## addons/utfpr_kinect/core/accessibility_manager.gd  (`UTFKctAccessibilityManager`)

```gdscript
signal profile_changed(profile: UTFKctAccessibilityProfile)
signal calibration_completed(profile: UTFKctAccessibilityProfile)

func get_profile() -> UTFKctAccessibilityProfile
func observe_hands(state: UTFKctPlayerInputState) -> void   # records both hands for calibration; UTFKctInputManager calls it each frame
func normalize_joint(state: UTFKctPlayerInputState, id: int) -> Vector2  # clamped 0..1; -1,-1 if absent
func get_dwell_duration() -> float
func get_swipe_threshold() -> float      # normalized units, not metres
func get_swipe_max_duration() -> float
func get_movement_sensitivity() -> float
func get_smoothing() -> float
func get_dead_zone() -> float
func is_reduced_motion() -> bool
func is_seated_mode() -> bool
func begin_calibration(axis: int) -> void            # 0 horizontal, 1 vertical
func record_calibration_extreme(axis: int, edge: int) -> bool   # edge -1 min, +1 max
func calibration_sample(axis: int, edge: int) -> Dictionary     # {ok, tracked, hand, offset}
func get_hand_offset(hand: StringName) -> Vector3               # last TRACKED offset from the shoulders
func is_hand_offset_live(hand: StringName) -> bool
func finish_calibration() -> void
func apply_device_defaults(info: Dictionary) -> void  # called on adapter_changed
```

Normalization is body-relative, never sensor-absolute. It lives in one place,
`UTFKctAccessibilityProfile.normalize_joint`, and the UTFKctAccessibilityManager and
`UTFKctPlayerSlot` calls both go through it:

```gdscript
var rel := hand.position - state.shoulder_center()
var nx := inverse_lerp(profile.left_limit, profile.right_limit, rel.x)
var ny := inverse_lerp(profile.down_limit, profile.up_limit, rel.y)
return Vector2(clampf(nx, 0.0, 1.0), clampf(ny, 0.0, 1.0))
```

Calibration reads a named hand for each edge. The left edge comes from the
LEFT hand, the right edge from the RIGHT hand, and up and down from whichever
hand is further along. On up and down a TRACKED hand always beats a frozen
one, and the chosen hand keeps the step until the other is 2.5 cm further, so
two hands at the same height do not trade it every frame. The screen's hold
only measures drift on the axis being calibrated. A hand's last TRACKED
offset stays usable for 600 ms so a single flickering frame does not block a
capture, and if the named hand for a side edge is unseen for 3 s the other
hand stands in and the prompt stops naming a hand.
`record_calibration_extreme` returns false when no usable hand has been seen.

Because the limits come from the player's own demonstrated range, a 10 cm reach
and an 80 cm reach both map to the full 0..1 span, and the result is identical on
v1 and v2. Calibration must also enforce a minimum span (about 6 cm) so a player
who barely moves during calibration does not end up with a hair-trigger cursor.

## addons/utfpr_kinect/core/accessibility_profile.gd

```gdscript
class_name UTFKctAccessibilityProfile extends Resource
const DEFAULT_LEFT_LIMIT := -0.35          # metres, relative to shoulder centre
const DEFAULT_RIGHT_LIMIT := 0.35
const DEFAULT_DOWN_LIMIT := -0.30
const DEFAULT_UP_LIMIT := 0.25
const MINIMUM_SPAN := 0.06                  # calibration and save repair keep at least this
@export var left_limit: float = DEFAULT_LEFT_LIMIT
@export var right_limit: float = DEFAULT_RIGHT_LIMIT
@export var down_limit: float = DEFAULT_DOWN_LIMIT
@export var up_limit: float = DEFAULT_UP_LIMIT
@export var movement_sensitivity: float = 1.0
@export var dwell_duration: float = 1.4     # seconds
@export var input_smoothing: float = 0.25   # 0 none .. 0.9 heavy
@export var smoothing_chosen: bool = false  # the player set input_smoothing; device defaults leave it alone
@export var swipe_threshold: float = 0.32   # normalized units; shorter setting available
@export var swipe_max_duration: float = 1.2
@export var dead_zone: float = 0.02
@export var seated_mode: bool = true
@export var reduced_motion: bool = false

func normalize_joint(state: UTFKctPlayerInputState, id: int) -> Vector2   # clamped 0..1; -1,-1 if absent
```

The profile holds only module fields. Older saves also hold `preferred_hand`,
`auto_hand` and `timers_enabled`. `UTFKctProfileStore` ignores those keys on
load and removes them on the next save. It leaves every other key in the file
alone, so `trail_style`, `background_style`, `voice_instructions` and `locale`
in an old `profile.cfg` survive until SaveManager moves them to
`settings.cfg`.

## addons/utfpr_kinect/core/profile_store.gd  (`UTFKctProfileStore`)

```gdscript
const LEGACY_KEYS: PackedStringArray = ["preferred_hand", "auto_hand", "timers_enabled"]
const LEGACY_PATH: String = "user://profile.cfg"
static func source_path(path: String) -> String  # path if it exists, else LEGACY_PATH if that exists, else path
static func read(path: String, report: Dictionary = {}) -> UTFKctAccessibilityProfile   # never null
static func write(p: UTFKctAccessibilityProfile, path: String) -> Error   # creates parent folders
static func exists(path: String) -> bool
static func repair(p: UTFKctAccessibilityProfile) -> void
```

UTFKctAccessibilityManager owns the file through these:

```gdscript
func set_profile(profile: UTFKctAccessibilityProfile) -> void
func load_profile() -> UTFKctAccessibilityProfile     # reads utfpr_kinect/storage/profile_path
func save_profile(profile: UTFKctAccessibilityProfile = null) -> void
func has_saved_profile() -> bool                      # a calibrated profile is on disk
func last_load_used_defaults() -> bool
```

The game must run correctly when the file is missing or corrupt. Every read is
type checked, and `repair` fixes inverted or zero-width limits. `read` and
`exists` go through `source_path`, so a profile path with no file yet falls
back to the legacy `user://profile.cfg`. `write` always writes the configured
path.

## addons/utfpr_kinect/core/settings.gd  (`UTFKctSettings`)

Reads the module's project settings with
`ProjectSettings.get_setting(name, default)`, so a project that never set one
gets the default.

| Setting | Default | This game |
| --- | --- | --- |
| `utfpr_kinect/storage/profile_path` | `user://utfpr_kinect/profile.cfg` | `user://profile.cfg` |
| `utfpr_kinect/storage/bridge_config_path` | `user://utfpr_kinect/bridge.cfg` | `user://bridge.cfg` |
| `utfpr_kinect/bridge/editor_root` | `addons/utfpr_kinect/bridge` | default |
| `utfpr_kinect/bridge/export_subfolder` | `bridge` | default |
| `utfpr_kinect/bridge/udp_port` | `27015` | default |
| `utfpr_kinect/bridge/autostart` | `true` | default |
| `utfpr_kinect/bridge/default_variant` | `auto` | default |
| `utfpr_kinect/multiplayer/max_players` | `6` | default |
| `utfpr_kinect/multiplayer/join_mode` | `raise_hand` | default |
| `utfpr_kinect/multiplayer/cursor_mode` | `follow` | default |
| `utfpr_kinect/ui/theme` | `res://addons/utfpr_kinect/ui/theme/utfpr_kinect_theme.tres` (`""` inherits) | `res://assets/ui/theme/game_theme.tres` |

```gdscript
const PREFIX := "utfpr_kinect/"
static func get_value(setting: String) -> Variant      # setting without the prefix
static func default_of(setting: String) -> Variant
static func get_string(setting: String) -> String
static func get_int(setting: String) -> int
static func get_bool(setting: String) -> bool
static func profile_path() -> String
static func bridge_config_path() -> String
static func udp_port() -> int
static func ui_theme() -> Theme                        # null when the setting is "": screens inherit
# ui_theme: unset gives the module theme, a path gives that theme, a path that
# does not load warns once and gives the module theme.
static func save_config(config: ConfigFile, path: String) -> Error   # creates parent folders
```

## addons/utfpr_kinect/core/host.gd  (`UTFKctHost`)

What the module asks of the game: words, narration and sounds. Module screens
call these static functions, and each runs a replaceable hook.

```gdscript
const HOOKS: Array[StringName] = [&"text", &"has_text", &"play_instruction",
	&"stop_instruction", &"set_narration_enabled", &"play_sfx"]
class Events extends RefCounted:
	signal locale_changed(code: String)
static var events: Events                  # connect here; static classes cannot declare signals

static func set_hook(hook: StringName, callable: Callable) -> void   # invalid Callable restores the default
static func get_hooks() -> Dictionary
static func set_hooks(hooks: Dictionary) -> void
static func reset() -> void
static func text(key: String) -> String
static func has_text(key: String) -> bool
const NARRATION_KEYS: Dictionary          # narration id -> module text key, every id the screens narrate
static func narration_key(id: StringName) -> String   # "" for an id the module does not narrate
static func narration_text(id: StringName) -> String  # text(narration_key(id))
static func play_instruction(id: StringName) -> void
static func stop_instruction() -> void
static func set_narration_enabled(enabled: bool) -> void
static func play_sfx(id: StringName) -> void
static func notify_locale_changed(code: String) -> void    # emits events.locale_changed
static func set_locale(code: String) -> void               # language of the default text hook
static func get_locale() -> String
static func module_tables() -> Dictionary                  # code -> flat {key -> words}
static func default_text(key: String) -> String
```

With no hooks set, `text` reads `addons/utfpr_kinect/locales/<code>.json`
(then `en`, then the key itself) and the sound hooks do nothing.
LocalizationManager registers `text` and `has_text` and calls
`notify_locale_changed`. AudioManager registers the other four.

## addons/utfpr_kinect/core/gestures

Plain `Node`s. Each reads its thresholds from UTFKctAccessibilityManager on `_ready()`
and again on `profile_changed`. None of them know what a minigame is.

```gdscript
class_name UTFKctSwipeDetector extends Node
signal swiped(direction: int)                  # -1 left, +1 right
@export var cooldown: float = 0.6
func feed(normalized: Vector2, delta: float) -> void
```

```gdscript
class_name UTFKctDwellDetector extends Node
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
class_name UTFKctMovementDetector extends Node
signal moved(normalized_delta: Vector2)
func feed(normalized: Vector2, delta: float) -> void
var horizontal_direction: int
var vertical_direction: int
var normalized_delta: Vector2
```

```gdscript
class_name UTFKctLeanDetector extends Node
signal lean_changed(direction: int)
func feed(state: UTFKctPlayerInputState, delta: float) -> void
```

Swipe uses normalized, calibrated, body-relative displacement, so a small gesture
from a seated player with limited reach clears the same threshold as a large one.
Swipe never scales its effect by speed or distance: one detected swipe is one
discrete event, and the receiver decides how far the object moves.

Dwell tolerates drift up to `cancel_tolerance` without cancelling, and drops
progress gradually rather than snapping to zero when the cursor slips out, so a
tremor does not undo a second of held effort.

## minigames/energy_slice

Three scripts. The scene script owns spawning, hand sampling, drawing and the
overlay. The rules and visuals scripts have no scene dependencies.

```gdscript
class_name EnergySliceRules extends RefCounted
const MAX_LIVES := 3
const RECOVERY_CUTS := 12
const COMBO_WINDOW := 1.4                 # seconds between cuts that keep a combo
var score: int
var lives: int
var combo: int
var recovery_progress: int
var last_cut_time: float

static func is_fossil(kind: StringName) -> bool         # oil, gas, coal
func cut(kind: StringName, elapsed: float) -> Dictionary
    # {"points": int, "life_gained": bool, "mistake": bool}
func miss_fossil() -> void
static func segment_hits_circle(start: Vector2, end: Vector2,
        centre: Vector2, radius: float) -> bool
```

A renewable cut costs a life and resets combo and recovery. A fossil cut scores
`10 * mini(combo, 5)`. Below `MAX_LIVES`, `RECOVERY_CUTS` fossil cuts restore a
life. A missed fossil costs a life and resets the combo only.

```gdscript
# energy_slice_visuals.gd, preloaded as Visuals
const MODELS: Dictionary                  # kind -> PackedScene (Kenney GLB)
static func create_target(kind: StringName) -> Node3D
static func create_fragment(kind: StringName, side: int) -> Node3D   # side -1 or +1
```

`energy_slice.gd` extends `Control` and is the root script of
`scenes/minigames/energy_slice.tscn`. It exposes no API to other scripts. It
calls out to:

- `UTFKctInputManager.get_hand_ids()`, `is_hand_tracked()` and `get_hand_cursor()`
  every frame, and `is_player_tracked()` to freeze play when tracking drops.
- `GameManager.start_round()` when a round starts and
  `GameManager.finish_round(score)` at game over.
- `SceneManager.open_settings()` from the overlay's Settings button.
- `AudioManager.play_sfx` with `confirm`, `lights_off` and `minigame_success`.
- `LocalizationManager.text` with keys under `ui.energy_slice.*`.

Targets are hit in screen space. The hand path between two frames is a 2D
segment, and a target is a pixel circle around its projected position. A
target's difficulty therefore depends on its size on the display, never on its
depth in the 3D scene.

## autoload/game_manager.gd  (`GameManager`)

Round bookkeeping for the current process. Nothing is saved to disk.

```gdscript
signal round_started()
signal round_finished(score: int)

func start_round() -> void
func finish_round(score: int) -> void    # negative scores clamp to 0
func is_running() -> bool
func get_rounds_played() -> int
func get_last_score() -> int
func get_best_score() -> int
```

GameManager holds no Kinect code, no tween, no UI node, and no game mechanic.

## autoload/audio_manager.gd  (`AudioManager`)

```gdscript
func play_instruction(id: StringName) -> void    # queues, never overlaps narration
func play_sfx(id: StringName) -> void
func play_music(id: StringName) -> void
func stop_music() -> void
func stop_instruction() -> void
func set_narration_enabled(v: bool) -> void
func is_narration_enabled() -> bool
func is_speaking() -> bool
func queued_narration_count() -> int
static func select_voice(voices: Array, language: String) -> String
```

Callers pass semantic ids only. A missing id logs once and is otherwise silent,
so absent audio never blocks play. The shipped sound effect ids are `confirm`,
`lights_off` and `minigame_success`.

## data/narration_texts.gd  (`NarrationTexts`)

The map from narration id to localization key. Every narrated line today comes
from a module screen: the four calibration prompts (`calibrate_*`) and the
lobby (`lobby_*`). Those ids and keys live in `UTFKctHost.NARRATION_KEYS`;
`KEYS` here is empty and holds only ids the game adds or overrides.

```gdscript
class_name NarrationTexts extends RefCounted
const KEYS: Dictionary                              # game ids and overrides; empty today
static func key_for(id: StringName) -> String       # KEYS, then UTFKctHost.narration_key; "" when unknown
static func all_keys() -> Dictionary                # the module's ids with KEYS on top
static func line_for(id: StringName) -> Dictionary  # {"text", "locale"}, {} when unwritten
static func text_for(id: StringName) -> String      # "" when the id has no words
```

`line_for` is what the narration queue consumes. `locale` is the code whose
table served the words, and it picks the TTS voice. The words live in
`locales/*.json`. This table maps ids to keys and holds no sentences, so the
spoken words and the words on screen are the same by construction.
`tests/test_audio.gd` fails if an id used in code or scenes is missing from the
map, if a map entry is used nowhere, or if a mapped key stops following the
`calibration.<edge>.prompt` convention. `tests/test_localization.gd` guards the
words.

## autoload/localization_manager.gd  (`LocalizationManager`)

Player-facing words, one JSON file per language under `locales/`.

```gdscript
signal locale_changed(code: String)

func text(key: String) -> String                  # the words, or the key itself
func lookup(key: String) -> Dictionary            # {"text": String, "locale": String}
func text_in(code: String, key: String) -> String # one locale's words, for the language picker
func has(key: String) -> bool
func set_locale(code: String) -> void             # persists via SaveManager
func get_locale() -> String
func get_available_locales() -> PackedStringArray
static func flatten(data: Dictionary, prefix: String = "") -> Dictionary
```

Key naming. Keys are named after what the words are, never after the language,
and flattened from nested JSON to dot keys at load. Two domains exist:

- `ui.*` for labels, hints and settings (`ui.energy_slice.*`,
  `ui.accessibility.tiles.<tile_id>`, `ui.count` for any "%d of %d").
- `calibration.<edge>.prompt | hint` plus the calibration screen's own labels
  (`calibration.skip`, `calibration.got_it` and so on).

Fallback rule. Resolution is active locale, then `en`, then the key itself. A
key missing from the active locale resolves to the English value, so a
half-finished translation still shows real words. A key with no words in any
locale is logged once per process and resolves to the key string. `lookup`
reports which locale served the answer (`locale == ""` exactly when the key
itself came back), and narration uses that to pick a voice.

Locale selection. At boot the value saved through SaveManager wins, matched by
exact code. Otherwise the game uses `pt-br`, or the first shipped locale if
`pt-br` is missing. Boot never writes. `set_locale` refuses unknown codes with a
warning, saves the choice through `SaveManager.save_locale`, and emits
`locale_changed`. The settings panel's language tile is the production path to
`set_locale`. Nothing hardcodes a locale code except `en` (fallback) and
`pt-br` (default).

Module words. At startup the manager merges the module's tables from
`addons/utfpr_kinect/locales/` under this game's tables, for the codes this
game ships. A key in `locales/<code>.json` overrides the module's words for
the same key. The manager then registers itself as the `UTFKctHost` text hook
and calls `UTFKctHost.notify_locale_changed` on every switch.

Godot's own `Object.tr()` and the CSV translation server are unused.

## Narration resolution and the TTS fallback

`play_instruction` resolves each queued id in three steps, and the queue never
stalls at any of them.

1. A recording wins. A file at `assets/audio/narration/<id>.ogg` (or `.wav`,
   `.mp3`) plays on the narration player. Dropping a recording in later
   replaces the TTS for that id with no code change.
2. With no file, the words for the id's key go to `DisplayServer.tts_speak`,
   slightly slowed, on the system voice that matches the locale that served the
   words. Preference order is a voice whose language matches, then any English
   voice, then the first voice. The utterance end releases the queue
   (`TTS_UTTERANCE_ENDED` and `TTS_UTTERANCE_CANCELED`). Stale callbacks from
   an utterance `stop_instruction` killed are ignored by utterance id. A
   watchdog stops the engine and releases the queue if the engine reports idle
   for over a second with no end callback.
3. An id with neither file nor sentence logs "no audio for ... continuing
   silently" once per process and is skipped.

Where TTS does not exist (the headless display server of every test run, or a
machine with no voices) `tts_get_voices` is empty, TTS never initialises, and a
text-backed id counts as said at once. The queue drains in the frame it fills,
with no error. `tests/test_audio.gd` asserts that.

`stop_instruction` and `set_narration_enabled(false)` stop both the recorded
player and the TTS engine. Recorded narration and TTS share one queue and never
overlap.

## autoload/scene_manager.gd  (`SceneManager`)

```gdscript
signal transition_started(to: StringName)
signal transition_finished(to: StringName)
signal scene_unavailable(id: StringName, path: String)

const CALIBRATION_SCENE := "res://addons/utfpr_kinect/ui/calibration.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
const ENERGY_SLICE_SCENE := "res://scenes/minigames/energy_slice.tscn"
const LOBBY_SCENE := "res://addons/utfpr_kinect/ui/lobby.tscn"

func register_scene(id: StringName, path: String) -> void
func open_calibration() -> void
func open_settings() -> void
func open_energy_slice() -> void
func open_lobby() -> void                         # id &"lobby"
func get_current_scene_id() -> StringName
func connect_screen(node: Node) -> void           # wires module screen signals; idempotent
```

A missing scene file shows a developer notice with the path and emits
`scene_unavailable`, never a crash.

Module screens never change scenes. After each scene change SceneManager calls
`connect_screen` on the new scene. It connects `UTFKctCalibrationUI.finished`
and `UTFKctPlayLobby.closed` to `open_energy_slice()`.

## autoload/save_manager.gd  (`SaveManager`)

The game's own settings in `user://settings.cfg`. The profile belongs to the
module (see `UTFKctProfileStore`).

```gdscript
signal settings_changed(settings: GameSettings)
const SETTINGS_PATH: String = "user://settings.cfg"

func get_settings() -> GameSettings               # never null; loaded once, then shared
func save_settings(settings: GameSettings = null) -> void
func reload_settings() -> GameSettings
func get_saved_locale() -> String                 # "" when none was saved
func save_locale(code: String) -> void
```

Until `settings.cfg` exists, the four values are read from the `[profile]`
section of the module's profile file, found the way the module finds it
(`UTFKctProfileStore.source_path(UTFKctSettings.profile_path())`), so an
existing save keeps every value.
The first save writes `settings.cfg` and leaves `profile.cfg` alone. On
startup and on every save SaveManager passes `voice_instructions` to
`AudioManager.set_narration_enabled`.

## data/game_settings.gd  (`GameSettings`)

```gdscript
class_name GameSettings extends RefCounted
const TRAIL_STYLE_COUNT: int = 4
const BACKGROUND_COUNT: int = 3
var trail_style: int = 0          # hand trail colour: 0 blue, 1 orange, 2 green, 3 purple
var background_style: int = 0     # playfield tile: 0 dark, 1 mid, 2 light green
var voice_instructions: bool = true
var locale: String = ""           # "" before the player chose one
```

## ui

```gdscript
# ui/boot.gd, root of scenes/main.tscn
# Installs the debug overlay and connects its recalibrate_requested to
# SceneManager.open_calibration, applies the saved profile, then on the next
# frame opens Energy Slice when UTFKctAccessibilityManager.has_saved_profile()
# is true, calibration otherwise.
```

```gdscript
class_name UTFKctHandCursor extends CanvasLayer
static func to_screen(normalized: Vector2, viewport_size: Vector2) -> Vector2
static func to_normalized(point: Vector2, viewport_size: Vector2) -> Vector2
func is_hint_visible() -> bool
# Draws one pointer per hand (the left one mirrored). A resting hand is dimmed,
# a frozen one half transparent, and a hand gone for 0.6 s is hidden.
```

```gdscript
class_name UTFKctAccessibilityUI            # the settings panel
signal closed()
signal calibration_requested()             # the Calibrate tile
signal defaults_restored()                 # after Reset
const PAGE_ACTIONS: int = 1                # the second module page
const FIRST_HOST_PAGE := 2
@export var allow_calibration: bool = true
func get_page() -> int
func get_page_count() -> int               # module pages plus host pages
func add_page(subtitle_key: StringName, columns: int = 3) -> int
func add_tile(page: int, entry: Dictionary, position: int = -1) -> void
func get_visible_target_ids() -> Array[StringName]
```

`add_tile` entries take `id`, `role` (`&"setting"`, `&"toggle"` or
`&"action"`), `icon`, and optional `title_key`, `note_key`, `explain_key`.
A toggle takes `value` and `toggle` Callables. A setting takes `state`,
`choices` (each choice may carry a `visual` Control) and `choose`. An action
takes `activate` or `opens_page`. The panel saves the profile and re-renders
after every host callback. `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md`
has the full table.

```gdscript
class_name SettingsHost extends Control   # root of scenes/settings.tscn
# Hosts UTFKctAccessibilityUI, calls GameSettingsPages.install(panel), connects
# calibration_requested to SceneManager.open_calibration and closed to
# SceneManager.open_energy_slice.
```

```gdscript
class_name GameSettingsPages extends RefCounted   # ui/game_settings_pages.gd
static func install(panel: UTFKctAccessibilityUI) -> void
static func short_code(code: String) -> String     # "pt-br" -> "PT"
# Adds acc_lang and acc_narration to PAGE_ACTIONS, an acc_look tile that opens
# a look page with acc_trail and acc_background, and resets those settings on
# defaults_restored. Reads and writes GameSettings through SaveManager.
```

```gdscript
class_name UTFKctDebugOverlay extends CanvasLayer   # F1
signal recalibrate_requested()                       # F2
static func install(tree: SceneTree) -> CanvasLayer
static func add_section(title: String, rows: Callable) -> void   # rows() -> Dictionary; same title replaces
static func remove_section(title: String) -> void
static func get_section_titles() -> PackedStringArray
# GameManager adds the SESSION section (rounds played, last and best score).
```

```gdscript
class_name UTFKctPlayLobby extends Control     # root of addons/utfpr_kinect/ui/lobby.tscn
func get_prompt_slot() -> int            # seat being asked for, -1 when full
func is_start_enabled() -> bool          # at least one seat taken
func is_waiting_for_sensor() -> bool
func get_prompt_key() -> String          # locale key of the prompt line
func get_last_spoken() -> Array[StringName]   # narration ids of the last announcement
func get_seat_cards() -> Array[PanelContainer]
func refresh() -> void                   # re-read the roster; runs every frame
signal closed(start: bool)              # Start true, Back and ui_cancel false
# Tiles &"lobby_start" (primary) and &"lobby_back" (nav). Opens a lobby session
# on _ready; Start, Back and ui_cancel close it and emit closed. The host
# decides where to go next. Leaving any other way while it is open closes it
# as Start.
```

```gdscript
class_name UTFKctDwellTile extends PanelContainer
signal activated()
signal focus_changed(focused: bool)
@export var target_id: StringName
@export var enabled: bool = true
func contains_cursor() -> bool                 # any hand over the tile
func contains_hand(hand: StringName) -> bool    # a present hand over the tile
func has_hand(hand: StringName) -> bool
func is_focused() -> bool
func set_enabled(value: bool) -> void
```

A tile claims one hand at a time, and only a TRACKED, raised hand can make a
new claim. A frozen hand keeps a claim it already has for the grace period but
cannot take a free tile from a hand that is really there. A second hand over
the same tile only lights the focus ring. If the charging hand leaves, the other hand starts its own hold.
A tile fires once per hold and re-arms only after every hand has left it.

`UTFKctDwellProgress` (a `Sprite2D`) draws the dwell ring; `only_hand` limits it to
one hand's holds. `addons/utfpr_kinect/ui/calibration_ui.gd` runs the four-step calibration (left
hand left, right hand right, both hands up, both hands down). It saves the
profile and emits `finished(skipped: bool)` (class `UTFKctCalibrationUI`)
when it finishes or is skipped. Calibration and the lobby re-read their words
on `UTFKctHost.events.locale_changed`. Either screen logs one warning per
process when its signal fires with nothing connected.

## addons/utfpr_kinect/plugin.gd

`plugin.cfg` names this `@tool` EditorPlugin. Enabling the plugin registers
the module project settings with their hints, adds the autoloads
`UTFKctAccessibilityManager` then `UTFKctInputManager`, and adds any missing
input actions (`debug_swipe_left`, `debug_swipe_right`,
`debug_toggle_overlay`, `debug_recalibrate`, `calibration_skip`). It never replaces an action the
project already has. If `UTFKctInputManager` is listed before
`UTFKctAccessibilityManager`, enabling moves it after. Disabling removes the two autoloads and keeps the
settings and actions. Module code checks `InputMap.has_action` before every
action lookup, so a missing action costs that shortcut and nothing else.

## Models

Kenney GLBs live under `assets/models/<pack>/` with the pack's
`Textures/colormap.png` kept at that relative path, because the GLBs reference
the atlas externally and import untextured without it. `assets/kenney/` holds
the raw packs and carries a `.gdignore` so Godot never walks them. Kenney
models in one pack share a single colormap material, so tint a duplicate or a
`material_override`, never the shared material.

## Hard rules

- Timers exist in Energy Slice itself (spawn pacing), but no menu, setting or
  calibration step has a deadline.
- A lost track freezes play. It never costs a life.
- Settings tiles are at least 280 px on a side, and a tile keeps focus for
  24 px past its edge so a tremor does not drop a dwell.
- Text always accompanies an icon. An icon never carries meaning alone.
  Fossil and renewable targets differ in shape as well as colour.
- Either hand works, and both work at once. Nothing requires two hands, a
  closed hand, or a raised arm. There is no hand setting. The one exception is
  taking a seat in Play together, which defaults to a raised hand;
  `stand_still` join mode offers a route without one.
- Play again is always one button away. The end panel says "Run over" and
  shows the score, not a failure message.
