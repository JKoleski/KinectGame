## Launches the Kinect bridge process, watches it, and restarts it when it dies
## or goes quiet.
##
## UTFKctInputManager creates one of these at startup. It owns at most one child
## bridge process at a time and never talks the wire protocol itself: it only
## watches the packet counter of the shared UDP receiver to decide whether the
## bridge is alive.
##
## States:
##   disabled  auto-launch is off (setting, --no-bridge, headless run, or the
##             UDP port belongs to another game instance)
##   stopped   a person pressed stop in the debug overlay
##   probing   startup window that listens for a bridge someone else started
##   starting  child launched, no packet from it yet
##   running   child alive and packets arriving
##   stopping  asked the child to exit, waiting before a hard kill
##   stalled   child was alive but silent, so it was killed
##   crashed   child exited on its own, or could not be launched
##   external  packets arrive from a bridge this game did not launch
##
## Existing-instance policy: a bridge recorded in the config as launched by a
## previous session (an orphan after a game crash) is killed at startup when
## its PID still runs and its image name still matches. Any other bridge that
## is already streaming during the probe window is adopted and left alone; if it
## goes quiet the supervisor launches its own.
extends Node

signal state_changed(state: StringName)
signal log_line(line: String)

## The config file is utfpr_kinect/storage/bridge_config_path.
const CONFIG_SECTION := "bridge"
const RUNTIME_SECTION := "runtime"

const VARIANTS: PackedStringArray = ["auto", "v2", "v1", "sim"]
## Mask sizes the adapter accepts, largest first; the first is the default.
const MASK_SIZES: PackedStringArray = UTFKctKinectBridgeAdapter.SILHOUETTE_SIZES
## Bridges that accept --mask-size and stream body-index masks.
const MASK_VARIANTS: PackedStringArray = ["v2", "v1"]
## The order "auto" tries sensor bridges in when one exits without streaming.
const AUTO_ORDER: PackedStringArray = ["v2", "v1"]
const MAX_SIM_PLAYERS := 6

const BRIDGE_NAMES := {
	"v2": "KinectV2Bridge",
	"v1": "KinectV1Bridge",
	"sim": "SimBridge",
}
const BRIDGE_FRAMEWORKS := {
	"v2": "net48",
	"v1": "net48",
	"sim": "net7.0",
}

const BACKOFF_BASE_S := 1.0
const BACKOFF_CAP_S := 15.0
## Time to listen for someone else's bridge before launching our own.
const PROBE_MS := 1200
## A fresh child may take this long to send its first packet. The v2 bridge
## waits up to 5 s for the sensor before giving up.
const STARTUP_TIMEOUT_MS := 8000
## A running child silent this long is hung and gets killed.
const STALL_TIMEOUT_MS := 3000
## Running this long without trouble clears the backoff.
const STABLE_RESET_MS := 20000
## Graceful stop budget before OS.kill.
const STOP_GRACE_MS := 1500
const QUIT_GRACE_MS := 600
const LOG_LINES := 40

enum State { DISABLED, STOPPED, PROBING, STARTING, RUNNING, STOPPING, STALLED, CRASHED, EXTERNAL }
const STATE_NAMES: Array[StringName] = [
	&"disabled", &"stopped", &"probing", &"starting", &"running",
	&"stopping", &"stalled", &"crashed", &"external",
]


