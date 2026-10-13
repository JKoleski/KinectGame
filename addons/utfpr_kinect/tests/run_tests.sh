#!/usr/bin/env bash
# Runs the module's test suites in a throwaway host project.
#
#   GODOT=/path/to/godot addons/utfpr_kinect/tests/run_tests.sh [--keep] [suite.gd ...]
#
# The addon cannot hold its own project.godot (Godot skips a folder that has
# one), so this script builds a host in a temp folder: a minimal project.godot
# with the plugin enabled and its two autoloads, and a copy of the addon in
# addons/utfpr_kinect. It finishes the host with host_setup.gd, imports it,
# then runs every tests/test_*.gd headless, or only the suites named on the
# command line. test_bridge_integration.gd is skipped because it needs a bridge
# already running.
#
# APPDATA points into the host, so user:// files never touch your real
# settings. The host is deleted when every suite passes, and kept (with its
# logs) when one fails or with --keep.
#
# Exits 0 when every suite exits 0 and prints no "SCRIPT ERROR" line.
set -u

GODOT="${GODOT:-godot}"
here="$(cd "$(dirname "$0")" && pwd)"
addon="$(cd "$here/.." && pwd)"
keep=0
suites=()
for arg in "$@"; do
	case "$arg" in
		--keep) keep=1 ;;
		*) suites+=("$(basename "$arg")") ;;
	esac
done
if ! command -v "$GODOT" >/dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "Godot not found. Set GODOT to the Godot 4.7 console executable." >&2
	exit 2
fi
if [ ${#suites[@]} -eq 0 ]; then
	for f in "$here"/test_*.gd; do
		name="$(basename "$f")"
		[ "$name" = "test_bridge_integration.gd" ] && continue
		suites+=("$name")
	done
fi

host="$(mktemp -d "${TMPDIR:-/tmp}/utfpr_kinect_host.XXXXXX")"
logs="$host/logs"
mkdir -p "$host/addons/utfpr_kinect" "$logs" "$host/appdata"
export APPDATA="$host/appdata"
export XDG_DATA_HOME="$host/appdata"

# Copy the addon without git data and .NET build output.
(cd "$addon" && tar -cf - --exclude=./.git --exclude='bin' --exclude='obj' .) \
	| (cd "$host/addons/utfpr_kinect" && tar -xf -)

cat > "$host/project.godot" <<'EOF'
config_version=5

[application]

config/name="utfpr_kinect test host"
config/features=PackedStringArray("4.7")

[autoload]

UTFKctAccessibilityManager="*res://addons/utfpr_kinect/core/accessibility_manager.gd"
UTFKctInputManager="*res://addons/utfpr_kinect/core/input_manager.gd"

[editor_plugins]

enabled=PackedStringArray("res://addons/utfpr_kinect/plugin.cfg")
EOF

echo "Host: $host"
# A first import of a fresh project has crashed once inside Godot while
# importing a font. Import twice; the second pass must succeed.
"$GODOT" --headless --path "$host" --import > "$logs/import1.log" 2>&1
first=$?
"$GODOT" --headless --path "$host" --import > "$logs/import2.log" 2>&1
second=$?
[ $first -ne 0 ] && echo "note: first import exited $first (see $logs/import1.log)"
if [ $second -ne 0 ]; then
	echo "FAIL import exited $second (see $logs/import2.log)"
	exit 1
fi
if ! "$GODOT" --headless --path "$host" -s res://addons/utfpr_kinect/tests/host_setup.gd > "$logs/host_setup.log" 2>&1; then
	echo "FAIL host_setup.gd (see $logs/host_setup.log)"
	exit 1
fi

failed=0
for suite in "${suites[@]}"; do
	name="${suite%.gd}"
	"$GODOT" --headless --path "$host" -s "res://addons/utfpr_kinect/tests/$suite" > "$logs/$name.log" 2>&1
	rc=$?
	errors=$(grep -c "SCRIPT ERROR" "$logs/$name.log")
	summary=$(grep -E "passed|PASS|FAIL" "$logs/$name.log" | tail -n 1 | sed 's/^ *//')
	if [ $rc -eq 0 ] && [ "$errors" -eq 0 ]; then
		echo "ok    $name  $summary"
	else
		echo "FAIL  $name  exit $rc, $errors SCRIPT ERROR lines  $summary"
		failed=$((failed + 1))
	fi
done

if [ $failed -eq 0 ] && [ $keep -eq 0 ]; then
	rm -rf "$host"
	echo "All ${#suites[@]} suites passed."
	exit 0
fi
echo "Logs: $logs"
[ $failed -eq 0 ] && echo "All ${#suites[@]} suites passed." || echo "$failed of ${#suites[@]} suites failed."
[ $failed -eq 0 ]
