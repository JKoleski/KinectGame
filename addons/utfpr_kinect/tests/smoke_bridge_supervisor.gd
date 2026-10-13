## End-to-end smoke test for the bridge supervisor with a real SimBridge.
##
## The supervisor runs a local SimBridge build or the committed prebuilt one:
##
##     godot --headless --path . --script res://addons/utfpr_kinect/tests/smoke_bridge_supervisor.gd -- --bridge --bridge-variant=sim
##
## The UTFKctInputManager autoload launches SimBridge through its supervisor. This
## script waits for packets, kills the bridge with taskkill as an outside
## crash would, waits for the supervisor to bring it back, then shuts down and
## checks that no bridge process is left. Windows only. Exits 0 on success.
extends SceneTree

const TIMEOUT_S := 40.0

var _elapsed: float = 0.0
var _phase: String = "wait_running"
var _first_pid: int = -1
var _killed_at: float = -1.0
var _failures: PackedStringArray = []
var _next_report: float = 0.0


func _process(delta: float) -> bool:
	_elapsed += delta
	var input := root.get_node_or_null(^"UTFKctInputManager")
	var supervisor: Variant = input.get_bridge_supervisor() if input != null else null
	if supervisor == null:
		return _finish("UTFKctInputManager has no bridge supervisor")
	var status: Dictionary = supervisor.get_status()
	if _elapsed >= _next_report:
		_next_report = _elapsed + 1.0
		print("[%5.1fs] state=%s pid=%d packets/s=%.1f restarts=%d error=%s" % [
			_elapsed, status["state"], status["pid"], status["packets_per_s"],
			status["restart_count"], status["last_error"]])
	if _elapsed > TIMEOUT_S:
		return _finish("timed out in phase " + _phase)

	match _phase:
		"wait_running":
			if status["state"] == &"running" and float(status["packets_per_s"]) > 5.0:
				_first_pid = int(status["pid"])
				print("SMOKE running pid %d at %.1f pkt/s" % [_first_pid, status["packets_per_s"]])
				var out: Array = []
				var code := OS.execute("taskkill", ["/F", "/PID", str(_first_pid)], out, true)
				print("SMOKE taskkill exit %d: %s" % [code, str(out).strip_edges()])
				_killed_at = _elapsed
				_phase = "wait_crash"
		"wait_crash":
			if status["state"] == &"crashed" or status["state"] == &"stalled":
				print("SMOKE supervisor saw the crash: %s" % status["last_error"])
				_phase = "wait_restart"
		"wait_restart":
			if status["state"] == &"running" and int(status["pid"]) != _first_pid and int(status["restart_count"]) >= 1:
				print("SMOKE restarted as pid %d, %.1f s after the kill" % [status["pid"], _elapsed - _killed_at])
				var last_pid := int(status["pid"])
				var captured: PackedStringArray = supervisor.get_log_lines(40)
				var bridge_lines := 0
				for line in captured:
					if not line.begins_with("supervisor:"):
						bridge_lines += 1
				print("SMOKE captured %d bridge output lines, e.g. %s" % [bridge_lines, captured[captured.size() - 1] if not captured.is_empty() else "none"])
				if not bool(status["log_captured"]) or bridge_lines == 0:
					_failures.append("no bridge output captured")
				supervisor.shutdown_now()
				print("SMOKE " + supervisor.get_log_lines(1)[0])
				if _pid_alive(last_pid):
					_failures.append("bridge pid %d still alive after shutdown" % last_pid)
				else:
					print("SMOKE pid %d gone after shutdown" % last_pid)
				return _finish("")
	return false


func _pid_alive(pid: int) -> bool:
	var out: Array = []
	OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], out)
	return not out.is_empty() and String(out[0]).contains("\"%d\"" % pid)


func _finish(error: String) -> bool:
	if not error.is_empty():
		_failures.append(error)
	if _failures.is_empty():
		print("SMOKE PASS")
		quit(0)
	else:
		for f in _failures:
			print("SMOKE FAIL " + f)
		quit(1)
	return true