## Everything that touches the operating system, so tests can swap in a fake.
class ProcessBackend extends RefCounted:
	## Starts [param path] with its output piped back, using [param piped_args].
	## When pipes are unavailable it falls back to a plain child process with
	## [param plain_args]. Returns {pid, stdio, stderr}; the pipes are null in
	## the fallback. Empty dictionary when the process could not start.
	func launch(path: String, piped_args: PackedStringArray, plain_args: PackedStringArray) -> Dictionary:
		var piped := OS.execute_with_pipe(path, piped_args, false)
		if not piped.is_empty() and int(piped.get("pid", -1)) > 0:
			return piped
		var pid := OS.create_process(path, plain_args, false)
		if pid <= 0:
			return {}
		return {"pid": pid, "stdio": null, "stderr": null}

	func is_running(pid: int) -> bool:
		return pid > 0 and OS.is_process_running(pid)

	func exit_code(pid: int) -> int:
		return OS.get_process_exit_code(pid)

	func kill(pid: int) -> void:
		if pid > 0:
			OS.kill(pid)

	func file_exists(path: String) -> bool:
		return FileAccess.file_exists(path)

	## Image name of a live process, empty when unknown. Windows only.
	func image_name(pid: int) -> String:
		if OS.get_name() != "Windows" or pid <= 0:
			return ""
		var out: Array = []
		OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], out)
		if out.is_empty():
			return ""
		var line := String(out[0]).strip_edges()
		if not line.begins_with("\""):
			return ""
		return line.get_slice("\"", 1)

	func own_pid() -> int:
		return OS.get_process_id()

	func delay_ms(ms: int) -> void:
		OS.delay_msec(ms)


## Reports the shared UDP receiver's packet counter. Tests fake this too.
class PacketProbe extends RefCounted:
	func get_stats() -> Dictionary:
		return UTFKctKinectBridgeAdapter.get_receiver_stats()


var backend: ProcessBackend = ProcessBackend.new()
var probe: PacketProbe = PacketProbe.new()
var config_path: String = UTFKctSettings.bridge_config_path()
## When false, _process does nothing. Tests drive step() by hand.
var auto_tick: bool = true
## Echo state changes and supervisor log lines to stdout.
var echo_to_stdout: bool = true

# Persisted settings. autostart and variant start from the
# utfpr_kinect/bridge/* project settings until the config file says otherwise.
var autostart: bool = UTFKctSettings.get_bool(UTFKctSettings.BRIDGE_AUTOSTART)
var auto_restart: bool = true
var variant: String = _default_variant()
var mask_size: String = MASK_SIZES[0]
var verbose: bool = false
var exe_override: String = ""
var extra_args: String = ""
## How many simulated players SimBridge runs in multiplayer (--players N).
## Saved, and settable with --bridge-players=N.
var sim_players: int = 2

## Launch bridges with --multi so they stream every tracked body. Not saved
## here: UTFKctInputManager owns the multiplayer switch and sets this.
var multi: bool = false
## Variants whose bridge died before streaming when launched with --multi.
## They relaunch without it, because a bridge built before multiplayer exits
## with code 2 on the unknown flag. Cleared when multiplayer is toggled.
var _multi_refused: Dictionary = {}
## Whether the current or last child got --multi.
var _launched_multi: bool = false

var _state: State = State.DISABLED
var _disabled_reason: String = ""
var _forced_by_cmdline: bool = false
var _cmdline_disabled: bool = false

var _pid: int = -1
var _stdio: FileAccess = null
var _stderr: FileAccess = null
var _pipe_partial: Dictionary = {}
var _exe_path: String = ""
var _launched_variant: String = ""
var _launched_at_ms: int = -1
var _running_since_ms: int = -1
var _reached_running: bool = false
var _stop_deadline_ms: int = -1
var _stop_then_start: bool = false

var _failures: int = 0
var _restart_count: int = 0
var _restart_at_ms: int = -1
var _last_error: String = ""
var _auto_index: int = 0
var _probe_until_ms: int = -1

var _packets_seen: int = -1
var _last_packet_ms: int = -1
var _rate_window_start_ms: int = -1
var _rate_window_packets: int = 0
var _packet_rate: float = 0.0

var _log: PackedStringArray = []
var _now_ms: int = 0


# --- Pure helpers (unit tested) ------------------------------------------------


## Seconds to wait before restart attempt number [param failures] (1-based):
## 1, 2, 4, 8, then the cap.
static func backoff_seconds(failures: int, base: float = BACKOFF_BASE_S, cap: float = BACKOFF_CAP_S) -> float:
	if failures <= 0:
		return 0.0
	return minf(cap, base * pow(2.0, float(failures - 1)))


