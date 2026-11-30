# Code contracts

Every signature here is binding. Code against this file, not against another
module's source. Change a signature only by changing this file first.

Engine: Godot 4.7, GDScript. Typed signals and `class_name` throughout.

## Layer rule

```
bridge process -> addons/utfpr_kinect/core/adapters -> UTFKctInputManager -> UTFKctAccessibilityManager
    -> addons/utfpr_kinect/core/gestures -> minigames/common -> minigames/<id> -> GameManager
    -> ui + AudioManager
```

`<id>` is any registered minigame: `energy_slice`, `sort_it`, `plant_city`,
`traffic`, `ecobot` or `salvar_e_descartar`. A minigame never names another minigame.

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

# Hand shapes. Kinect v2 and the mouse report them; Kinect v1 never does.
# See addons/utfpr_kinect/docs/KINECT_INTEGRATION.md, "Hand shapes".
const HAND_STATE_UNKNOWN := 0
const HAND_STATE_OPEN := 1
const HAND_STATE_CLOSED := 2
const HAND_STATE_LASSO := 3
signal hand_state_changed(pointer: StringName, state: int)
func supports_hand_states() -> bool               # for the source behind get_pointer_ids()
func supports_hand_states_for(pointer) -> bool    # false for a pointer not in get_pointer_ids()
func get_hand_state(pointer) -> int               # debounced; UNKNOWN when unsupported, untracked or resting
func is_hand_closed(pointer) -> bool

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
func get_lead_slot() -> int                       # seat a head touch chose, else lowest occupied, -1 when none
func set_game_in_progress(in_progress: bool) -> void   # true for a round: head touches leave the seats alone
func is_game_in_progress() -> bool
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

Only pointers in `get_pointer_ids()` emit `hand_state_changed`, so in
together mode read the seat pointer ids, not `&"left"` and `&"right"`. A
pointer that is removed or hidden while its last state was not UNKNOWN emits
`hand_state_changed(pointer, HAND_STATE_UNKNOWN)` first. Handle UNKNOWN, for
example by dropping a grab, before any `supports_hand_states()` early return.
The mouse's left button held is a closed right hand, with no debounce. Tests
call `set_test_hand_states_supported(on)` to force the answer.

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

## data/minigames.gd

The registry. Preload it by path; it has no `class_name`.

```gdscript
extends RefCounted
const ALL: Array[Dictionary]                       # {"id", "scene", "icon", "accent"} and optional "music", in hub order
static func available() -> Array[Dictionary]       # entries whose scene exists, plus title_key and tagline_key
static func filter_available(entries: Array[Dictionary]) -> Array[Dictionary]
static func find(id: StringName) -> Dictionary     # whether or not the scene exists; {} when unknown
static func is_registered(id: StringName) -> bool
static func scene_path(id: StringName) -> String   # "" when unknown
```

`title_key` is `ui.<id>.title` and `tagline_key` is `ui.<id>.tagline`. The
registry holds no words, so a game that has not landed leaves no dangling key.
`music` names the track when it differs from the id. EcoBot uses `plant_city`
and Salvar e Descartar uses `sort_it`.

## data/ui_icons.gd

Finds an icon by file name. Preload it by path; it has no `class_name`.

```gdscript
extends RefCounted
const MODULE := "res://addons/utfpr_kinect/ui/theme/icons/"
const GAME := "res://assets/ui/theme/icons/"
static func path(file: String) -> String           # MODULE + file when the module ships it, GAME + file otherwise
```

An icon the module ships lives only in the module. The rest stay in
`assets/ui/theme/icons/`.

## minigames/common/minigame_base.gd

The minigame shell. A new minigame's root script extends it by path with
`extends "res://minigames/common/minigame_base.gd"` and is the root of
`scenes/minigames/<id>.tscn`, a full-rect `Control`. Energy Slice, Sort it, Plant
the city and Traffic conductor do. EcoBot and Salvar e Descartar do not.

