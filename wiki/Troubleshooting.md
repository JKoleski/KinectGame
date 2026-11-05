[Português](Problemas-Comuns)

These are problems the project docs already describe. For bridge and sensor
internals, see the
[utfpr_kinect wiki](https://github.com/lucthesloth/utfpr_kinect/wiki).

## The project fails to load its autoloads

`addons/utfpr_kinect/` is empty because the submodule was not fetched. Run
this inside the clone:

```bash
git submodule update --init
```

Next time, clone with `git clone --recurse-submodules`.

## The Kinect is plugged in, but the game uses the mouse

1. Press `F1`. The right-hand panel shows the bridge state, the last error and
   the last ten lines the bridge printed.
2. If the bridge says a runtime is missing, install the Kinect for Windows
   Runtime for your sensor: 1.8 for v1, 2.0 for v2.
3. If both runtimes are installed, remove one. With both present, Device
   Manager can show the sensor as healthy while the SDK reports nothing
   connected.

## The mouse cursor disappeared

While the Kinect sees your hands, the mouse is hidden and ignored. Move the
mouse a good distance or click to take control back.

## A hand is ignored when it is low

A hand below 10 percent of your calibrated height counts as resting. Raise it
past 16 percent and the cursor comes back. If your range changed, press `F2`
to calibrate again.

## SimBridge does not start

The prebuilt SimBridge needs the .NET 7 runtime or newer. `dotnet run
--project addons/utfpr_kinect/bridge/SimBridge` needs the .NET SDK.

## An exported game finds no Kinect

Godot does not export the bridges. Copy each
`addons/utfpr_kinect/bridge/prebuilt/<Name>/` folder to `bridge/<Name>/` next
to the executable. See [Exporting](Exporting).

## Saved settings are gone

The save folder follows the Godot project name, "City Power". Renaming the
project points `user://` at a new, empty folder.

## The game makes no sound for calibration

The prompts use text-to-speech when no recording exists. On a machine with no
voice installed, the game treats each line as said and moves on silently. Add
a recording in `assets/audio/narration/` to get a voice on every machine.

## Text shows a key instead of words

The key is missing from every locale file. The game logs it once and shows the
key itself. Add it to `locales/en.json` and the other files. See
[Localization](Localization).

## A model shows up untextured

The `.glb` was moved away from its pack's `Textures/colormap.png`. Put it back
in a folder next to that `Textures/` folder. Nature Kit models are the
exception: they have no texture by design.

## A "scene missing" notice appears

`SceneManager` could not find a scene file. The notice shows the path it
tried. Restore that file.

## The test runner says Godot was not found

Set `GODOT` to the Godot 4.7 console executable, or pass `-Godot` to
`tests/run_tests.ps1`. The runner exits 2 in this case.

## `test_bridge_integration.gd` fails

It needs SimBridge running before it starts. The runners skip it for that
reason.

## The lobby says "raise your hand" with `stand_still`

That is a known limit. The `stand_still` join mode seats a player who holds a
hand out in front, but the prompt does not say so yet.