## True when a child that has been up for [param alive_ms] and last produced a
## packet [param silent_ms] ago (-1 for never) should be treated as hung.
static func is_stalled(alive_ms: int, silent_ms: int, startup_timeout_ms: int = STARTUP_TIMEOUT_MS,
		stall_timeout_ms: int = STALL_TIMEOUT_MS) -> bool:
	if silent_ms < 0:
		return alive_ms > startup_timeout_ms
	return silent_ms > stall_timeout_ms


## The variant utfpr_kinect/bridge/default_variant names, or "auto".
static func _default_variant() -> String:
	var value := UTFKctSettings.get_string(UTFKctSettings.BRIDGE_DEFAULT_VARIANT)
	return value if VARIANTS.has(value) else "auto"


## Paths to try for a bridge, most likely first. Editor runs look under
## utfpr_kinect/bridge/editor_root (relative to the project folder): a local
## dotnet build (Release, then Debug) wins, then the committed build in
## prebuilt/<Name>/. Exported builds look in utfpr_kinect/bridge/export_subfolder
## beside the game exe, then beside the exe itself.
static func candidate_paths(bridge_variant: String, is_editor: bool, project_dir: String, exe_dir: String) -> PackedStringArray:
	var paths: PackedStringArray = []
	if not BRIDGE_NAMES.has(bridge_variant):
		return paths
	var bridge_name: String = BRIDGE_NAMES[bridge_variant]
	var tfm: String = BRIDGE_FRAMEWORKS[bridge_variant]
	var file := bridge_name + ".exe"
	if is_editor:
		var project := project_dir.trim_suffix("/")
		var root := UTFKctSettings.get_string(UTFKctSettings.BRIDGE_EDITOR_ROOT).trim_prefix("res://").trim_suffix("/")
		for config in ["Release", "Debug"]:
			paths.append("%s/%s/%s/bin/%s/%s/%s" % [project, root, bridge_name, config, tfm, file])
		paths.append("%s/%s/prebuilt/%s/%s" % [project, root, bridge_name, file])
		paths.append("%s/%s/%s/%s" % [project, root, bridge_name, file])
	var base := exe_dir.trim_suffix("/")
	var folder := UTFKctSettings.get_string(UTFKctSettings.BRIDGE_EXPORT_SUBFOLDER).trim_suffix("/")
	paths.append("%s/%s/%s/%s" % [base, folder, bridge_name, file])
	paths.append("%s/%s/%s" % [base, folder, file])
	paths.append("%s/%s" % [base, file])
	return paths


## The executable for [param bridge_variant], or "" when none exists. An
## override wins outright; relative overrides resolve against the game folder
## (exported) or the project folder (editor). A missing override is an error,
## not a reason to quietly run something else.
static func resolve_exe(bridge_variant: String, override: String, is_editor: bool, project_dir: String,
		exe_dir: String, exists: Callable) -> String:
	if not override.strip_edges().is_empty():
		var path := override.strip_edges().replace("\\", "/")
		if path.is_relative_path():
			path = (project_dir if is_editor else exe_dir).trim_suffix("/") + "/" + path
		return path if bool(exists.call(path)) else ""
	for path in candidate_paths(bridge_variant, is_editor, project_dir, exe_dir):
		if bool(exists.call(path)):
			return path
	return ""


## Command line for one launch. Both Kinect bridges understand --mask-size;
## SimBridge rejects it. With [param want_multi] every bridge gets --multi and
## SimBridge also gets --players [param players] (1..6).
static func build_args(bridge_variant: String, mask: String, want_verbose: bool, parent_pid: int,
		stdin_control: bool, extra: String, want_multi: bool = false, players: int = 0) -> PackedStringArray:
	var args: PackedStringArray = ["--port", str(UTFKctSettings.udp_port())]
	if MASK_VARIANTS.has(bridge_variant) and MASK_SIZES.has(mask):
		args.append_array(["--mask-size", mask])
	if want_multi:
		args.append("--multi")
		if bridge_variant == "sim" and players > 0 and not _sim_scenario_fixed(extra):
			args.append_array(["--players", str(clampi(players, 1, MAX_SIM_PLAYERS))])
	if want_verbose:
		args.append("--verbose")
	if parent_pid > 0:
		args.append_array(["--parent-pid", str(parent_pid)])
	if stdin_control:
		args.append("--stdin-control")
	for token in extra.split(" ", false):
		args.append(token)
	return args


