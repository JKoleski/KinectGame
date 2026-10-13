# Kinect bridges

Three console applications that read a sensor and stream normalized joints to
the game over loopback UDP. The game never links a Kinect SDK; each bridge links
only its own. The wire format is `addons/utfpr_kinect/docs/PROTOCOL.md`. Read that first.

| Project | Target | Needs | Builds on this machine |
| --- | --- | --- | --- |
| `SimBridge/` | `net7.0` | nothing | yes |
| `KinectV1Bridge/` | `net48`, x86 | Kinect for Windows SDK 1.8 | yes |
| `KinectV2Bridge/` | `net48`, x64 | Kinect for Windows SDK 2.0 | yes |

All three link one file, `Shared/BridgeCore.cs`. It holds the packet types, the
JSON writer, the eleven joint names, the UDP sender, and the body-lock rule. No
project has a private copy, so the wire format cannot drift between them.

## The game starts the bridge

You no longer start a bridge by hand. At startup the game launches one, reads
its output, and restarts it with a growing delay (1, 2, 4, 8, then 15 s) when it
exits or stops sending. On quit it stops the bridge. `addons/utfpr_kinect/docs/PROTOCOL.md` covers
the rules under "Process lifecycle".

### Which bridge runs

The variant setting picks the bridge. `auto` is the default. It launches the v2
bridge, and when that exits before sending anything, as it does with no sensor
attached, the next attempt uses the v1 bridge. `v2`, `v1`, and `sim` always run
that one bridge.

The game looks for the executable in these places, in order:

- Running from the editor or with the editor binary, under
  `addons/utfpr_kinect/bridge/` in the project:
  1. a local dotnet build, `<Name>/bin/Release/<framework>/<Name>.exe`, then
     the `Debug` folder. `<framework>` is `net48` for the sensor bridges and
     `net7.0` for SimBridge.
  2. the committed build, `prebuilt/<Name>/<Name>.exe`.
  3. `<Name>/<Name>.exe`.

  A fresh checkout runs the prebuilt bridges with no build step. Once you
  build a bridge yourself, your build wins.
- Exported game: `bridge/<Name>/<Name>.exe` next to the game executable, then
  `bridge/<Name>.exe`, then `<Name>.exe` in the game folder. Copy each
  `prebuilt/<Name>/` folder to `bridge/<Name>/` beside the game. Godot does not
  pack anything under `bridge/`, because the folder holds a `.gdignore`.

The project setting `utfpr_kinect/bridge/editor_root` moves the editor
folder, and `utfpr_kinect/bridge/export_subfolder` renames `bridge/` in an
export.

### Prebuilt bridges

`prebuilt/` holds Release builds of all three bridges, so a game can use the
module without the .NET SDK or a Kinect SDK. Each folder has the exe and every
file it loads except `Microsoft.Kinect.dll`:

| Folder | Files | Runs with |
| --- | --- | --- |
| `prebuilt/SimBridge/` | `SimBridge.exe`, `.dll`, `.deps.json`, `.runtimeconfig.json` | .NET 7 runtime or newer. The build sets `RollForward` to `Major`, so .NET 8 or 9 also works. |
| `prebuilt/KinectV2Bridge/` | `KinectV2Bridge.exe`, `.exe.config` | .NET Framework 4.8 and the Kinect for Windows Runtime 2.0 |
| `prebuilt/KinectV1Bridge/` | `KinectV1Bridge.exe`, `.exe.config` | .NET Framework 4.8 and the Kinect for Windows Runtime 1.8 |

`Microsoft.Kinect.dll` is left out on purpose. The Kinect runtime installs it
into the global assembly cache, a sensor cannot work without that runtime
anyway, and the SDK licence lists only the runtime installer as redistributable.
A sensor bridge started on a machine without its runtime prints
`Microsoft.Kinect 1.8 is not installed` (or 2.0) and exits with code 1.

### Rebuild the prebuilt bridges

`build.ps1` runs `dotnet build -c Release` for each bridge and replaces its
`prebuilt/<Name>/` folder with the result. It needs the .NET SDK 7.0 or newer.

