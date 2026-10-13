## Headless checks for the bridge supervisor's decisions. No process is ever
## started: a fake backend stands in for the operating system and a fake probe
## stands in for the UDP receiver, and the test drives the clock by hand.
##
##     godot --headless --path . --script res://addons/utfpr_kinect/tests/test_bridge_supervisor.gd
##
## Exits 0 when everything passes, 1 otherwise.
extends SceneTree

const Supervisor = preload("res://addons/utfpr_kinect/core/bridge_supervisor.gd")
const CONFIG_PATH := "user://bridge_supervisor_test.cfg"


class FakeBackend extends Supervisor.ProcessBackend:
	var existing: Dictionary = {}
	var running: Dictionary = {}
	var exit_codes: Dictionary = {}
	var launches: Array = []
	var kills: Array = []
	var next_pid: int = 1000
	var images: Dictionary = {}
	var fail_launch: bool = false

	func launch(path: String, piped_args: PackedStringArray, plain_args: PackedStringArray) -> Dictionary:
		if fail_launch:
			return {}
		next_pid += 1
		launches.append({"path": path, "args": piped_args, "plain": plain_args, "pid": next_pid})
		running[next_pid] = true
		return {"pid": next_pid, "stdio": null, "stderr": null}

	func is_running(pid: int) -> bool:
		return bool(running.get(pid, false))

	func exit_code(pid: int) -> int:
		return int(exit_codes.get(pid, 1))

	func kill(pid: int) -> void:
		kills.append(pid)
		running[pid] = false

	func file_exists(path: String) -> bool:
		return existing.has(path)

	func image_name(pid: int) -> String:
		return str(images.get(pid, ""))

	func own_pid() -> int:
		return 42

	func delay_ms(_ms: int) -> void:
		pass

	func last_pid() -> int:
		return int(launches[-1]["pid"]) if not launches.is_empty() else -1


class FakeProbe extends Supervisor.PacketProbe:
	var bound: bool = true
	var packets: int = 0

	func get_stats() -> Dictionary:
		return {"bound": bound, "packets": packets, "last_packet_ms": -1}


var _passed: int = 0
var _failed: int = 0
var _current: String = ""
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("")
	print("=== Bridge supervisor tests ===")
	print("")
	var script: GDScript = load("res://addons/utfpr_kinect/core/bridge_supervisor.gd")
	if not script.can_instantiate():
		print("FAIL bridge_supervisor.gd did not compile")
		quit(1)
		return true
	_test_backoff_schedule()
	_test_stall_rule()
	_test_candidate_paths()
	_test_resolve_exe()
	_test_build_args()
	_test_launch_after_probe_and_running()
	_test_crash_restarts_with_backoff()
	_test_stall_kills_and_restarts()
	_test_stable_run_resets_backoff()
	_test_auto_restart_off_stays_crashed()
	_test_adopts_external_bridge()
	_test_disabled_paths()
	_test_auto_variant_falls_back_to_v1()
	_test_missing_exe_is_a_failure()
	_test_stop_restart_and_quit()
	_test_multi_flag_restarts_owned_bridge()
	_test_old_bridge_rejecting_multi_retries_once()
	_test_orphan_from_previous_session_is_killed()
	_test_settings_persist()
	_test_debug_overlay_controls()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG_PATH))
	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


# --- helpers ---------------------------------------------------------------------


func _make(existing: Array = []) -> Array:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG_PATH))
	var sup = Supervisor.new()
	sup.auto_tick = false
	sup.echo_to_stdout = false
	sup.config_path = CONFIG_PATH
	var backend := FakeBackend.new()
	for path in existing:
		backend.existing[path] = true
	var probe := FakeProbe.new()
	sup.backend = backend
	sup.probe = probe
	return [sup, backend, probe]


func _sim_paths() -> Array:
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	return [
		"%s/addons/utfpr_kinect/bridge/SimBridge/bin/Release/net7.0/SimBridge.exe" % project,
		"%s/addons/utfpr_kinect/bridge/KinectV2Bridge/bin/Release/net48/KinectV2Bridge.exe" % project,
		"%s/addons/utfpr_kinect/bridge/KinectV1Bridge/bin/Release/net48/KinectV1Bridge.exe" % project,
	]


## Runs a supervisor from begin() to RUNNING on the sim variant.
func _running(parts: Array) -> void:
	var sup = parts[0]
	var probe: FakeProbe = parts[2]
	sup.variant = "sim"
	sup.begin(1000)
	sup.step(1000 + Supervisor.PROBE_MS)
	probe.packets += 5
	sup.step(1500 + Supervisor.PROBE_MS)