## SimBridge refuses --players next to --intruder or --motion lost, which set
## their own body count, so extra args naming either win over sim_players.
static func _sim_scenario_fixed(extra: String) -> bool:
	var tokens := extra.split(" ", false)
	for i in tokens.size():
		if tokens[i] == "--intruder":
			return true
		if tokens[i] == "--motion" and i + 1 < tokens.size() and tokens[i + 1] == "lost":
			return true
		if tokens[i] == "--motion=lost":
			return true
	return false


static func next_in(list: PackedStringArray, current: String) -> String:
	var index := list.find(current)
	return list[(index + 1) % list.size()] if index >= 0 else list[0]


# --- Lifecycle -----------------------------------------------------------------


func _ready() -> void:
	name = "BridgeSupervisor"
	process_priority = -90
	load_settings()
	_apply_cmdline(OS.get_cmdline_args() + OS.get_cmdline_user_args())
	if DisplayServer.get_name() == "headless" and not _forced_by_cmdline:
		_disable("headless run; pass --bridge to launch")
		return
	begin(Time.get_ticks_msec())


func _process(_delta: float) -> void:
	if auto_tick:
		step(Time.get_ticks_msec())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		shutdown_now()


func _exit_tree() -> void:
	shutdown_now()


## First decision after startup: clean up an orphan, then listen for a bridge
## that is already streaming before launching one.
func begin(now_ms: int) -> void:
	_now_ms = now_ms
	_sample_packets(now_ms)
	_kill_recorded_orphan()
	if _cmdline_disabled:
		_disable("--no-bridge on the command line")
		return
	if not autostart:
		_disable("auto-launch is off (mouse and keyboard only)")
		return
	if not bool(probe.get_stats().get("bound", false)):
		_disable("UDP port %d is held by another program" % UTFKctSettings.udp_port())
		return
	_probe_until_ms = now_ms + PROBE_MS
	_set_state(State.PROBING)


## Advances the state machine. Called every frame with the tick clock.
func step(now_ms: int) -> void:
	_now_ms = now_ms
	var fresh := _sample_packets(now_ms)
	var alive := _pid > 0 and backend.is_running(_pid)
	# A dead child's pipe errors on every peek, so only read a live one.
	if alive:
		_drain_pipes()
	match _state:
		State.PROBING:
			if fresh:
				_add_log("supervisor: a bridge is already streaming; adopting it")
				_set_state(State.EXTERNAL)
			elif now_ms >= _probe_until_ms:
				_launch(now_ms)
		State.STARTING:
			if not alive:
				_on_child_exit(now_ms)
			elif fresh:
				_running_since_ms = now_ms
				_reached_running = true
				if multi and not _launched_multi:
					_add_log("supervisor: %s bridge streams without --multi; only one body arrives. Rebuild the bridge for multiplayer" % _launched_variant)
				_set_state(State.RUNNING)
			elif is_stalled(now_ms - _launched_at_ms, -1):
				_on_stall(now_ms, "no packets within %.0f s of launch" % (STARTUP_TIMEOUT_MS / 1000.0))
		State.RUNNING:
			if not alive:
				_on_child_exit(now_ms)
			elif is_stalled(now_ms - _launched_at_ms, now_ms - _last_packet_ms):
				_on_stall(now_ms, "no packets for %.0f s" % (STALL_TIMEOUT_MS / 1000.0))
			elif _failures > 0 and now_ms - _running_since_ms >= STABLE_RESET_MS:
				_failures = 0
		State.STOPPING:
			if not alive or now_ms >= _stop_deadline_ms:
				if alive:
					_add_log("supervisor: bridge ignored stop, killing pid %d" % _pid)
					backend.kill(_pid)
				_release_child()
				UTFKctKinectBridgeAdapter.notify_bridge_stopped()
				if _stop_then_start:
					_stop_then_start = false
					_launch(now_ms)
				else:
					_set_state(State.STOPPED)
		State.STALLED, State.CRASHED:
			if _restart_at_ms >= 0 and now_ms >= _restart_at_ms:
				_restart_at_ms = -1
				_restart_count += 1
				_launch(now_ms)
		State.EXTERNAL:
			if _last_packet_ms >= 0 and now_ms - _last_packet_ms > STALL_TIMEOUT_MS:
				_add_log("supervisor: the adopted bridge went quiet; launching our own")
				_launch(now_ms)
		_:
			pass