```
powershell -ExecutionPolicy Bypass -File addons/utfpr_kinect/bridge/build.ps1
addons\utfpr_kinect\bridge\build.cmd -Bridge SimBridge
```

`-Bridge` takes any of `SimBridge`, `KinectV2Bridge`, `KinectV1Bridge`; the
default is all three. The sensor bridges compile against the SDK's
`Assemblies\Microsoft.Kinect.dll`, found through `KINECTSDK20_DIR` and
`KINECTSDK10_DIR`, or through `-KinectSdk20Dir <dir>` and `-KinectSdk10Dir
<dir>`. When an SDK is missing the script prints which one and where it
looked, skips that bridge, leaves its old `prebuilt/` folder alone, and exits
with code 1.

To use another executable, set `exe_path` in the `[bridge]` section of
`user://bridge.cfg`, or pass `--bridge-path=<file>` after `--` on the game's
command line. A relative path resolves against the game folder, or the project
folder in the editor. A missing override is reported as an error; the game does
not fall back to a default.

### Command line and settings

These game arguments go after `--`:

| Argument | Effect |
| --- | --- |
| `--no-bridge` | Do not launch a bridge this run. Mouse and keyboard play. |
| `--bridge` | Launch even in a headless run, where the supervisor is off by default. |
| `--bridge-variant=<auto, v2, v1, sim>` | Pick the bridge for this run. |
| `--bridge-path=<file>` | Use this executable for this run. |
| `--bridge-verbose` | Pass `--verbose` to the bridge for this run. |
| `--bridge-players=<1..6>` | Players SimBridge simulates when multiplayer is on (its `--players N`) for this run. Left out when the extra args hold `--intruder` or `--motion lost`. |

The debug overlay saves its choices to `user://bridge.cfg`: `autostart`,
`auto_restart`, `variant`, `mask_size`, `verbose`, `exe_path`, `sim_players`,
and `extra_args`. `extra_args` is appended to the bridge command line, for example
`--motion sweep` for SimBridge. Set `autostart` to false for a machine that is
only played with the mouse.

### Debug controls

Press F1 to open the debug overlay. The right-hand panel shows the bridge state
(running, starting, probing, stopping, stalled, crashed, external, stopped, or
disabled), the PID, uptime, restart count, the last error, packets per second,
and the last ten lines the bridge printed. While the overlay is open these keys
work, and the panel has a button for each:

| Key | Action |
| --- | --- |
| F3 | Start the bridge |
| F4 | Stop the bridge. It stays stopped until you start it. |
| F5 | Restart the bridge |
| F6 | Toggle auto-restart after a crash or stall |
| F7 | Cycle the variant: auto, v2, v1, sim. Restarts a running bridge. |
| F8 | Cycle the Kinect mask size: 64x53, 48x40, 32x27. Restarts a running v1 or v2 bridge. |
| F9 | Toggle the bridge's `--verbose` stats lines |
| F10 | Toggle launching at startup |
| F11 | Toggle multiplayer. A bridge the game launched restarts with or without `--multi`. |
| Shift+F11 | Cycle the join mode: raise_hand, stand_still, either |

`addons/utfpr_kinect/docs/MULTIPLAYER.md` covers the multiplayer settings.

### Running a bridge yourself

You can still start a bridge from a terminal, for example to try SimBridge
motions. Start it before the game, or at any time while the game's bridge is
stopped with F4. When the game finds datagrams already arriving at startup, it
adopts that bridge and leaves it alone. It launches its own only after the
adopted bridge has been silent for 3 s.

## Run SimBridge during development

`SimBridge` has no Kinect dependency. It synthesises a seated skeleton and sends
it over the real protocol, so adapter switching, device compensation, and the
gesture detectors all get exercised with no sensor present.

The quickest route is to let the game run it: pass `-- --bridge-variant=sim`,
or press F7 in the overlay until the variant reads `sim`. To run it yourself
with a specific motion, start it before the game:

```
dotnet run --project addons/utfpr_kinect/bridge/SimBridge
```

That announces a Kinect v2 and holds the hand almost still. To drive a specific
detector, pick a motion:

```
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --motion swipe
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --motion dwell
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --motion sweep
```

To test the v1 code path, including the heavier default jitter:

