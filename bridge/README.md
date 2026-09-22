# Kinect bridges

Three console applications that read a sensor and stream normalized joints to
the game over loopback UDP. The game never links a Kinect SDK; each bridge links
only its own. The wire format is `docs/PROTOCOL.md`. Read that first.

| Project | Target | Needs | Builds on this machine |
| --- | --- | --- | --- |
| `SimBridge/` | `net7.0` | nothing | yes |
| `KinectV1Bridge/` | `net48`, x86 | Kinect for Windows SDK 1.8 | no, SDK absent |
| `KinectV2Bridge/` | `net48`, x64 | Kinect for Windows SDK 2.0 | no, SDK absent |

All three link one file, `Shared/BridgeCore.cs`. It holds the packet types, the
JSON writer, the eleven joint names, the UDP sender, and the body-lock rule. No
project has a private copy, so the wire format cannot drift between them.

## Run SimBridge during development

`SimBridge` has no Kinect dependency. It synthesises a seated skeleton and sends
it over the real protocol, so adapter switching, device compensation, and the
gesture detectors all get exercised with no sensor present.

Start the game first, then the bridge:

```
dotnet run --project bridge/SimBridge
```

That announces a Kinect v2 and holds the hand almost still. To drive a specific
detector, pick a motion:

```
dotnet run --project bridge/SimBridge -- --motion swipe
dotnet run --project bridge/SimBridge -- --motion dwell
dotnet run --project bridge/SimBridge -- --motion sweep
```

To test the v1 code path, including the heavier default jitter:

```
dotnet run --project bridge/SimBridge -- --dev kinect_v1 --motion dwell
```

To reproduce a player who can move a hand 10 cm:

```
dotnet run --project bridge/SimBridge -- --reach 0.10 --motion dwell
```

Press Ctrl+C to stop. The bridge sends `bye`, and the game drops to the
mouse and keyboard adapter at once rather than waiting out the 2 s timeout.

Run `dotnet run --project bridge/SimBridge -- --help` for every flag.

### Motions

| `--motion` | What the hand does | What it exercises |
| --- | --- | --- |
| `idle` | Drifts a few millimetres | Nothing should fire |
| `sweep` | Crosses the full reach over 20 s | Aim and rotation |
| `dwell` | Moves to a point, holds 3 s, moves on | `DwellDetector` |
| `swipe` | Rests, dashes in 0.3 s, returns over 4 s | `SwipeDetector`, both directions |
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

## Build the two sensor bridges

Each project checks for its SDK before it compiles anything and fails with a
readable message when the SDK is missing.

### Kinect v1

Install Kinect for Windows SDK 1.8 from the Microsoft Download Center, search
for "Kinect for Windows SDK 1.8". The installer sets `KINECTSDK10_DIR`, normally
`C:\Program Files\Microsoft SDKs\Kinect\v1.8\`. The project reads that variable
to find `Assemblies\Microsoft.Kinect.dll`.

```
dotnet build bridge/KinectV1Bridge -c Release
```

The bridge enables `SkeletonTrackingMode.Seated` and smoothing tuned for a
player who moves slowly and not very far. Add `--near` for a Kinect for Windows
sensor to work from about 0.4 m instead of 0.8 m. An Xbox 360 sensor cannot do
near mode and the bridge says so instead of throwing.

### Kinect v2

Install Kinect for Windows SDK 2.0 from the Microsoft Download Center, search
for "Kinect for Windows SDK 2.0". The installer sets `KINECTSDK20_DIR`, normally
`C:\Program Files\Microsoft SDKs\Kinect\v2.0_1409\`. The project reads that
variable to find `Lib\net45\Microsoft.Kinect.dll`. The sensor needs a USB 3.0
port and the KinectMonitor service.

```
dotnet build bridge/KinectV2Bridge -c Release
```

## Install one SDK at a time

Do not keep the v1.8 and v2.0 runtimes installed together on a machine you are
about to run a bridge on. The two runtimes ship different USB drivers and
different background services, and with both present the sensor can enumerate
against the wrong one. The symptom is a sensor that Device Manager shows as
healthy while the SDK reports nothing connected.

The design already removes any reason to have both. Each bridge is a separate
process linking one SDK, and the game picks its adapter from the `dev` field in
`hello`, so it never probes for a sensor itself. `docs/PROTOCOL.md` covers this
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
project gets by default, so building `SimBridge` on any machine catches a modern
C# feature creeping into `Shared/BridgeCore.cs` where it would break the two
bridges nobody can compile without a sensor.

## What is verified and what is not

`SimBridge` is built, run, and checked against `docs/PROTOCOL.md` on this
machine. Packets were captured off the wire by a UDP listener and validated
field by field.

`KinectV1Bridge` and `KinectV2Bridge` are written but never compiled. Neither
SDK is installed here, and without the SDK assemblies there is nothing to
compile against. Both files were type-checked against a hand-written
reconstruction of each SDK's API, which catches typos and syntax errors in the
bridge sources but says nothing about whether the reconstruction matches the
real assemblies.

Check these first when an SDK is available:

- Every `Microsoft.Kinect` type, member, and event signature the two bridges
  use. A reconstructed API proves only internal consistency.
- Whether v1 seated mode leaves `Spine` and `HipCenter` untracked as expected.
  `KinectV1Bridge` estimates both from the shoulders and marks them inferred,
  because the game needs `head`, `torso`, and one hand at state 1 or better to
  call the player tracked. If seated mode does track them, the estimate never
  runs and the real values pass through.
- The smoothing values in `SeatedSmoothing()`, against a real player with a
  small range of movement. The jitter radius is 2 cm, chosen to sit below the
  smallest gesture a 10 cm-reach player can make. Only a person can confirm
  that.
- Unplugging the sensor mid-session, and starting with no sensor attached. Both
  paths are written to exit with `bye` and a stderr message. Neither has run.
- Which body the lock picks when several people are visible, on real skeleton
  data rather than synthetic candidates.