# --- Commands (debug overlay) --------------------------------------------------


func start() -> void:
	_failures = 0
	_restart_at_ms = -1
	_disabled_reason = ""
	if _pid > 0 and backend.is_running(_pid):
		return
	_launch(_now_ms if _now_ms > 0 else Time.get_ticks_msec())


func stop() -> void:
	_restart_at_ms = -1
	if _pid > 0 and backend.is_running(_pid):
		_request_stop(false)
	else:
		_release_child()
		_set_state(State.STOPPED)


func restart() -> void:
	_failures = 0
	_restart_at_ms = -1
	if _pid > 0 and backend.is_running(_pid):
		_request_stop(true)
	else:
		_launch(_now_ms if _now_ms > 0 else Time.get_ticks_msec())


func set_auto_restart(enabled: bool) -> void:
	auto_restart = enabled
	if not enabled:
		_restart_at_ms = -1
	elif _state == State.CRASHED or _state == State.STALLED:
		_schedule_restart(_now_ms)
	save_settings()


func set_autostart(enabled: bool) -> void:
	autostart = enabled
	save_settings()


func set_variant(value: String) -> void:
	if not VARIANTS.has(value):
		return
	variant = value
	_auto_index = 0
	save_settings()
	_restart_if_owned()


func set_mask_size(value: String) -> void:
	if not MASK_SIZES.has(value):
		return
	mask_size = value
	save_settings()
	if MASK_VARIANTS.has(_launched_variant):
		_restart_if_owned()


func set_verbose(enabled: bool) -> void:
	verbose = enabled
	save_settings()
	_restart_if_owned()


## Multi-body streaming on or off. A bridge this supervisor launched restarts
## so its command line matches; an adopted external bridge cannot be changed.
func set_multi(enabled: bool) -> void:
	if enabled == multi:
		return
	multi = enabled
	# A new choice gets a fresh try, in case the bridge was updated meanwhile.
	_multi_refused.clear()
	_add_log("supervisor: multiplayer %s" % ("on, bridges get --multi" if enabled else "off"))
	if _state == State.EXTERNAL:
		_add_log("supervisor: the adopted bridge keeps its own flags; restart it by hand")
	_restart_if_owned()


func set_sim_players(count: int) -> void:
	count = clampi(count, 1, MAX_SIM_PLAYERS)
	if count == sim_players:
		return
	sim_players = count
	save_settings()
	if multi and _launched_variant == "sim":
		_restart_if_owned()


func cycle_variant() -> void:
	set_variant(next_in(VARIANTS, variant))


func cycle_mask_size() -> void:
	set_mask_size(next_in(MASK_SIZES, mask_size))


# --- Status --------------------------------------------------------------------


func get_state() -> StringName:
	return STATE_NAMES[_state]