```
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --dev kinect_v1 --motion dwell
```

To reproduce a player who can move a hand 10 cm:

```
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --reach 0.10 --motion dwell
```

Press Ctrl+C to stop. The bridge sends `bye`, and the game drops to the
mouse and keyboard adapter at once rather than waiting out the 2 s timeout.

Run `dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --help` for every flag.

### Motions

| `--motion` | What the hand does | What it exercises |
| --- | --- | --- |
| `idle` | Drifts a few millimetres | Nothing should fire |
| `sweep` | Crosses the full reach over 20 s | Aim and rotation |
| `dwell` | Moves to a point, holds 3 s, moves on | `UTFKctDwellDetector` |
| `swipe` | Rests, dashes in 0.3 s, returns over 4 s | `UTFKctSwipeDetector`, both directions |
| `lost` | 4 s tracked, then 3 s untracked | `player_lost` and recovery |

Only `swipe` is fast enough to cross the default swipe threshold. The others
stay under it on purpose, so one detector can be tested at a time.

### Flags worth knowing

- `--dev kinect_v1|kinect_v2|sim` picks which generation the bridge announces,
  with that generation's real field of view, depth resolution, and minimum
  distance. The game selects its adapter from this and nothing else.
- `--noise <metres>` sets the per-axis jitter. The default is 0.012 for
  `kinect_v1` and 0.004 otherwise, because v1 skeletal data really is noisier.
- `--reach <metres>` sets how far the simulated hand travels from centre.
- `--intruder` adds a passer-by standing closer to the sensor than the player,
  for 6 s out of every 15. Use it to confirm the body lock holds.
- `--duration <s>` stops after a fixed time through the same shutdown path
  Ctrl+C uses. Scripts use this; people do not need it.
- `--verbose`, `--parent-pid <n>`, and `--stdin-control` work on all three
  bridges. The game passes them when it launches a bridge. `--verbose` prints
  one stats line per second, which is also useful by hand.
- `--multi` works on all three bridges. After each `body` packet the bridge
  also sends one `mbody` packet per tracked body, or a single `n=0` marker
  when nobody is tracked. Without it the packet stream is the same as before.
  `addons/utfpr_kinect/docs/PROTOCOL.md` describes the packet.
- `--players <n>` (SimBridge only, 1 to 6) replaces the single simulated
  player with a scripted roster, described next. Without it SimBridge behaves
  exactly as before. It cannot be combined with `--intruder` or
  `--motion lost`, because the script decides who is visible.

### The `--players` script

```
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --multi --players 4
```

Every simulated player starts visible with `bid` equal to its index plus one,
so player 0 is bid 1. Player `k` stands with its hip at
`x = (k - (N - 1) / 2) * 0.45` m and `z = 2.1 + 0.3 * (k % 2)` m, so
neighbours alternate between a front row and a back row. Each player's hands
follow `--motion` with a 2.3 s phase offset per player. The body lock picks the
closest player, which is player 0.

The script repeats every 16 s. Phase is seconds since the bridge started,
modulo 16; the first frame goes out at about 0.03 s.

| Phase (s) | Who | What happens | Needs |
| --- | --- | --- | --- |
| 1.0 to 2.5 | everyone | Active hand (`--hand`, right by default) held straight above the head, hand y about 0.25 m over head y. The join gesture, so every player takes a seat under the default `raise_hand` join mode. Player 3, who rejoins at 10.5 s, gets its seat back at the next cycle's raise. | 1 player |
| 3.0 to 6.0 | players 0 and 1 | Walk across and swap places, passing each other at 4.5 s. Player 0 walks the front row. Both keep their bids. | 2 players |
| 6.5 to 7.5 | player 2 | Fully occluded: absent from every packet for 1.0 s. It returns at 7.5 s under a new bid, 5 cm from its old spot, and eases back home by 9.5 s. | 3 players |
| 8.0 to 10.5 | player 3 | Leaves for 2.5 s, then rejoins at its home spot under a new bid. | 4 players |
| 11.0 to 14.0 | players 0 and 1 | Walk back to their own places, passing at 12.5 s, bids kept. | 2 players |
| 14.0 to 16.0 | everyone | Stand still. | |