func _section(title: String) -> void:
	_current = title
	print("- " + title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("    FAIL [%s] %s" % [_current, description])


# --- pure logic --------------------------------------------------------------------


func _test_backoff_schedule() -> void:
	_section("backoff schedule")
	_expect(Supervisor.backoff_seconds(0) == 0.0, "no failure, no wait")
	_expect(Supervisor.backoff_seconds(1) == 1.0, "first retry after 1 s")
	_expect(Supervisor.backoff_seconds(2) == 2.0, "second after 2 s")
	_expect(Supervisor.backoff_seconds(3) == 4.0, "third after 4 s")
	_expect(Supervisor.backoff_seconds(4) == 8.0, "fourth after 8 s")
	_expect(Supervisor.backoff_seconds(5) == 15.0, "fifth capped at 15 s")
	_expect(Supervisor.backoff_seconds(40) == 15.0, "never beyond the cap")


func _test_stall_rule() -> void:
	_section("stall rule")
	_expect(not Supervisor.is_stalled(7000, -1), "a new child gets its startup window")
	_expect(Supervisor.is_stalled(8001, -1), "silent past the startup window is a stall")
	_expect(not Supervisor.is_stalled(60000, 2900), "recent packet means alive")
	_expect(Supervisor.is_stalled(60000, 3100), "3 s of silence is a stall")


func _test_candidate_paths() -> void:
	_section("candidate paths")
	var editor := Supervisor.candidate_paths("v2", true, "C:/game/", "C:/godot")
	_expect(editor[0] == "C:/game/addons/utfpr_kinect/bridge/KinectV2Bridge/bin/Release/net48/KinectV2Bridge.exe", "editor tries the Release build first")
	_expect(editor.has("C:/game/addons/utfpr_kinect/bridge/KinectV2Bridge/bin/Debug/net48/KinectV2Bridge.exe"), "editor also tries Debug")
	var prebuilt := editor.find("C:/game/addons/utfpr_kinect/bridge/prebuilt/KinectV2Bridge/KinectV2Bridge.exe")
	_expect(prebuilt > editor.find("C:/game/addons/utfpr_kinect/bridge/KinectV2Bridge/bin/Debug/net48/KinectV2Bridge.exe"), "editor falls back to the committed prebuilt bridge after a local build")
	var sim := Supervisor.candidate_paths("sim", true, "C:/game", "C:/godot")
	_expect(sim[0].ends_with("addons/utfpr_kinect/bridge/SimBridge/bin/Release/net7.0/SimBridge.exe"), "sim uses the net7.0 output")
	var exported := Supervisor.candidate_paths("v1", false, "res://", "D:/City Power")
	_expect(exported[0] == "D:/City Power/bridge/KinectV1Bridge/KinectV1Bridge.exe", "export looks in bridge/<Name>/ beside the game")
	_expect(exported.has("D:/City Power/bridge/KinectV1Bridge.exe"), "export also accepts bridge/<Name>.exe")
	_expect(exported.has("D:/City Power/KinectV1Bridge.exe"), "export also accepts the game folder")
	_expect(not String(exported[0]).contains("bin/Release"), "export never points at build output")
	_expect(Supervisor.candidate_paths("nope", true, "C:/g", "C:/e").is_empty(), "unknown variant has no paths")


func _test_resolve_exe() -> void:
	_section("exe resolution")
	var have := {"C:/game/addons/utfpr_kinect/bridge/SimBridge/bin/Debug/net7.0/SimBridge.exe": true, "D:/tools/Sim.exe": true, "E:/g/custom/Sim.exe": true}
	var exists := func(p: String) -> bool: return have.has(p)
	_expect(Supervisor.resolve_exe("sim", "", true, "C:/game", "C:/godot", exists) == "C:/game/addons/utfpr_kinect/bridge/SimBridge/bin/Debug/net7.0/SimBridge.exe", "falls through to the first existing candidate")
	_expect(Supervisor.resolve_exe("v2", "", true, "C:/game", "C:/godot", exists) == "", "no build means no exe")
	var prebuilt := func(p: String) -> bool: return p == "C:/game/addons/utfpr_kinect/bridge/prebuilt/KinectV2Bridge/KinectV2Bridge.exe"
	_expect(Supervisor.resolve_exe("v2", "", true, "C:/game", "C:/godot", prebuilt) == "C:/game/addons/utfpr_kinect/bridge/prebuilt/KinectV2Bridge/KinectV2Bridge.exe", "a checkout with no local build runs the prebuilt bridge")
	_expect(Supervisor.resolve_exe("v2", "D:\\tools\\Sim.exe", true, "C:/game", "C:/godot", exists) == "D:/tools/Sim.exe", "absolute override wins, backslashes accepted")
	_expect(Supervisor.resolve_exe("v2", "custom/Sim.exe", false, "res://", "E:/g", exists) == "E:/g/custom/Sim.exe", "relative override resolves beside the exported game")
	_expect(Supervisor.resolve_exe("sim", "D:/missing.exe", true, "C:/game", "C:/godot", exists) == "", "missing override does not fall back")


func _test_build_args() -> void:
	_section("launch arguments")
	var v2 := Supervisor.build_args("v2", "48x40", true, 42, true, "--standing")
	_expect(v2 == PackedStringArray(["--port", "27015", "--mask-size", "48x40", "--verbose", "--parent-pid", "42", "--stdin-control", "--standing"]), "v2 gets mask, verbose, parent, stdin, extras")
	var v1 := Supervisor.build_args("v1", "32x27", false, 0, false, "--near")
	_expect(v1 == PackedStringArray(["--port", "27015", "--mask-size", "32x27", "--near"]), "v1 gets mask size too")
	var sim := Supervisor.build_args("sim", "48x40", false, 42, false, "  --motion  sweep ")
	_expect(not sim.has("--mask-size"), "sim never gets --mask-size, it would reject it")
	_expect(not sim.has("--stdin-control"), "plain launch has no stdin control")
	_expect(sim.has("sweep") and sim.has("--motion"), "extra args split on spaces")
	_expect(Supervisor.next_in(Supervisor.VARIANTS, "sim") == "auto", "variant cycle wraps")
	_expect(not v2.has("--multi") and not sim.has("--players"), "single-player launches never get --multi or --players")
	var v2_multi := Supervisor.build_args("v2", "64x53", false, 42, true, "", true, 3)
	_expect(v2_multi == PackedStringArray(["--port", "27015", "--mask-size", "64x53", "--multi", "--parent-pid", "42", "--stdin-control"]), "v2 multi gets --multi and no --players")
	var v1_multi := Supervisor.build_args("v1", "32x27", false, 0, false, "", true, 4)
	_expect(v1_multi.has("--multi") and not v1_multi.has("--players"), "v1 multi gets --multi only")
	var sim_multi := Supervisor.build_args("sim", "64x53", false, 42, false, "", true, 3)
	_expect(sim_multi == PackedStringArray(["--port", "27015", "--multi", "--players", "3", "--parent-pid", "42"]), "sim multi gets --multi --players 3")
	var sim_capped := Supervisor.build_args("sim", "64x53", false, 0, false, "", true, 40)
	_expect(sim_capped.has("--players") and sim_capped[sim_capped.find("--players") + 1] == "6", "sim players capped at 6")
	var sim_single := Supervisor.build_args("sim", "64x53", false, 0, false, "", false, 3)
	_expect(not sim_single.has("--players"), "sim player count is ignored while multiplayer is off")
	for extra: String in ["--intruder", "--motion lost", "--motion=lost"]:
		var fixed := Supervisor.build_args("sim", "64x53", false, 0, false, extra, true, 3)
		_expect(fixed.has("--multi") and not fixed.has("--players"),
			"sim skips --players next to '%s', which SimBridge rejects" % extra)
	var wave := Supervisor.build_args("sim", "64x53", false, 0, false, "--motion wave", true, 3)
	_expect(wave.has("--players"), "other motions keep --players")


# --- state machine -----------------------------------------------------------------


func _test_launch_after_probe_and_running() -> void:
	_section("probe then launch then running")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	var probe: FakeProbe = parts[2]
	sup.variant = "sim"
	sup.begin(1000)
	_expect(sup.get_state() == &"probing", "startup listens first")
	sup.step(1500)
	_expect(backend.launches.is_empty(), "no launch during the probe window")
	sup.step(1000 + Supervisor.PROBE_MS)
	_expect(sup.get_state() == &"starting", "launches after the probe window")
	_expect(backend.launches.size() == 1 and String(backend.launches[0]["path"]).ends_with("SimBridge.exe"), "launched the sim build")
	_expect(PackedStringArray(backend.launches[0]["args"]).has("--stdin-control"), "piped launch asks for stdin control")
	_expect(not PackedStringArray(backend.launches[0]["plain"]).has("--stdin-control"), "fallback launch does not")
	probe.packets = 3
	sup.step(2500)
	_expect(sup.get_state() == &"running", "packets make it running")
	var status: Dictionary = sup.get_status()
	_expect(int(status["pid"]) == backend.last_pid(), "status reports the child pid")
	_expect(float(status["uptime_s"]) > 0.0, "uptime counts from launch")
	sup.free()


func _test_crash_restarts_with_backoff() -> void:
	_section("crash restarts with backoff")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	_running(parts)
	var t := 5000
	var expected_waits := [1000, 2000, 4000, 8000, 15000, 15000]
	for i in expected_waits.size():
		backend.exit_codes[backend.last_pid()] = 3
		backend.running[backend.last_pid()] = false
		sup.step(t)
		_expect(sup.get_state() == &"crashed", "exit is a crash (%d)" % i)
		var wait := int(expected_waits[i])
		var launches_before := backend.launches.size()
		sup.step(t + wait - 1)
		_expect(backend.launches.size() == launches_before, "waits the full backoff %d ms" % wait)
		sup.step(t + wait)
		_expect(backend.launches.size() == launches_before + 1, "relaunches after %d ms" % wait)
		t += wait + 10
	_expect(int(sup.get_status()["restart_count"]) == expected_waits.size(), "restart count tracks relaunches")
	_expect(String(sup.get_status()["last_error"]).contains("code 3"), "last error keeps the exit code")
	sup.free()


func _test_stall_kills_and_restarts() -> void:
	_section("stall kills and restarts")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	var probe: FakeProbe = parts[2]
	_running(parts)
	var pid := backend.last_pid()
	var last := 1500 + Supervisor.PROBE_MS
	sup.step(last + Supervisor.STALL_TIMEOUT_MS)
	_expect(sup.get_state() == &"running", "exactly the timeout is not yet a stall")
	sup.step(last + Supervisor.STALL_TIMEOUT_MS + 1)
	_expect(sup.get_state() == &"stalled", "silent child is stalled")
	_expect(backend.kills.has(pid), "the hung child was killed")
	_expect(String(sup.get_status()["last_error"]).begins_with("stalled"), "stall is the last error")
	sup.step(last + Supervisor.STALL_TIMEOUT_MS + 1001)
	_expect(sup.get_state() == &"starting", "relaunched after the first backoff step")

	# A child that never sends anything is caught by the startup timeout.
	var launched_at := last + Supervisor.STALL_TIMEOUT_MS + 1001
	sup.step(launched_at + Supervisor.STARTUP_TIMEOUT_MS)
	_expect(sup.get_state() == &"starting", "startup window is honoured")
	sup.step(launched_at + Supervisor.STARTUP_TIMEOUT_MS + 1)
	_expect(sup.get_state() == &"stalled", "no first packet within the window is a stall")
	probe.packets += 0
	sup.free()


func _test_stable_run_resets_backoff() -> void:
	_section("stable run resets backoff")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	var probe: FakeProbe = parts[2]
	_running(parts)
	backend.running[backend.last_pid()] = false
	sup.step(5000)
	sup.step(6000)
	probe.packets += 1
	sup.step(6100)
	_expect(sup.get_state() == &"running", "back to running")
	_expect(int(sup.get_status()["failures"]) == 1, "one failure on the books")
	var t := 6100
	while t < 6100 + Supervisor.STABLE_RESET_MS:
		t += 500
		probe.packets += 15
		sup.step(t)
	_expect(int(sup.get_status()["failures"]) == 0, "a stable period clears the backoff")
	_expect(float(sup.get_status()["packets_per_s"]) > 25.0, "packet rate is measured")
	sup.free()


func _test_auto_restart_off_stays_crashed() -> void:
	_section("auto-restart off")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	_running(parts)
	sup.auto_restart = false
	var before := backend.launches.size()
	backend.running[backend.last_pid()] = false
	sup.step(5000)
	sup.step(60000)
	_expect(sup.get_state() == &"crashed", "stays crashed")
	_expect(backend.launches.size() == before, "no relaunch")
	_expect(float(sup.get_status()["restart_in_s"]) < 0.0, "no restart scheduled")
	sup.set_auto_restart(true)
	sup.step(61000)
	_expect(backend.launches.size() == before + 1, "turning it back on schedules a restart")
	sup.free()


func _test_adopts_external_bridge() -> void:
	_section("adopt an already running bridge")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	var probe: FakeProbe = parts[2]
	probe.packets = 100
	sup.variant = "sim"
	sup.begin(1000)
	probe.packets = 110
	sup.step(1100)
	_expect(sup.get_state() == &"external", "packets during the probe mean someone else runs one")
	sup.step(1000 + Supervisor.PROBE_MS + 500)
	_expect(backend.launches.is_empty(), "adopted bridge is left alone")
	sup.step(1100 + Supervisor.STALL_TIMEOUT_MS + 1)
	_expect(sup.get_state() == &"starting", "quiet adopted bridge is replaced by ours")
	_expect(backend.launches.size() == 1, "one launch")
	sup.free()


func _test_disabled_paths() -> void:
	_section("disabled paths")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	sup.autostart = false
	sup.begin(1000)
	sup.step(10000)
	_expect(sup.get_state() == &"disabled", "autostart off keeps it disabled")
	_expect((parts[1] as FakeBackend).launches.is_empty(), "nothing launched")
	_expect(String(sup.get_status()["disabled_reason"]).contains("mouse"), "reason names mouse and keyboard mode")
	sup.variant = "sim"
	sup.start()
	_expect(sup.get_state() == &"starting", "manual start still works")
	sup.free()

	parts = _make(_sim_paths())
	sup = parts[0]
	sup._apply_cmdline(PackedStringArray(["--no-bridge"]))
	sup.begin(1000)
	_expect(sup.get_state() == &"disabled", "--no-bridge disables")
	sup.free()

	parts = _make(_sim_paths())
	sup = parts[0]
	(parts[2] as FakeProbe).bound = false
	sup.begin(1000)
	_expect(sup.get_state() == &"disabled", "port held elsewhere disables")
	_expect(String(sup.get_status()["disabled_reason"]).contains("27015"), "reason names the port")
	sup.free()

	parts = _make(_sim_paths())
	sup = parts[0]
	sup.autostart = false
	sup._apply_cmdline(PackedStringArray(["--bridge", "--bridge-variant=sim", "--bridge-verbose"]))
	_expect(sup.autostart and sup.variant == "sim" and sup.verbose, "--bridge forces launch with the chosen variant")
	sup.free()


func _test_auto_variant_falls_back_to_v1() -> void:
	_section("auto variant")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	sup.variant = "auto"
	sup.begin(0)
	sup.step(Supervisor.PROBE_MS)
	_expect(String(backend.launches[0]["path"]).ends_with("KinectV2Bridge.exe"), "auto tries v2 first")
	backend.running[backend.last_pid()] = false
	sup.step(2000)
	sup.step(3000)
	_expect(String(backend.launches[1]["path"]).ends_with("KinectV1Bridge.exe"), "v2 dying before streaming moves auto to v1")
	sup.free()


func _test_missing_exe_is_a_failure() -> void:
	_section("missing exe")
	var parts := _make([])
	var sup = parts[0]
	sup.variant = "v2"
	sup.begin(0)
	sup.step(Supervisor.PROBE_MS)
	_expect(sup.get_state() == &"crashed", "missing exe counts as a failed start")
	_expect(String(sup.get_status()["last_error"]).contains("KinectV2Bridge.exe"), "error lists the paths it tried")
	_expect(float(sup.get_status()["restart_in_s"]) > 0.0, "retries later, a build may appear")
	sup.free()


func _test_stop_restart_and_quit() -> void:
	_section("stop, restart, quit")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	_running(parts)
	var pid := backend.last_pid()
	sup.stop()
	_expect(sup.get_state() == &"stopping", "stop asks first")
	sup.step(4000)
	_expect(sup.get_state() == &"stopping", "waits within the grace period")
	sup.step(4000 + Supervisor.STOP_GRACE_MS + 10)
	_expect(sup.get_state() == &"stopped", "then stops")
	_expect(backend.kills.has(pid), "a child ignoring stop is killed")
	sup.step(90000)
	_expect(backend.launches.size() == 1, "a stopped bridge is not restarted")

	sup.restart()
	_expect(sup.get_state() == &"starting", "restart from stopped launches")
	pid = backend.last_pid()
	sup.restart()
	_expect(sup.get_state() == &"stopping", "restart of a live child stops it first")
	backend.running[pid] = false
	sup.step(100000)
	_expect(sup.get_state() == &"starting" and backend.launches.size() == 3, "and relaunches once it exits")

	pid = backend.last_pid()
	sup.set_mask_size("32x27")
	_expect(backend.launches.size() == 3, "mask size does not restart a sim bridge")
	sup.set_verbose(true)
	_expect(sup.get_state() == &"stopping", "verbose change restarts to apply the flag")
	backend.running[pid] = false
	sup.step(100100)
	_expect(PackedStringArray(backend.launches[-1]["args"]).has("--verbose"), "relaunch carries --verbose")

	pid = backend.last_pid()
	sup.shutdown_now()
	_expect(not backend.is_running(pid), "quit leaves no child running")
	_expect(int(sup.get_status()["pid"]) == -1, "quit forgets the pid")
	_expect(sup.get_state() == &"stopped", "quit leaves the supervisor stopped")
	var launches_at_quit := backend.launches.size()
	sup.step(200000)
	_expect(backend.launches.size() == launches_at_quit, "no relaunch after quit")
	sup.free()


func _test_multi_flag_restarts_owned_bridge() -> void:
	_section("multiplayer flag")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	sup.sim_players = 3
	_running(parts)
	_expect(not PackedStringArray(backend.launches[-1]["args"]).has("--multi"), "starts single-player")
	var pid := backend.last_pid()
	sup.set_multi(false)
	_expect(sup.get_state() == &"running", "setting the same value changes nothing")
	sup.set_multi(true)
	_expect(sup.get_state() == &"stopping", "turning multiplayer on restarts the owned bridge")
	backend.running[pid] = false
	sup.step(50000)
	var args := PackedStringArray(backend.launches[-1]["args"])
	_expect(args.has("--multi") and args.has("--players") and args[args.find("--players") + 1] == "3", "relaunch carries --multi --players 3")
	_expect(bool(sup.get_status()["multi"]) and int(sup.get_status()["sim_players"]) == 3, "status reports multi and players")
	pid = backend.last_pid()
	sup.set_sim_players(4)
	_expect(sup.get_state() == &"stopping", "a new sim player count restarts a multi sim bridge")
	backend.running[pid] = false
	sup.step(51000)
	args = PackedStringArray(backend.launches[-1]["args"])
	_expect(args[args.find("--players") + 1] == "4", "relaunch carries the new count")
	pid = backend.last_pid()
	sup.set_multi(false)
	backend.running[pid] = false
	sup.step(52000)
	_expect(not PackedStringArray(backend.launches[-1]["args"]).has("--multi"), "turning it off relaunches without --multi")
	sup.shutdown_now()
	sup.free()

	var stopped := _make(_sim_paths())
	var idle = stopped[0]
	var idle_backend: FakeBackend = stopped[1]
	idle.set_multi(true)
	_expect(idle_backend.launches.is_empty(), "no bridge of ours running means nothing to restart")
	idle._apply_cmdline(PackedStringArray(["--bridge-players=5"]))
	_expect(idle.sim_players == 5, "--bridge-players sets the sim player count")
	idle._apply_cmdline(PackedStringArray(["--bridge-players=lots"]))
	_expect(idle.sim_players == 5, "a non-number is ignored")
	idle.set_sim_players(2)
	idle.free()
	var again = Supervisor.new()
	again.config_path = CONFIG_PATH
	again.load_settings()
	_expect(again.sim_players == 2, "sim player count persists")
	again.free()


func _test_old_bridge_rejecting_multi_retries_once() -> void:
	_section("old bridge that rejects --multi")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	var probe: FakeProbe = parts[2]
	sup.variant = "sim"
	sup.auto_restart = false
	sup.multi = true
	sup.begin(1000)
	sup.step(1000 + Supervisor.PROBE_MS)
	_expect(PackedStringArray(backend.launches[-1]["args"]).has("--multi"), "first launch carries --multi")
	# Exits at once with the usage error code, before any packet.
	var pid := backend.last_pid()
	backend.running[pid] = false
	backend.exit_codes[pid] = 2
	sup.step(2000 + Supervisor.PROBE_MS)
	sup.step(2001 + Supervisor.PROBE_MS)
	_expect(backend.launches.size() == 2, "retries straight away, even with auto-restart off")
	var retry := PackedStringArray(backend.launches[-1]["args"])
	_expect(not retry.has("--multi") and not retry.has("--players"), "the retry drops --multi and --players")
	var logged := false
	for line: String in sup.get_log_lines(20):
		if line.contains("retrying once without --multi"):
			logged = true
	_expect(logged, "the log says why")
	probe.packets += 5
	sup.step(2500 + Supervisor.PROBE_MS)
	_expect(sup.get_state() == &"running", "the old bridge runs single-body")
	_expect(bool(sup.get_status()["multi_refused"]), "status reports the refusal")
	# A later crash of the same bridge does not bring --multi back.
	pid = backend.last_pid()
	backend.running[pid] = false
	sup.start()
	_expect(not PackedStringArray(backend.launches[-1]["args"]).has("--multi"), "relaunches stay without --multi this session")
	sup.shutdown_now()
	sup.free()

	# Fails without --multi as well: the flag was not the cause, so after the
	# one retry the normal failure path takes over and --multi comes back.
	var both := _make(_sim_paths())
	var sup2 = both[0]
	var backend2: FakeBackend = both[1]
	sup2.variant = "sim"
	sup2.auto_restart = false
	sup2.multi = true
	sup2.begin(1000)
	sup2.step(1000 + Supervisor.PROBE_MS)
	backend2.running[backend2.last_pid()] = false
	sup2.step(2000 + Supervisor.PROBE_MS)
	sup2.step(2001 + Supervisor.PROBE_MS)
	backend2.running[backend2.last_pid()] = false
	sup2.step(3000 + Supervisor.PROBE_MS)
	sup2.step(60000)
	_expect(backend2.launches.size() == 2 and sup2.get_state() == &"crashed", "only one retry, then auto-restart off is respected")
	_expect(not bool(sup2.get_status()["multi_refused"]), "the refusal is dropped once --multi is ruled out")
	sup2.start()
	_expect(PackedStringArray(backend2.launches[-1]["args"]).has("--multi"), "the next launch tries --multi again")
	sup2.shutdown_now()
	sup2.free()


func _test_orphan_from_previous_session_is_killed() -> void:
	_section("orphan cleanup")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	var backend: FakeBackend = parts[1]
	var config := ConfigFile.new()
	config.set_value("runtime", "pid", 777)
	config.set_value("runtime", "image", "SimBridge.exe")
	config.save(CONFIG_PATH)
	backend.running[777] = true
	backend.images[777] = "SimBridge.exe"
	sup.begin(0)
	_expect(backend.kills.has(777), "recorded orphan with a matching image is killed")
	sup.free()

	parts = _make(_sim_paths())
	sup = parts[0]
	backend = parts[1]
	config.save(CONFIG_PATH)
	backend.running[777] = true
	backend.images[777] = "notepad.exe"
	sup.begin(0)
	_expect(not backend.kills.has(777), "a reused pid belonging to another program survives")
	sup.free()


func _test_settings_persist() -> void:
	_section("settings persist")
	var parts := _make(_sim_paths())
	var sup = parts[0]
	sup.set_variant("v1")
	sup.set_mask_size("48x40")
	sup.set_verbose(true)
	sup.set_auto_restart(false)
	sup.set_autostart(false)
	sup.free()
	var again = Supervisor.new()
	again.config_path = CONFIG_PATH
	again.load_settings()
	_expect(again.variant == "v1" and again.mask_size == "48x40", "variant and mask size reload")
	_expect(again.verbose and not again.auto_restart and not again.autostart, "toggles reload")
	var config := ConfigFile.new()
	config.load(CONFIG_PATH)
	config.set_value("bridge", "variant", "v9")
	config.save(CONFIG_PATH)
	again.load_settings()
	_expect(again.variant == "auto", "unknown saved variant falls back to auto")
	again.free()


func _test_debug_overlay_controls() -> void:
	_section("debug overlay controls")
	var input := root.get_node_or_null(^"UTFKctInputManager")
	var sup = input.get_bridge_supervisor() if input != null else null
	_expect(sup != null, "UTFKctInputManager owns a supervisor")
	if sup == null:
		return
	_expect(sup.get_state() == &"disabled", "headless test runs never launch a bridge")
	sup.config_path = CONFIG_PATH
	# Loaded at run time: compiling it with this file would happen before the
	# autoload names it uses are registered.
	var overlay_script: GDScript = load("res://addons/utfpr_kinect/ui/debug_overlay.gd")
	var overlay: Node = overlay_script.new()
	root.add_child(overlay)
	var text: String = overlay.compose_bridge()
	_expect(text.contains("BRIDGE") and text.contains("disabled"), "panel shows the state")
	_expect(text.contains("headless"), "panel explains why it is disabled")
	var verbose_before: bool = sup.verbose
	_expect(overlay.run_bridge_command(&"toggle_verbose"), "verbose command runs")
	_expect(sup.verbose != verbose_before, "verbose toggled")
	overlay.run_bridge_command(&"toggle_verbose")
	var variant_before: String = sup.variant
	overlay.run_bridge_command(&"cycle_variant")
	_expect(sup.variant == Supervisor.next_in(Supervisor.VARIANTS, variant_before), "variant cycles")
	var mask_before: String = sup.mask_size
	overlay.run_bridge_command(&"cycle_mask_size")
	_expect(sup.mask_size == Supervisor.next_in(Supervisor.MASK_SIZES, mask_before), "mask size cycles")
	var auto_before: bool = sup.auto_restart
	overlay.run_bridge_command(&"toggle_auto_restart")
	_expect(sup.auto_restart != auto_before, "auto-restart toggles")
	_expect(not overlay.run_bridge_command(&"launch_rockets"), "unknown command is refused")
	var keys: Array = []
	for entry: Array in overlay.BRIDGE_KEYS:
		keys.append(int(entry[0]))
	_expect(keys.size() == 10 and not keys.has(KEY_F1) and not keys.has(KEY_F2), "ten debug hotkeys, none on F1 or F2")
	_expect(not keys.has(KEY_F12), "nothing on F12, which Windows reserves for debuggers")
	_expect(overlay.command_for_key(_key(KEY_F11)) == &"toggle_multiplayer", "F11 toggles multiplayer")
	_expect(overlay.command_for_key(_key(KEY_F11, true)) == &"cycle_join_mode", "Shift+F11 cycles the join mode")
	_expect(overlay.command_for_key(_key(KEY_F3)) == &"start", "F3 starts the bridge")
	_expect(overlay.command_for_key(_key(KEY_F3, true)).is_empty(), "Shift+F3 does nothing")
	_expect(overlay.command_for_key(_key(KEY_F11, false, true)).is_empty()
		and overlay.command_for_key(_key(KEY_F11, true, true)).is_empty(), "Ctrl+F11 and Ctrl+Shift+F11 do nothing")
	var alt := _key(KEY_F11)
	alt.alt_pressed = true
	_expect(overlay.command_for_key(alt).is_empty(), "Alt+F11 does nothing")
	_expect(overlay.command_for_key(_key(KEY_F12)).is_empty(), "F12 does nothing")
	_expect(input.DEFAULT_JOIN_MODE == UTFKctPlayerRoster.JOIN_RAISE_HAND, "players join by raising a hand unless a setting says otherwise")
	var mp_before: bool = input.is_multiplayer_enabled()
	var mode_before: StringName = input.get_join_mode()
	_expect(overlay.run_bridge_command(&"toggle_multiplayer"), "multiplayer command runs")
	_expect(input.is_multiplayer_enabled() != mp_before and sup.multi == input.is_multiplayer_enabled(), "multiplayer toggled and passed to the supervisor")
	_expect(overlay.compose_multiplayer().contains("MULTIPLAYER"), "overlay has a multiplayer section")
	_expect(overlay.run_bridge_command(&"cycle_join_mode"), "join mode command runs")
	_expect(input.get_join_mode() == UTFKctPlayerRoster.next_join_mode(mode_before), "join mode cycles")
	var saved := ConfigFile.new()
	saved.load(CONFIG_PATH)
	_expect(bool(saved.get_value("multiplayer", "enabled", mp_before)) == input.is_multiplayer_enabled()
		and str(saved.get_value("multiplayer", "join_mode", "")) == String(input.get_join_mode()),
		"multiplayer and join mode saved beside the bridge settings")

	# A command-line override must not be written back by the other key.
	var seeded := ConfigFile.new()
	seeded.set_value("multiplayer", "enabled", false)
	seeded.set_value("multiplayer", "join_mode", "raise_hand")
	seeded.save(CONFIG_PATH)
	input._apply_multiplayer_cmdline(PackedStringArray(["--join-mode=stand_still", "--multiplayer"]))
	_expect(input.get_join_mode() == UTFKctPlayerRoster.JOIN_STAND_STILL, "--join-mode overrides the live mode")
	overlay.run_bridge_command(&"toggle_multiplayer")
	saved = ConfigFile.new()
	saved.load(CONFIG_PATH)
	_expect(str(saved.get_value("multiplayer", "join_mode", "")) == "raise_hand", "F11 leaves the saved join mode alone under --join-mode")
	_expect(bool(saved.get_value("multiplayer", "enabled", true)) == input.is_multiplayer_enabled(), "F11 saves the multiplayer switch")
	seeded.save(CONFIG_PATH)
	input._apply_multiplayer_cmdline(PackedStringArray(["--multiplayer"]))
	overlay.run_bridge_command(&"cycle_join_mode")
	saved = ConfigFile.new()
	saved.load(CONFIG_PATH)
	_expect(not bool(saved.get_value("multiplayer", "enabled", true)), "Shift+F11 leaves the saved switch alone under --multiplayer")
	_expect(str(saved.get_value("multiplayer", "join_mode", "")) == String(input.get_join_mode()), "Shift+F11 saves the join mode")

	input.set_multiplayer_enabled(mp_before)
	input.set_join_mode(mode_before)
	overlay.queue_free()


func _key(keycode: Key, shift: bool = false, ctrl: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	return event
