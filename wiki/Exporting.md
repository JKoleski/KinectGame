[Português](Exportar-o-Jogo)

## The preset

`export_presets.cfg` has one preset, "Windows Desktop":

- architecture x86_64
- output `./City Power.exe` in the project root
- game data embedded in the executable, so there is no separate `.pck`

`.gitignore` already ignores `*.exe` and `*.pck` in the project root.

## Export

1. Install the Godot export templates for your editor version through
   **Editor > Manage Export Templates**.
2. Open **Project > Export**.
3. Select "Windows Desktop" and export.

## Ship the bridges

Godot does not pack anything under `addons/utfpr_kinect/bridge/`, because that
folder has a `.gdignore`. Copy the bridges by hand. For each bridge you want to
ship, copy `addons/utfpr_kinect/bridge/prebuilt/<Name>/` to `bridge/<Name>/`
next to the executable:

```
City Power.exe
bridge/
  KinectV1Bridge/
  KinectV2Bridge/
  SimBridge/
```

An exported game looks for `bridge/<Name>/<Name>.exe` first, then
`bridge/<Name>.exe`, then `<Name>.exe` beside the game.

## Leave the module tests out

The preset's exclude filter is empty today, so the module's tests ship inside
the game. Add this to the preset's exclude filter to drop them:

```
addons/utfpr_kinect/tests/*
```

## What the player's machine needs

- For a Kinect v1: .NET Framework 4.8 and the Kinect for Windows Runtime 1.8.
- For a Kinect v2: .NET Framework 4.8 and the Kinect for Windows Runtime 2.0.
- For SimBridge: the .NET 7 runtime or newer.

The bridges do not include `Microsoft.Kinect.dll`. The Kinect runtime installs
it, and Microsoft lists only the runtime installer as redistributable. A
sensor bridge started without its runtime prints which runtime to install and
exits.

Keep only one Kinect runtime installed on a machine that runs a bridge. See
[Troubleshooting](Troubleshooting).

## Mouse-only machines

On a machine that will only be played with the mouse, set `autostart` to false
in `user://bridge.cfg`, or press `F10` in the `F1` overlay to stop launching
the bridge at startup.

The bridge folder layout, its flags and the rebuild steps are in the
[utfpr_kinect wiki](https://github.com/lucthesloth/utfpr_kinect/wiki).