```gdscript
extends Control
enum Phase { READY_CHECK, COUNTDOWN, PLAY }
const READY_HOLD_SECONDS := 1.0
const COUNTDOWN_SECONDS := 3.0
const PAUSE_MAX_SPEED := 420.0              # px/s; a faster hand never charges the pause corner
const TEAL, AMBER, ACCENT, TEXT_OUTLINE     # shared colours
const SHARED_TEXT_KEYS: Dictionary          # short name -> ui.minigame.* key

# Hooks. The first two are required.
func _minigame_id() -> StringName           # the registry id
func _text_keys() -> Dictionary             # at least title, tagline, instructions, gesture
func _build_game() -> void                  # play-area nodes; runs before the HUD exists
func _build_hud_items(row: HBoxContainer) -> void   # add _hud_panel(name) panels
func _on_layout_changed() -> void
func _on_hud_refresh() -> void              # from _update_hud()
func _on_frame(delta: float) -> void        # every frame, whatever the state
func _on_round_started() -> void
func _on_round_process(delta: float) -> void    # PLAY only, unpaused, a player tracked
func _on_round_paused(now_paused: bool) -> void
func _on_game_over(score: int) -> void
func _game_hold_prefix() -> String          # the game's own hold target prefix, or ""

# Calls for the game.
func _finish_round(score: int) -> void      # records the score, shows game over
func _is_round_live() -> bool               # running, unpaused, PLAY, a player tracked
func _claim_game_target(hand: StringName, target_id: StringName, prefix: String = "") -> void
func _release_holds_with_prefix(prefix: String) -> void
func _seat_count() -> int                   # active seats in together play, else 1
func _reduced_motion() -> bool              # the profile's reduced_motion
func _game_hand_ids() -> Array[StringName]  # seat pointers in together play, else left and right
func _has_tracked_hand() -> bool
func _has_active_player() -> bool
func _cursor_point(hand: StringName) -> Vector2
func _is_small() -> bool                    # width under 900 px
func _hud_margin() -> float
func _hud_panel(panel_name: String) -> PanelContainer
func _update_hud() -> void
func _outline_label(label: Label, outline: int) -> void
func _draw_centered(value: String, baseline: Vector2, font_size: int, ink: Color,
        max_width: float = -1.0, canvas: CanvasItem = null) -> void
func _t(key: String) -> String              # words for a short name from _text_keys() or SHARED_TEXT_KEYS
func _show_overlay(title: String, explanation: String, primary_text: String, action: Callable,
        together: bool = false) -> void
func _show_title() -> void                  # override for a custom panel
func _show_pause() -> void
func _show_game_over() -> void
var _pointers: Dictionary                   # pointer id -> screen point, read each frame
var _hand_speeds: Dictionary                # pointer id -> smoothed px/s
var _running: bool
var _paused: bool
var _phase: Phase
var _round_over: bool
```

Rules for a minigame:

- Never override `_ready`, `_process` or `_exit_tree`. An `_input` override
  calls `super(event)`.
- Never redeclare a shell member or constant.
- Every string goes through `_t()`. `ui.<id>.title` and `ui.<id>.tagline`
  appear in `_text_keys()`. A `game_over_hint` holds exactly one `%d`.
- The game stays fully playable when `supports_hand_states()` is false.

`_finish_round` does nothing outside a round. Otherwise it calls
`GameManager.finish_round(score, _minigame_id())`, then `_on_game_over`, then
`_show_game_over`. `_claim_game_target` is one frame of one hand's claim. The
hand keeps what it holds. It takes `target_id` only if it is pointing, the
target is free, and it holds nothing or a target under `prefix`. Otherwise it
lets go of a target under `prefix`. It never touches holds under another
prefix, so shell buttons, game targets and module tiles never release each
other. Call it once per hand per frame. The shell releases the game's prefix
in `_exit_tree`.

The overlay always has Settings, which calls `SceneManager.open_settings()`,
and Games, which calls `SceneManager.open_hub()`. With `together` true it
adds Play together, which calls `SceneManager.open_lobby()`. The default
title panel passes true.

## minigames/common/stage_viewport.gd

Static builders for a minigame's 3D layer. Preload as `StageViewport`.

