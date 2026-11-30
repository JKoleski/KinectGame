#!/usr/bin/env bash
# Rebuilds the Kinect bridges, then exports the game as one Windows exe that
# carries them. The game unpacks them beside itself the first time it needs one.
#
#   GODOT=/path/to/godot utility-scripts/build_release.sh
#
# Needs Godot 4.7 with its export templates and the .NET SDK 7.0 or newer. Set
# DOTNET if dotnet is not on PATH. The exe lands in utility-scripts/dist/.
#
# The sensor bridges compile against the Kinect SDK's reference assembly, found
# through KINECTSDK20_DIR and KINECTSDK10_DIR, each with
# Assemblies/Microsoft.Kinect.dll under it. Without one, that bridge keeps its
# committed build in prebuilt/ and the script prints a warning. A failed compile
# stops the script.
set -euo pipefail

GODOT="${GODOT:-godot}"
DOTNET="${DOTNET:-dotnet}"
project="$(cd "$(dirname "$0")/.." && pwd)"
bridges="$project/addons/utfpr_kinect/bridge"
stage="$project/embedded_bridges"
dist="$project/utility-scripts/dist"
output="$dist/City Power.exe"
preset="Windows Desktop"

fail() {
	echo "ERROR $*" >&2
	exit 1
}

for tool in "$GODOT" "$DOTNET"; do
	command -v "$tool" >/dev/null 2>&1 || fail "$tool not found. Set GODOT or DOTNET to the executable."
done

trap 'rm -rf "$stage"' EXIT

# Same selection as bridge/build.ps1. The Kinect runtime installs Microsoft.Kinect.dll
# and its licence does not allow copying it, so it never ships.
publish_bridge() {
	local name="$1" built="$2" destination="$bridges/prebuilt/$1"
	[ -e "$built/$name.exe" ] || fail "$name: the build left no $name.exe in $built"
	rm -rf "$destination"
	mkdir -p "$destination"
	find "$built" -maxdepth 1 -type f \
		\( -name '*.exe' -o -name '*.dll' -o -name '*.config' -o -name '*.runtimeconfig.json' -o -name '*.deps.json' \) \
		! -name 'Microsoft.Kinect.dll' -exec cp {} "$destination/" \;
}

# -r win-x64 because a plain build here would give SimBridge a Linux launcher with no .exe.
build_sim() {
	echo "== Building SimBridge"
	"$DOTNET" build "$bridges/SimBridge/SimBridge.csproj" -c Release -nologo -r win-x64 --no-self-contained \
		|| fail "SimBridge: dotnet build failed"
	publish_bridge SimBridge "$bridges/SimBridge/bin/Release/net7.0/win-x64"
}

build_sensor() {
	local name="$1" variable="$2" directory="${!2:-}"
	if [ -z "$directory" ] || [ ! -e "${directory%/}/Assemblies/Microsoft.Kinect.dll" ]; then
		[ -e "$bridges/prebuilt/$name/$name.exe" ] \
			|| fail "$name: $variable has no Assemblies/Microsoft.Kinect.dll and prebuilt/$name has no exe"
		echo "WARNING $name not rebuilt: $variable has no Assemblies/Microsoft.Kinect.dll. Packing the build in prebuilt/$name." >&2
		return
	fi
	echo "== Building $name"
	"$DOTNET" build "$bridges/$name/$name.csproj" -c Release -nologo "-p:$variable=${directory%/}/" \
		|| fail "$name: dotnet build failed"
	publish_bridge "$name" "$bridges/$name/bin/Release/net48"
}

build_sim
build_sensor KinectV2Bridge KINECTSDK20_DIR
build_sensor KinectV1Bridge KINECTSDK10_DIR

echo "== Exporting $preset"
rm -rf "$stage"
mkdir -p "$stage" "$dist"
cp -R "$bridges/prebuilt/." "$stage/"
rm -f "$output"
"$GODOT" --headless --path "$project" --import || fail "Godot import failed"
"$GODOT" --headless --path "$project" --export-release "$preset" "$output" \
	|| fail "the export failed. If it names a missing template, install 4.7 export templates through Editor > Manage Export Templates."
[ -e "$output" ] || fail "the export reported success but wrote no exe"

echo "Built $output"