func get_status() -> Dictionary:
	var uptime := -1.0
	if _pid > 0 and _launched_at_ms >= 0 and (_state == State.RUNNING or _state == State.STARTING):
		uptime = (_now_ms - _launched_at_ms) / 1000.0
	return {
		"state": get_state(),
		"pid": _pid,
		"exe": _exe_path,
		"variant": variant,
		"launched_variant": _launched_variant,
		"uptime_s": uptime,
		"restart_count": _restart_count,
		"failures": _failures,
		"restart_in_s": maxf(0.0, (_restart_at_ms - _now_ms) / 1000.0) if _restart_at_ms >= 0 else -1.0,
		"last_error": _last_error,
		"disabled_reason": _disabled_reason,
		"packets_per_s": _packet_rate,
		"ms_since_packet": (_now_ms - _last_packet_ms) if _last_packet_ms >= 0 else -1,
		"autostart": autostart,
		"auto_restart": auto_restart,
		"mask_size": mask_size,
		"verbose": verbose,
		"multi": multi,
		"multi_refused": multi and _multi_refused.has(_launched_variant),
		"sim_players": sim_players,
		"exe_override": exe_override,
		"log_captured": _stderr != null or _stdio != null,
	}


func get_log_lines(count: int = 8) -> PackedStringArray:
	var start_index := maxi(0, _log.size() - count)
	return _log.slice(start_index)


# --- Settings ------------------------------------------------------------------


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(config_path) != OK:
		return
	autostart = bool(config.get_value(CONFIG_SECTION, "autostart", autostart))
	auto_restart = bool(config.get_value(CONFIG_SECTION, "auto_restart", auto_restart))
	var saved_variant := str(config.get_value(CONFIG_SECTION, "variant", variant))
	variant = saved_variant if VARIANTS.has(saved_variant) else "auto"
	var saved_mask := str(config.get_value(CONFIG_SECTION, "mask_size", mask_size))
	mask_size = saved_mask if MASK_SIZES.has(saved_mask) else MASK_SIZES[0]
	verbose = bool(config.get_value(CONFIG_SECTION, "verbose", verbose))
	exe_override = str(config.get_value(CONFIG_SECTION, "exe_path", exe_override))
	extra_args = str(config.get_value(CONFIG_SECTION, "extra_args", extra_args))
	sim_players = clampi(int(config.get_value(CONFIG_SECTION, "sim_players", sim_players)), 1, MAX_SIM_PLAYERS)


func save_settings() -> void:
	var config := ConfigFile.new()
	config.load(config_path)
	config.set_value(CONFIG_SECTION, "autostart", autostart)
	config.set_value(CONFIG_SECTION, "auto_restart", auto_restart)
	config.set_value(CONFIG_SECTION, "variant", variant)
	config.set_value(CONFIG_SECTION, "mask_size", mask_size)
	config.set_value(CONFIG_SECTION, "verbose", verbose)
	config.set_value(CONFIG_SECTION, "exe_path", exe_override)
	config.set_value(CONFIG_SECTION, "extra_args", extra_args)
	config.set_value(CONFIG_SECTION, "sim_players", sim_players)
	UTFKctSettings.save_config(config, config_path)


func _record_child(pid: int, path: String) -> void:
	var config := ConfigFile.new()
	config.load(config_path)
	if pid > 0:
		config.set_value(RUNTIME_SECTION, "pid", pid)
		config.set_value(RUNTIME_SECTION, "image", path.get_file())
	elif config.has_section(RUNTIME_SECTION):
		config.erase_section(RUNTIME_SECTION)
	UTFKctSettings.save_config(config, config_path)


func _apply_cmdline(args: PackedStringArray) -> void:
	for arg in args:
		if arg == "--no-bridge":
			_cmdline_disabled = true
		elif arg == "--bridge":
			_forced_by_cmdline = true
		elif arg == "--bridge-verbose":
			verbose = true
		elif arg.begins_with("--bridge-variant="):
			var value := arg.get_slice("=", 1)
			if VARIANTS.has(value):
				variant = value
		elif arg.begins_with("--bridge-path="):
			exe_override = arg.substr(arg.find("=") + 1)
		elif arg.begins_with("--bridge-players="):
			var count := arg.get_slice("=", 1)
			if count.is_valid_int():
				sim_players = clampi(int(count), 1, MAX_SIM_PLAYERS)
	if _forced_by_cmdline:
		autostart = true


# --- Internals -----------------------------------------------------------------


