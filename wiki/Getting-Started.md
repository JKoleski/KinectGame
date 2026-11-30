[Português](Primeiros-Passos)

This page gets the game running from a fresh clone, with or without a Kinect.

## What you need

- Godot 4.7.2 or newer. The game is GDScript only, so the standard build
  works. You do not need the .NET build of Godot.
- For a sensor: Windows, .NET Framework 4.8, and the Kinect for Windows
  Runtime that matches your sensor. That is 1.8 for a Kinect for Xbox 360 (v1)
  and 2.0 for a Kinect for Xbox One (v2).
- For SimBridge from source: the .NET SDK, version 7 or newer. The prebuilt
  SimBridge needs only the .NET 7 runtime or newer.

You need a Kinect SDK only to rebuild a sensor bridge. The module ships
Release builds of all three bridges in `addons/utfpr_kinect/bridge/prebuilt/`.

## Clone with the submodule

The Kinect code is the `addons/utfpr_kinect/` submodule. Its `.gitmodules` url
is the relative path `../utfpr_kinect`, which GitHub resolves to
[lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect).

```bash
git clone --recurse-submodules https://github.com/lucthesloth/KinectGame.git
```

If you cloned without `--recurse-submodules`, run this inside the clone:

```bash
git submodule update --init
```

Without the submodule, `addons/utfpr_kinect/` is empty and Godot cannot load
the `UTFKctAccessibilityManager` and `UTFKctInputManager` autoloads.

## Open and run

Open the folder in the Godot editor and press Play, or run it from a terminal:

```bash
godot --path .
```

To check that the project imports with no script errors:

```bash
godot --headless --path . --quit
```

## First run: calibration

The first run opens calibration, then the hub. Later runs go straight to the
hub, where you pick a minigame.

Calibration has four numbered steps:

1. Reach left with your left hand, as far as is comfortable.
2. Reach right with your right hand.
3. Raise both hands.
4. Lower both hands.

Each edge is read from the hand it names, so the two hands never get mixed
up. If one hand never shows up, the other fills in after a few seconds. After
you hold still at one edge, the next step waits until you move that step's
hand toward the new edge, so a hand left at the old edge cannot record the
next limit.

Press `Space` or `Enter` to skip calibration and keep the current settings.
Skipping saves those settings, so a mouse player sees calibration once.
Press `F2` at any time to calibrate again.

## Play with a Kinect

Connect the sensor and start the game. The game starts the bridge process
itself, reads its output, and restarts it if it stops. The default bridge
variant is `auto`: it tries the v2 bridge first, and when that exits without
sending anything, the next attempt uses the v1 bridge.

When the sensor sees you, the mouse cursor hides. Move the mouse a good
distance or click to take control back.

## Play with the mouse

With no Kinect, the mouse and keyboard adapter takes over. Hold the left
button and drag across a target to cut it. Hold the cursor still on a button
to press it, or click it.

On a machine that only ever uses the mouse, skip the bridge launch:

```bash
godot --path . -- --no-bridge
```

To make that permanent, set `autostart` to false in `user://bridge.cfg`.

## Test without a sensor

SimBridge sends a synthetic seated skeleton over the real protocol. Let the
game launch it:

```bash
godot --path . -- --bridge-variant=sim
```

Or start it yourself before the game. The game adopts a bridge that is already
sending.

```bash
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --dev kinect_v1 --reach 0.10
```

`--dev kinect_v1` announces a Kinect v1, with its heavier jitter. `--reach
0.10` simulates a player who can move a hand about ten centimeters. Other
useful flags are `--motion swipe`, `--motion dwell` and `--motion sweep`.
Press `Ctrl+C` to stop it, and the game drops back to the mouse at once.

For every flag, run:

```bash
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --help
```

## Debug keys

`F1` opens the input debug overlay. It shows the active adapter, whether the
Kinect or the mouse is in control, the cursor position and the live
calibration span. While it is open, `F3` to `F11` start, stop and configure the
bridge. The [utfpr_kinect wiki](https://github.com/lucthesloth/utfpr_kinect/wiki)
lists each key.

## Next

- [How to Play](How-to-Play)
- [Accessibility and Settings](Accessibility-and-Settings)
- [Troubleshooting](Troubleshooting)