```gdscript
extends RefCounted
static func add_viewport(parent: Control, node_name: String, viewport_size: Vector2i = Vector2i.ZERO,
        transparent: bool = true) -> SubViewport
static func add_camera(parent: Node, ortho_size: float, keep_aspect: Camera3D.KeepAspect = Camera3D.KEEP_WIDTH,
        at: Vector3 = Vector3(0, 0, 20)) -> Camera3D
static func add_environment(parent: Node, ambient: Color, ambient_energy: float,
        background: Color = Color.TRANSPARENT) -> WorldEnvironment
static func add_light(parent: Node, rotation: Vector3, energy: float,
        color: Color = Color.WHITE) -> DirectionalLight3D    # rotation in degrees
static func load_model(path: String) -> Node3D               # never null
```

`add_viewport` adds a full-rect, stretching `SubViewportContainer` named
`node_name` that ignores the mouse. It holds a `SubViewport` with
`own_world_3d` and `UPDATE_ALWAYS`, and returns the viewport; the container is
its parent. `add_camera` makes an orthographic camera current. `load_model`
returns an empty `Node3D` named `MissingModel` for a missing, unimported or
non-3D scene and warns once per path. Use it instead of
`load(path).instantiate()`.

## minigames/sort_it, minigames/plant_city, minigames/traffic

Each game is a shell script plus a scene-free rules class that its suite
drives directly.

| Game | Scene script | Rules class | Stage | Hold prefix | Suite |
| --- | --- | --- | --- | --- | --- |
| Sort it | `sort_it.gd` | `SortItRules` | built in `sort_it.gd` with `StageViewport` | `sort_it_target_` | `tests/test_sort_it.gd` |
| Plant the city | `plant_city.gd` | `PlantCityRules` | `plant_city_stage.gd` (`Node3D`) | `plant_city_play_` | `tests/test_plant_city.gd` |
| Traffic conductor | `traffic.gd` | `TrafficRules` | `traffic_stage.gd` (`Node3D`) | `traffic_signal_` | `tests/test_traffic.gd` |