func _launch(now_ms: int) -> void:
	_release_child()
	var chosen := _effective_variant()
	var is_editor := OS.has_feature("editor")
	var project_dir := ProjectSettings.globalize_path("res://")
	var exe_dir := OS.get_executable_path().get_base_dir()
	var path := resolve_exe(chosen, exe_override, is_editor, project_dir, exe_dir,
		func(p: String) -> bool: return backend.file_exists(p))
	_launched_variant = chosen
	_reached_running = false
	if path.is_empty():
		var tried := exe_override if not exe_override.is_empty() else ", ".join(candidate_paths(chosen, is_editor, project_dir, exe_dir))
		_fail(now_ms, "no %s bridge executable (looked at %s)" % [chosen, tried])
		return
	_exe_path = path
	# Without a pipe there is no stdin to watch, so the plain fallback relies on
	# --parent-pid alone to avoid outliving the game.
	_launched_multi = multi and not _multi_refused.has(chosen)
	var piped_args := build_args(chosen, mask_size, verbose, backend.own_pid(), true, extra_args, _launched_multi, sim_players)
	var plain_args := build_args(chosen, mask_size, verbose, backend.own_pid(), false, extra_args, _launched_multi, sim_players)
	var launched := backend.launch(path, piped_args, plain_args)
	if launched.is_empty() or int(launched.get("pid", -1)) <= 0:
		_fail(now_ms, "could not start %s" % path)
		return
	_pid = int(launched.get("pid", -1))
	_stdio = launched.get("stdio", null) as FileAccess
	_stderr = launched.get("stderr", null) as FileAccess
	var args := piped_args if _stdio != null else plain_args
	_pipe_partial.clear()
	_launched_at_ms = now_ms
	_running_since_ms = -1
	_record_child(_pid, path)
	_add_log("supervisor: launched %s pid %d  %s" % [path.get_file(), _pid, " ".join(args)])
	_set_state(State.STARTING)


func _effective_variant() -> String:
	if variant != "auto":
		return variant
	return AUTO_ORDER[_auto_index % AUTO_ORDER.size()]


func _on_child_exit(now_ms: int) -> void:
	var code := backend.exit_code(_pid)
	var never_streamed := not _reached_running
	_release_child()
	UTFKctKinectBridgeAdapter.notify_bridge_stopped()
	if never_streamed and _launched_multi:
		# Maybe an old bridge that rejects --multi. Try the same variant once
		# without it, straight away and whatever auto_restart says.
		_multi_refused[_launched_variant] = true
		_failures += 1
		_last_error = "bridge exited with code %d before sending packets with --multi" % code
		_add_log("supervisor: %s bridge exited with code %d before streaming with --multi; it may predate multiplayer, retrying once without --multi" % [_launched_variant, code])
		_set_state(State.CRASHED)
		_restart_at_ms = now_ms
		return
	if never_streamed and multi and _multi_refused.has(_launched_variant):
		# Failed without --multi too, so the flag was not the cause.
		_multi_refused.erase(_launched_variant)
	if variant == "auto" and never_streamed:
		_auto_index += 1
	_fail(now_ms, "bridge exited with code %d%s" % [code, " before sending packets" if never_streamed else ""])


func _on_stall(now_ms: int, why: String) -> void:
	_add_log("supervisor: bridge pid %d stalled (%s), killing it" % [_pid, why])
	backend.kill(_pid)
	_release_child()
	UTFKctKinectBridgeAdapter.notify_bridge_stopped()
	_failures += 1
	_last_error = "stalled: " + why
	_set_state(State.STALLED)
	_schedule_restart(now_ms)


func _fail(now_ms: int, why: String) -> void:
	_failures += 1
	_last_error = why
	_add_log("supervisor: " + why)
	_set_state(State.CRASHED)
	_schedule_restart(now_ms)


func _schedule_restart(now_ms: int) -> void:
	if not auto_restart:
		_restart_at_ms = -1
		return
	_restart_at_ms = now_ms + int(backoff_seconds(maxi(1, _failures)) * 1000.0)


func _request_stop(then_start: bool) -> void:
	_stop_then_start = then_start
	_send_stop()
	_stop_deadline_ms = _now_ms + STOP_GRACE_MS
	_set_state(State.STOPPING)


