#!/usr/bin/env bash
# Runs the game's and the module's headless suites from this project.
#
#   GODOT=/path/to/godot tests/run_tests.sh [--keep] [suite.gd ...]
#
# Imports the project once, then runs every tests/test_*.gd and
# addons/utfpr_kinect/tests/test_*.gd, or only the suites named on the command
# line. test_bridge_integration.gd needs SimBridge running and is skipped.
#
# APPDATA and XDG_DATA_HOME point into a temp folder, so user:// files never
# touch your real profile. The folder is deleted when every suite passes, and
# kept (with its logs) when one fails or with --keep.
#
# Exits 0 when every suite exits 0 and prints no "SCRIPT ERROR" line.
set -u

GODOT="${GODOT:-godot}"
project="$(cd "$(dirname "$0")/.." && pwd)"
keep=0
names=()
for arg in "$@"; do
	case "$arg" in
		--keep) keep=1 ;;
		*) names+=("$(basename "$arg")") ;;
	esac
done
if ! command -v "$GODOT" >/dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "Godot not found. Set GODOT to the Godot 4.7 console executable." >&2
	exit 2
fi

# Suite name -> res:// path. The game's folder wins when both have a name.
declare -A suites=()
for f in "$project"/addons/utfpr_kinect/tests/test_*.gd; do
	name="$(basename "$f")"
	[ "$name" = "test_bridge_integration.gd" ] && continue
	suites["$name"]="res://addons/utfpr_kinect/tests/$name"
done
for f in "$project"/tests/test_*.gd; do
	name="$(basename "$f")"
	suites["$name"]="res://tests/$name"
done
if [ ${#names[@]} -eq 0 ]; then
	names=($(printf '%s\n' "${!suites[@]}" | sort))
fi

scratch="$(mktemp -d "${TMPDIR:-/tmp}/kinectgame_tests.XXXXXX")"
logs="$scratch/logs"
mkdir -p "$logs" "$scratch/appdata"
export APPDATA="$scratch/appdata"
export XDG_DATA_HOME="$scratch/appdata"

"$GODOT" --headless --path "$project" --import > "$logs/import.log" 2>&1
rc=$?
if [ $rc -ne 0 ]; then
	echo "FAIL import exited $rc (see $logs/import.log)"
	exit 1
fi

failed=0
for name in "${names[@]}"; do
	path="${suites[$name]:-}"
	base="${name%.gd}"
	if [ -z "$path" ]; then
		echo "FAIL  $base  no such suite"
		failed=$((failed + 1))
		continue
	fi
	"$GODOT" --headless --path "$project" -s "$path" > "$logs/$base.log" 2>&1
	rc=$?
	errors=$(grep -c "SCRIPT ERROR" "$logs/$base.log")
	summary=$(grep -E "passed|PASS|FAIL" "$logs/$base.log" | tail -n 1 | sed 's/^ *//')
	if [ $rc -eq 0 ] && [ "$errors" -eq 0 ]; then
		echo "ok    $base  $summary"
	else
		echo "FAIL  $base  exit $rc, $errors SCRIPT ERROR lines  $summary"
		failed=$((failed + 1))
	fi
done

if [ $failed -eq 0 ] && [ $keep -eq 0 ]; then
	rm -rf "$scratch"
	echo "All ${#names[@]} suites passed."
	exit 0
fi
echo "Logs: $logs"
[ $failed -eq 0 ] && echo "All ${#names[@]} suites passed." || echo "$failed of ${#names[@]} suites failed."
[ $failed -eq 0 ]