Players 4 and 5 only stand and move their hands. New bids come from one
counter that starts at `N + 1`, so in the first cycle with 4 or more players
player 2 returns as bid `N + 1` and player 3 as bid `N + 2`. Every later
occlusion or exit takes the next number. `hello.bodies` announces `N`.

`addons/utfpr_kinect/bridge/Tests/MultiBodyWire` checks the packet builder, and with `--capture`
it runs SimBridge and checks this script on the real UDP stream:

```
dotnet run --project addons/utfpr_kinect/bridge/Tests/MultiBodyWire -c Release
dotnet run --project addons/utfpr_kinect/bridge/Tests/MultiBodyWire -c Release -- --capture <path to SimBridge.exe> --players 4 --seconds 12
```

The capture binds a free loopback port, never 27015, so it can run beside the
game.

## Build the two sensor bridges

Each project checks for its SDK before it compiles anything and fails with a
readable message when the SDK is missing.

### Kinect v1

Install Kinect for Windows SDK 1.8 from the Microsoft Download Center, search
for "Kinect for Windows SDK 1.8". The installer sets `KINECTSDK10_DIR`, normally
`C:\Program Files\Microsoft SDKs\Kinect\v1.8\`. The project reads that variable
to find `Assemblies\Microsoft.Kinect.dll`.

```
dotnet build addons/utfpr_kinect/bridge/KinectV1Bridge -c Release
```

The bridge enables `SkeletonTrackingMode.Seated` and smoothing tuned for a
player who moves slowly and not very far. Add `--near` for a Kinect for Windows
sensor to work from about 0.4 m instead of 0.8 m. An Xbox 360 sensor cannot do
near mode and the bridge says so instead of throwing.

The v1 bridge reads skeleton and 640x480 depth frames together through the SDK
1.8 `AllFramesReady` event. The low three bits of each depth pixel hold the
player index, which is the skeleton array slot plus one. From that pair the
bridge sends the same silhouette packets as the v2 bridge for the locked
player, with the same `--mask-size` choices, timestamp, and body id. It also
refines fully tracked hand joints from that player's nearby depth pixels
through the SDK `CoordinateMapper`, with the same bounds as v2, and keeps the
smoothed SDK joint whenever the depth data is sparse or disagrees. Body ids are
small counters, as on v2, rather than raw SDK tracking ids.

With `--multi` the v1 bridge sends an `mbody` packet for each fully tracked
skeleton, at most two. SDK 1.8 reports other people only as position-only
skeletons without joints, and those are not sent. `hello.bodies` is 2.

Without the SDK installed you can still compile the project against a copy of
the 1.8 `Microsoft.Kinect.dll`. Put it under `<dir>\Assemblies\` and pass
`-p:KINECTSDK10_DIR=<dir>\`. Running the bridge still needs the SDK 1.8
runtime.

### Kinect v2

Install Kinect for Windows SDK 2.0 from the Microsoft Download Center, search
for "Kinect for Windows SDK 2.0". The installer sets `KINECTSDK20_DIR`, normally
`C:\Program Files\Microsoft SDKs\Kinect\v2.0_1409\`. The project reads that
variable to find `Assemblies\Microsoft.Kinect.dll`. The sensor needs a USB 3.0
port and the KinectMonitor service.

```
dotnet build addons/utfpr_kinect/bridge/KinectV2Bridge -c Release
```

The v2 bridge reads synchronized body, BodyIndex, and depth frames through a
`MultiSourceFrameReader`. It sends a BodyIndex silhouette for the locked player and uses nearby depth pixels from
that player's body slot to refine fully tracked hand joints. Sparse or
inconsistent depth data leaves the SDK hand joint unchanged. Silhouette packets
include their width and height and use the same timestamp as the paired body
packet.

With `--multi` the v2 bridge sends an `mbody` packet for each of up to six
tracked bodies, with the same joint mapping and hand refinement as the body
packet. `hello.bodies` is 6. Silhouettes stay on the locked body only.

On either Kinect bridge, use `--mask-size 48x40` or `--mask-size 32x27` when
lower mask bandwidth is preferable to silhouette detail. The default is `64x53`. Every choice fits the
protocol's 1,200-byte UDP packet limit.

## Install one SDK at a time

Do not keep the v1.8 and v2.0 runtimes installed together on a machine you are
about to run a bridge on. The two runtimes ship different USB drivers and
different background services, and with both present the sensor can enumerate
against the wrong one. The symptom is a sensor that Device Manager shows as
healthy while the SDK reports nothing connected.

The design already removes any reason to have both. Each bridge is a separate
process linking one SDK, and the game picks its adapter from the `dev` field in
`hello`, so it never probes for a sensor itself. `addons/utfpr_kinect/docs/PROTOCOL.md` covers this
under Transport.

Only one bridge runs at a time in any case. They all send to the same port, and
the game follows whichever `hello` arrived last.

## Why both sensor bridges target net48

Kinect for Windows SDK 1.8 shipped in 2013 and SDK 2.0 in 2014. Both
`Microsoft.Kinect.dll` assemblies target .NET Framework, 4.0 and 4.5
respectively, and both are managed wrappers over native runtimes. Microsoft
discontinued the product in 2015 and never ported either one, so .NET Core and
.NET 5+ cannot host them. This is not an old target that could be raised; it is
the only target that works.

`net48` is the last .NET Framework release. It loads a 4.0 or 4.5 assembly
without a binding redirect and ships with every Windows 10 and 11 install, so
neither bridge deploys a runtime alongside itself.

The platform targets are not interchangeable. `KinectV1Bridge` is x86, the
better-travelled path for the 1.8 runtime. `KinectV2Bridge` is x64 because the
v2 driver and service are 64-bit only and a 32-bit client cannot open the
sensor.

`SimBridge` targets `net7.0` because it links no Kinect assembly and must build
anywhere.

All three pin `<LangVersion>7.3</LangVersion>`. That is the version a net48
project gets by default, so building `SimBridge` also catches a modern C#
feature creeping into `Shared/BridgeCore.cs` on machines without the SDKs.

## What is verified and what is not

`SimBridge` is built, run, and checked against `addons/utfpr_kinect/docs/PROTOCOL.md` on this
machine. Packets were captured off the wire by a UDP listener and validated
field by field.

Supervision was checked with SimBridge only: launch, a `taskkill /F` restart,
clean stop over stdin, a hard kill of the game, and adoption of a bridge started
by hand. `tests/smoke_bridge_supervisor.gd` repeats the first three. The
supervisor flags were added to the two sensor bridges on a machine without the
Kinect SDKs, so their builds with those flags still need confirming on a machine
that has them.

The `--multi` stream and the `--players` script are checked on the wire by
`Tests/MultiBodyWire` with SimBridge. The v1 and v2 `--multi` code compiles but
has not run against a sensor, so real multi-person tracking, including how
often SDK tracking ids change during an occlusion, is unverified.

Both sensor bridges compile in Release mode against the installed Kinect SDK
assemblies on this development machine. The v2 project reads the SDK's
`Assemblies\Microsoft.Kinect.dll` path. A connected Kinect v1 or v2 sensor has
not yet been used to verify live streaming, tracking quality, or physical comfort.

Hardware checks still needed:

- Whether v1 seated mode leaves `Spine` and `HipCenter` untracked as expected.
  `KinectV1Bridge` estimates both from the shoulders and marks them inferred,
  because the game needs `head`, `torso`, and one hand at state 1 or better to
  call the player tracked. If seated mode does track them, the estimate never
  runs and the real values pass through.
- The smoothing values in `SeatedSmoothing()`, against a real player with a
  small range of movement. The jitter radius is 2 cm, chosen to sit below the
  smallest gesture a 10 cm-reach player can make. Only a person can confirm
  that.
- Whether SDK 1.8 fills the depth player index in seated mode, so v1
  silhouettes and hand refinement work for a seated player, and whether the
  refined v1 hand feels steadier than the smoothed SDK joint alone.
- Unplugging the sensor mid-session, and starting with no sensor attached. Both
  paths are written to exit with `bye` and a stderr message. Neither has run.
- Which body the lock picks when several people are visible, on real skeleton
  data rather than synthetic candidates.