func _send_stop() -> void:
	if _stdio != null:
		_stdio.store_string("stop\n")
		_stdio.flush()


func _restart_if_owned() -> void:
	if _pid > 0 and backend.is_running(_pid):
		restart()


func _disable(reason: String) -> void:
	_disabled_reason = reason
	_add_log("supervisor: disabled, " + reason)
	_set_state(State.DISABLED)


## Kills the child synchronously. Used on quit, where no later frame exists.
func shutdown_now() -> void:
	_restart_at_ms = -1
	if _pid <= 0:
		return
	var pid := _pid
	if backend.is_running(pid):
		_send_stop()
		var waited := 0
		while waited < QUIT_GRACE_MS and backend.is_running(pid):
			backend.delay_ms(20)
			waited += 20
		if backend.is_running(pid):
			backend.kill(pid)
			_add_log("supervisor: quit, killed bridge pid %d after %d ms" % [pid, waited])
		else:
			_add_log("supervisor: quit, bridge pid %d stopped cleanly in %d ms" % [pid, waited])
	_release_child()
	_set_state(State.STOPPED)


func _release_child() -> void:
	if _stdio != null:
		_stdio.close()
	if _stderr != null:
		_stderr.close()
	_stdio = null
	_stderr = null
	if _pid > 0:
		_record_child(-1, "")
	_pid = -1


func _kill_recorded_orphan() -> void:
	var config := ConfigFile.new()
	if config.load(config_path) != OK or not config.has_section(RUNTIME_SECTION):
		return
	var pid := int(config.get_value(RUNTIME_SECTION, "pid", -1))
	var image := str(config.get_value(RUNTIME_SECTION, "image", ""))
	config.erase_section(RUNTIME_SECTION)
	UTFKctSettings.save_config(config, config_path)
	if pid <= 0 or image.is_empty() or not backend.is_running(pid):
		return
	if backend.image_name(pid).to_lower() != image.to_lower():
		return
	backend.kill(pid)
	_add_log("supervisor: killed orphan %s pid %d left by an earlier session" % [image, pid])


## Returns true when new packets arrived since the last sample.
func _sample_packets(now_ms: int) -> bool:
	var count := int(probe.get_stats().get("packets", 0))
	var fresh := _packets_seen >= 0 and count > _packets_seen
	if fresh:
		_last_packet_ms = now_ms
		_rate_window_packets += count - _packets_seen
	_packets_seen = count
	if _rate_window_start_ms < 0:
		_rate_window_start_ms = now_ms
	elif now_ms - _rate_window_start_ms >= 1000:
		_packet_rate = _rate_window_packets * 1000.0 / float(now_ms - _rate_window_start_ms)
		_rate_window_start_ms = now_ms
		_rate_window_packets = 0
	return fresh


func _drain_pipes() -> void:
	for pipe: FileAccess in [_stderr, _stdio]:
		if pipe == null:
			continue
		var available := pipe.get_length()
		if available <= 0:
			continue
		var text := pipe.get_buffer(mini(available, 65536)).get_string_from_utf8()
		var key := pipe.get_instance_id()
		text = str(_pipe_partial.get(key, "")) + text.replace("\r", "")
		var lines := text.split("\n")
		_pipe_partial[key] = lines[lines.size() - 1]
		for i in lines.size() - 1:
			if not lines[i].strip_edges().is_empty():
				_add_log(lines[i])


func _add_log(line: String) -> void:
	_log.append(line)
	if _log.size() > LOG_LINES:
		_log = _log.slice(_log.size() - LOG_LINES)
	if echo_to_stdout and line.begins_with("supervisor:"):
		print("Bridge " + line)
	log_line.emit(line)


func _set_state(next: State) -> void:
	if next == _state:
		return
	_state = next
	if next != State.DISABLED:
		_disabled_reason = ""
	if echo_to_stdout:
		print("Bridge supervisor: %s" % STATE_NAMES[next])
	state_changed.emit(STATE_NAMES[next])