Every rules class defines `EASY`, `NORMAL` and `HARD` with the values of
`GameSettings.DIFFICULTY_*` and a `TUNING` array in difficulty order
(Sort it's is `DIFFICULTIES` in `sort_it_config.gd`), and
none of them reads an autoload. `SortItRules` preloads the input manager
script only for its `HAND_STATE_*` constants. The scene scripts read
`SaveManager.get_settings().difficulty` when a round starts, connect
`UTFKctInputManager.hand_state_changed`, and load their GLBs from
`assets/models/<id>/` through `StageViewport.load_model`. Traffic instead
loads the Kenney kit folders its stage names, keeps its tuning in
`traffic_config.gd`, and reads Left, Right, Up, Down and Space.

## minigames/ecobot, minigames/salvar_e_descartar

Neither root script extends the shell. Each keeps its own start, pause and result
screens on purpose. They integrate through `SceneManager.open_settings()`,
`SceneManager.open_hub()` and `GameManager.finish_round(score, id)`, and the hub
opens them with `SceneManager.open_minigame(id)` like any other game. Neither reads
`GameSettings.difficulty`.

| Game | Scene script | Rules | Score sent to `finish_round` | Suite |
| --- | --- | --- | --- | --- |
| EcoBot | `ecobot.gd`, with `ecobot_assets.gd`, `ecobot_scanner.gd` and `smart_bin_tile.gd` | `EcoTrashCatalog` in `ecobot_catalog.gd`, `EcoSessionState` in `ecobot_session.gd` | items sorted in the last phase, 12 | `tests/test_ecobot.gd` |
| Salvar e Descartar | `salvar_e_descartar.gd` | in the scene script | right placements across the 3 phases, at most 18 | `tests/test_salvar_e_descartar.gd` |

Their spoken lines are `ecobot_*` and `salvar_descartar_*` in
`data/narration_texts.gd`. Salvar e Descartar reads `GameSettings.background_style`
for its start screen only, because each phase has its own background.

## minigames/energy_slice

The scene script owns spawning, hand sampling, drawing and the overlay. The
rules, throws and visuals scripts have no scene dependencies. The fire script
is a `Node2D` that the scene creates only while extra graphics are on.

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
const MODELS: Dictionary                  # kind -> PackedScene (Kenney GLB, style 0)
const STYLIZED_DIR := "res://assets/models/stylized/"   # <kind>.glb, style 1
const STYLE_KENNEY := 0
const STYLE_STYLIZED := 1
const FOSSIL_GLOW := Color("ff8a2a")      # outline and rim around oil, gas, coal
const CLEAN_GLOW := Color("3f9dff")       # outline and rim around water, wind, solar
const OUTLINE_WIDTH := 0.06               # fitted model units; longest side is 1
const OUTLINE_STRENGTH := 0.9
const EXTRA_OUTLINE_WIDTH := 0.085        # with extra graphics on
const EXTRA_OUTLINE_STRENGTH := 1.2
const RIM_STRENGTH := 0.5
const ROTOR_TURNS_PER_SECOND := 1.5
const CALM_ROTOR_TURNS_PER_SECOND := 0.25 # under reduced motion

static func create_target(kind: StringName, style: int = 0) -> Node3D
static func create_fragment(kind: StringName, side: int, style: int = 0) -> Node3D   # side -1 or +1
static func rotor_of(actor: Node3D) -> Node3D                 # the wind model's Rotor, else null
static func turn_rotor(rotor: Node3D, delta: float, calm: bool) -> void
static func apply_extra(actor: Node3D, on: bool) -> void      # extra outline and rim light, or plain
static func fire_material(fossil: bool, amount: float, flicker: bool, phase: float) -> ShaderMaterial
static func ignite(fragment: Node3D, material: ShaderMaterial) -> void
static func bounds_in(root: Node3D) -> AABB                   # model meshes only, in root's space
```

`style` 1 loads `STYLIZED_DIR + kind + ".glb"` on demand. If that file is
missing, the prop falls back to the Kenney model, so the game runs before set B
is imported. Every prop is fitted so its longest side is 1 and centered on the
bounds of its meshes, measured through every node transform, so it spins about
its middle. Each mesh gets a child `Outline` hull drawn by
`shaders/model_outline.gdshader`: a copy of the mesh pushed out along normals
averaged across every vertex at the same position, so hard edges do not crack.
Fits, tinted materials, hulls and outline materials are cached per kind and
style, so a throw builds none of them. `apply_extra` and `fire_material` use
`shaders/model_rim.gdshader` as a `material_overlay`. Its fire flicker stays at
or below about 1.3 Hz, and `flicker` false holds it steady.

```gdscript
# energy_slice_throws.gd, preloaded as Throws. Static functions on plain values
# and target dictionaries.
const EASY := 0                           # same values as GameSettings.DIFFICULTY_*
const NORMAL := 1
const HARD := 2
enum Throw { STRAIGHT, ANGLED, HIGH }
enum Stage { RISE, HOVER, FALL }          # Easy only
const GRAVITY_PER_HEIGHT := 0.91          # screen heights per s^2 at pace 1
const EASY_HOVER_SECONDS := 1.5
const EASY_FALL_GRAVITY_START := 3.0 / 9.8
const EASY_GRAVITY_RAMP_SECONDS := 1.2
const EASY_BOB_SHARE := 0.010             # of the screen height
const EASY_BOB_HZ := 0.6
const HARD_ANGLED_SHARE := 0.30
const HARD_HIGH_SHARE := 0.25             # the remaining 0.45 are straight
const HARD_EDGE_MIN := 0.03               # angled start, share of width in from the edge
const HARD_EDGE_MAX := 0.08
const HARD_CROSS_MIN := 0.5               # share of width an angled throw crosses
const HARD_CROSS_MAX := 1.0
const HARD_HIGH_OVER_MIN := 0.10          # high peak, share of height above the top
const HARD_HIGH_OVER_MAX := 0.40

static func gravity(screen_height: float, pace: float) -> float          # px/s^2
static func launch(screen_height: float, board_bottom: float, radius: float,
        orb_reach: float, stagger: float, pace: float) -> Dictionary      # {"y", "vy", "peak"}
static func pick_throw(roll: float) -> int                               # Throw for a roll in 0..1
static func edge_share(from_left: bool, roll: float) -> float            # angled start x, share of width
static func flight_seconds(vy: float, g: float) -> float                 # back to start height
static func angled_vx(screen_width: float, from_left: bool, cross: float, vy: float, g: float) -> float
static func high_vy(start_y: float, screen_height: float, over: float, g: float) -> float
static func new_state(difficulty: int, throw_type: int, screen_height: float) -> Dictionary
static func fall_gravity_scale(fall_time: float) -> float                # Easy, 3/9.8 up to 1.0
static func advance(target: Dictionary, delta: float, g: float, calm: bool) -> void
```

`advance` moves a target dictionary's `position` and `velocity` by `delta`.
Normal and Hard apply `g` every step. Easy scales `g` by `easy_gravity_share(vy, g)`, kept in
`time_scale`, which eases to `EASY_SLOW_MIN_GRAVITY` at speed 0 and back. The scene merges `new_state()` into each
target and chooses the throw type, start x and velocity.

```gdscript
# energy_slice_fire.gd, preloaded as ComboFire. Extends Node2D.
const HEAT_START_COMBO := 2               # first combo with heat
const HEAT_FULL_COMBO := 8                # heat 1.0 from here
const CAPACITY := 160                     # particle ring size
const FLAMES_PER_SECOND := 80.0           # per hand at heat 1.0
const SMOULDER_EMBERS_PER_SECOND := 26.0  # per burning piece at strength 1.0
const GLOW_HEIGHT := 0.34                 # share of the screen height
var glow: ColorRect                       # bottom-edge glow; the host parents it

static func heat_for(combo: int, since_cut: float) -> float   # 0 past COMBO_WINDOW
func set_calm(calm: bool) -> void         # true clears particles and freezes the glow
func random_phase() -> float              # own RNG, so the throw sequence never shifts
func get_heat() -> float
func live_particles() -> int
func clear() -> void
func dispose() -> void                    # frees glow with this node
func tick(delta: float, heat: float, heads: Dictionary, flame_size: float) -> void
func burst(point: Vector2, count: int) -> void
func smoulder(point: Vector2, strength: float, delta: float) -> void
```

`heat_for` is `(combo - 1) / 7` from combo 2, clamped to 1.0, so combo 2 gives
about 0.14 and combo 8 gives 1.0. `tick` takes `heads` as hand id to trail
head point. While calm, `tick` spawns no flames and `burst` and `smoulder` do
nothing. Particles live in packed arrays of `CAPACITY`, and a new one
overwrites the oldest when the ring is full.

`energy_slice.gd` extends the minigame shell and is the root script of
`scenes/minigames/energy_slice.tscn`. It exposes no API to other scripts. It
calls out to:

- `UTFKctInputManager.is_hand_tracked()` and the shell's `_cursor_point()`
  every frame for each of `_game_hand_ids()`, and
  `UTFKctInputManager.get_shadow_frame()` for the body shadows.
- The shell's `_finish_round(score)` at zero lives, which reports to
  `GameManager.finish_round(score, &"energy_slice")`.
- `StageViewport` for its 3D layer.
- `SaveManager.get_settings()` and `settings_changed` for the trail,
  background, difficulty, model style and extra graphics.
  `difficulty` is read when a round starts, `model_style` applies to the next
  throw, and `extra_graphics` switches every prop on screen at once.
- `AudioManager.play_sfx` with the ids listed in `docs/ASSETS.md`.
- `LocalizationManager.text`, through `_t()`, with keys under
  `ui.energy_slice.*` and the shared `ui.minigame.*`.

The shell claims the overlay buttons and the pause corner for one pointer
through `UTFKctInputManager.set_hand_owner()` and presses them on
`hand_dwell_completed`. The module runs the holds, so the menus follow the
same dwell timing, drift and seat rules as every `UTFKctDwellTile`.

Targets are hit in screen space. The hand path between two frames is a 2D
segment, and a target is a pixel circle around its projected position. A
target's difficulty therefore depends on its size on the display, never on its
depth in the 3D scene.

## autoload/game_manager.gd  (`GameManager`)

Round scores per minigame for the current process, shown in the debug
overlay's SESSION section as one row per game. Nothing is saved to disk, and
a round left through Settings, Games or Play together is not counted.

```gdscript
func finish_round(score: int, minigame_id: StringName) -> void   # negative scores clamp to 0
func get_scores(minigame_id: StringName) -> Dictionary           # {"rounds", "last", "best"}, all 0 before the first round
```

The minigame id has no default. A minigame never calls `finish_round`
directly; the shell's `_finish_round(score)` passes the id.

GameManager holds no Kinect code, no tween, no UI node, and no game mechanic.

## autoload/audio_manager.gd  (`AudioManager`)

```gdscript
func play_instruction(id: StringName) -> void    # queues, never overlaps narration
func play_sfx(id: StringName, vary: bool = false) -> void
func stop_instruction() -> void
func set_volume(percent: int) -> void
func play_music(id: StringName) -> void
func music_id() -> StringName
func set_music_volume(percent: int) -> void
func use_tts_process(path: String, arguments: PackedStringArray) -> void
func set_narration_enabled(v: bool) -> void
func is_narration_enabled() -> bool
func is_speaking() -> bool
func queued_narration_count() -> int
static func select_voice(voices: Array, language: String) -> String
```

`SceneManager` calls `stop_instruction` on every scene change and picks the music:
`menu` for the hub and credits, for a minigame the registry entry's `music` or else a
track named after the id, and no change for settings, the lobby and calibration.

On Windows, speech runs in a separate PowerShell process (`autoload/tts_process.gd`),
because the engine synthesizes speech inside `DisplayServer.process_events`, which
only runs on the main thread, and that stalls the game. If the process fails,
`AudioManager` falls back to the engine's TTS.

Callers pass semantic ids only. A missing id logs once and is otherwise silent,
so absent audio never blocks play. `docs/ASSETS.md` lists the shipped sound effect ids.

## data/narration_texts.gd  (`NarrationTexts`)

The map from narration id to localization key. The module screens narrate the
four calibration prompts (`calibrate_*`) and the lobby (`lobby_*`). Those ids and
keys live in `UTFKctHost.NARRATION_KEYS`. `KEYS` here holds only ids the game adds
or overrides: EcoBot's `ecobot_*` and Salvar e Descartar's `salvar_descartar_*`.

```gdscript
class_name NarrationTexts extends RefCounted
const KEYS: Dictionary                              # game ids and overrides
static func key_for(id: StringName) -> String       # KEYS, then UTFKctHost.narration_key; "" when unknown
static func all_keys() -> Dictionary                # the module's ids with KEYS on top
static func line_for(id: StringName) -> Dictionary  # {"text", "locale"}, {} when unwritten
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
```

Loading, flattening and the active-then-English fallback are the module's
`UTFKctHost.load_tables()` and `UTFKctHost.find_text()`, so game and module
words follow one rule.

Key naming. Keys are named after what the words are, never after the language,
and flattened from nested JSON to dot keys at load. Two domains exist:

- `ui.*` for labels, hints and settings (`ui.<minigame id>.*`, the shell's
  shared `ui.minigame.*`, `ui.hub.*`,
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
signal scene_unavailable(id: StringName, path: String)

const CALIBRATION_SCENE := "res://addons/utfpr_kinect/ui/calibration.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
const LOBBY_SCENE := "res://addons/utfpr_kinect/ui/lobby.tscn"
const HUB_SCENE := "res://scenes/hub.tscn"
const HUB_ID := &"hub"

func register_scene(id: StringName, path: String) -> void
func open_calibration() -> void
func open_settings() -> void
func open_credits() -> void
func open_hub() -> void
func open_minigame(id: StringName) -> void       # a data/minigames.gd id; an unknown id reports like a missing scene
func open_lobby() -> void                         # id &"lobby"
func get_current_scene_id() -> StringName
func get_return_target() -> StringName           # HUB_ID or a registry id; HUB_ID at start
func set_return_target(id: StringName) -> void   # ignores anything but HUB_ID or a registry id
func open_return_target() -> void
func connect_screen(node: Node) -> void           # wires module screen signals; idempotent
```

`open_energy_slice()` is gone. Use `open_minigame(&"energy_slice")`.
`register_scene` overrides the path for any id, including the hub and a
minigame id. Every successful scene change to the hub or a registry id also
sets the return target.

A missing scene file shows a developer notice with the path and emits
`scene_unavailable`, never a crash.

A scene change to a minigame plays the track its registry entry names in `music`,
or the track named after its id when the entry has no `music` key.

Module screens never change scenes. After each scene change SceneManager calls
`connect_screen` on the new scene. It connects `UTFKctCalibrationUI.finished`
to `open_hub()` and `UTFKctPlayLobby.closed` to `open_return_target()`.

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

Every value lives in the `[game]` section of `settings.cfg`, and the save time
in `[meta]` as `saved_at`.

| Key | Type | Default | `GameSettings` field |
| --- | --- | --- | --- |
| `trail_style` | int | 0 | `trail_style` |
| `background_style` | int | 0 | `background_style` |
| `voice_instructions` | bool | true | `voice_instructions` |
| `difficulty` | int | 1 (Normal) | `difficulty` |
| `model_style` | int | 0 (Kenney) | `model_style` |
| `extra_graphics` | bool | false | `extra_graphics` |
| `traffic_one_signal` | bool | `ONE_SIGNAL_DEFAULT` in `traffic_config.gd` (false) | `traffic_one_signal` |
| `dyslexic_font` | bool | false | `dyslexic_font` |
| `locale` | String | none | `locale`, written only once chosen |

Each read is type checked. A wrong type or an index outside its table gives
the default for that key alone.

Until `settings.cfg` exists, the values are read from the `[profile]`
section of the module's profile file, found the way the module finds it
(`UTFKctProfileStore.source_path(UTFKctSettings.profile_path())`), so an
existing save keeps every value.
The first save writes `settings.cfg` and leaves `profile.cfg` alone. On
startup and on every save SaveManager passes `voice_instructions` to
`AudioManager.set_narration_enabled` and `dyslexic_font` to `GameFonts.apply`.

## data/game_settings.gd  (`GameSettings`)

```gdscript
class_name GameSettings extends RefCounted
const TRAILS: Array[Dictionary]       # per trail_style: {"key", "core", "edge", "glow"}
const BACKGROUNDS: Array[Dictionary]  # per background_style: {"key", "texture", "tint"}
const DIFFICULTY_EASY := 0
const DIFFICULTY_NORMAL := 1
const DIFFICULTY_HARD := 2
const DIFFICULTIES: Array[Dictionary]  # per difficulty: {"key"}
const MODEL_STYLES: Array[Dictionary]  # per model_style: {"key"}; 0 Kenney (A), 1 stylized (B)
var trail_style: int = 0          # hand trail colour: 0 blue, 1 orange, 2 green, 3 purple
var background_style: int = 0     # playfield tile: 0 dark, 1 mid, 2 light green
var difficulty: int = DIFFICULTY_NORMAL
var model_style: int = 0
var extra_graphics: bool = false  # rim light, stronger outline and combo fire
var voice_instructions: bool = true
var dyslexic_font: bool = false   # every font swapped for OpenDyslexic Bold
var locale: String = ""           # "" before the player chose one
```

## ui

```gdscript
# ui/boot.gd, root of scenes/main.tscn
# Installs the debug overlay and connects its recalibrate_requested to
# SceneManager.open_calibration, applies the saved profile, then on the next
# frame opens the hub when UTFKctAccessibilityManager.has_saved_profile()
# is true, calibration otherwise.
```

```gdscript
# ui/hub.gd, root of scenes/hub.tscn. Extends Control, no class_name.
const GAME_PREFIX := "hub_game_"                 # tile target ids: GAME_PREFIX + minigame id
const TOGETHER_ID := &"hub_together"
const SETTINGS_ID := &"hub_settings"
const REFERENCE := Vector2(1920.0, 1080.0)       # layout size before scaling down
const TOP_KEEP_OUT := 0.15                       # no tile in the top 15 percent
const MAX_COLUMNS := 4                           # past this many games, two even rows
func get_tiles() -> Dictionary                   # target id -> UTFKctDwellTile, games first in hub order
# One UTFKctDwellTile per entry in Minigames.available(), showing its icon,
# title and tagline, then Play together
# and Settings. A dwell or a left click opens SceneManager.open_minigame(id),
# open_lobby() or open_settings().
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
`&"action"`), `icon`, and optional `title_key`, `title_font`,
`title_font_size`, `note_key`, `explain_key`.
A toggle takes `value` and `toggle` Callables. A setting takes `state`,
`choices` (each choice may carry a `visual` Control) and `choose`. An action
takes `activate` or `opens_page`; an `opens_page` tile is drawn as a nav tile
with a "Next page" caption. The panel saves the profile and re-renders
after every host callback. `addons/utfpr_kinect/docs/KINECT_INTEGRATION.md`
has the full table.

```gdscript
class_name SettingsHost extends Control   # root of scenes/settings.tscn
# Hosts UTFKctAccessibilityUI, calls GameSettingsPages.install(panel), connects
# calibration_requested to SceneManager.open_calibration and closed to
# SceneManager.open_return_target, so Settings returns to the hub or the
# minigame it was opened from.
```

```gdscript
class_name GameSettingsPages extends RefCounted   # ui/game_settings_pages.gd
static func install(panel: UTFKctAccessibilityUI) -> void
static func short_code(code: String) -> String     # "pt-br" -> "PT"
# Adds acc_lang, acc_difficulty, acc_sound and acc_dyslexic_font, the settings
# for the whole game, to the front of PAGE_ACTIONS. Adds an acc_look tile that
# opens the "Options by game" page with acc_trail, acc_models, acc_extra_graphics,
# acc_background, acc_sort_hard_items, acc_traffic_one_signal and acc_slice_hand.
# Resets those settings, but not the language or the font, on defaults_restored.
# The acc_models picker shows oil, wind and
# solar from each set in a SubViewport. Reads and writes GameSettings through
# SaveManager.
```

```gdscript
class_name GameFonts extends RefCounted   # ui/game_fonts.gd
const DYSLEXIC: Font                      # assets/ui/theme/fonts/OpenDyslexic-Bold.otf
const SIZE_SCALE := 0.8                   # theme font sizes while the swap is on
static func apply(enabled: bool) -> void  # no-op when already in that state
static func is_active() -> bool
static func dyslexic_font() -> Font
# Swaps every font in the project theme, the module theme and the engine
# default theme, plus ThemeDB.fallback_font, in memory only, and scales the
# theme font sizes by SIZE_SCALE. Off restores what was there. Controls on
# screen get NOTIFICATION_THEME_CHANGED.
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
the pack licences and carries a `.gdignore` so Godot
never walks it. Kenney
models in one pack share a single colormap material, so tint a duplicate or a
`material_override`, never the shared material.

Model set B lives in `assets/models/stylized/<kind>.glb` and comes from
`tools/build_models.py`. `python tools/build_models.py --check` verifies that
each model's largest side is 1.0, its bounding-box center sits at the origin,
it stays within 2,500 triangles, and the wind model's `Rotor` node has its
origin at the hub. The game still fits and centers every prop itself, so a
Kenney model with an off-center origin spins about its middle too.

The other minigames' props live in `assets/models/<id>/` and each set comes
from its own script, which imports the helpers in `tools/build_models.py`:

| Folder | Script |
| --- | --- |
| `assets/models/sort_it/` | `tools/build_sort_it_models.py` |

Each script takes `--check`, which verifies the same fit as set B with a
budget of 1,500 triangles per model. Scenes load these files through
`StageViewport.load_model`, so a missing file costs that prop and nothing
else.

## Hard rules

- Timers exist inside rounds only: Energy Slice's spawn pacing, Sort it's belt, full-belt
  countdown and Normal time limit, Plant the city's time limit on Normal and Hard, and Traffic
  conductor's jam, patience and growth clocks. No hub tile, menu, setting or calibration step
  has a deadline, and a lost track stops every round clock.
- A lost track freezes play. It never costs a life.
- Settings tiles are at least 280 px on a side, and a tile keeps focus for
  24 px past its edge so a tremor does not drop a dwell.
- Text always accompanies an icon. An icon never carries meaning alone.
  Fossil and renewable targets differ in shape as well as colour.
- Either hand works, and both work at once. Nothing requires two hands, a
  closed hand, or a raised arm. A closed hand is always a shortcut for a
  dwell. There is no hand setting. The one exception is
  taking a seat in Play together, which defaults to a raised hand;
  `stand_still` join mode offers a route without one.
- Play again is always one button away. The end panel shows the score, never
  a failure message. Energy Slice says "Run over", Sort it "Well done!" or the plain reason the round ended,
  Plant the city "The whole city is balanced!", "Some districts still need help" or "Time is up", and Traffic conductor
  "Shift over" with the plain reason the shift ended. EcoBot ends on
  "Congratulations! You beat all phases!" with Play Again, and Salvar e Descartar
  on its correct and error counts with Restart.
