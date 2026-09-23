# City Power — asset log

The world uses six Kenney low-poly model packs. The interface uses Kenney's
Cursor Pack 1.1 and UI Pack 2.0, with project SVG symbols for renewable-energy
concepts and progress states that those packs do not supply.

Runtime code no longer references the generated Aseprite sprites. Their source
files remain in `assets/sprites/` for reference.

## Interface assets

Downloaded from the official Kenney pages on 2026-09-22. Both packs use CC0.
The complete downloads and original licenses are under `assets/kenney/`, which
Godot excludes through the existing `.gdignore`.

| Pack | Source | Runtime files |
| --- | --- | --- |
| Cursor Pack 1.1 | https://kenney.nl/assets/cursor-pack | `assets/ui/kenney/hand_open.svg` |
| UI Pack 2.0 | https://kenney.nl/assets/ui-pack | `assets/ui/kenney/panel.svg`, `star.svg`, `star_outline.svg` |

The runtime hand comes from `Vector/Outline/hand_open.svg`. Its SVG viewport
is 128 by 128 with a 32 by 32 viewBox, so Godot imports it at the display size.
The original paths are unchanged. A separate 32-pixel aim mark identifies the
centre used for target selection. The mark has a white rim, dark centre, and
yellow dot. The hand retains its white fill and black outline.

The cursor's tracking hint uses panel geometry from
`Vector/Grey/button_rectangle_flat.svg`. Its grey fill changes from `#DADCE7`
to `#F7FAFB`, and its outer border changes from `#989AAF` to `#172D3B`.
The instruction panel now uses a dark Godot `StyleBoxFlat` so its text stays
legible over the 3D story scenes.
Stars come from `Vector/Yellow/star.svg` and `star_outline.svg`. The empty star
uses the original outer and inner contours with an even-odd fill rule, removing
the source artwork's solid interior. Its viewport is 128 by 120 with a 64 by 60
viewBox. A filled star and a hollow star remain different shapes, and the
completion screen retains its written star count.
Energy Slice uses the same Kenney filled star as each life icon. Its six flying
energy targets are 3D Kenney props selected in
`minigames/energy_slice/energy_slice_visuals.gd`: industrial tanks for oil and
gas, a Nature Kit rock for coal, an industrial water tower for water, a windmill
for wind, and a solar panel for solar. Rings and written labels distinguish the
two target classes while they move. The props come from the existing
[City Kit (Industrial)](https://kenney.nl/assets/city-kit-industrial) and
[Nature Kit](https://kenney.nl/assets/nature-kit) downloads, both CC0. The menu
city preview also reuses the existing suburban and commercial Kenney buildings.

`assets/ui/kenney/LICENSE-cursor.txt` and `LICENSE-ui.txt` accompany the runtime
copies. Kenney does not require attribution, but this log records the source.

## Audio

The game has sound effects for every cue and speaks every instruction. There
are no music files and no code calls `AudioManager.play_music`.

### Sound effects

`AudioManager` resolves semantic ids against `assets/audio/sfx/`, so each file
name is the id callers use. Eleven ids are referenced by code and all eleven
have files.

| File | Plays when | Source | Licence |
| --- | --- | --- | --- |
| `confirm.ogg` | A dwell completes (selection confirmed) | Kenney UI Pack 2.0, `Sounds/tap-a.ogg`, copied from `assets/kenney/ui-pack/` | CC0 |
| `lights_off.ogg` | The smart-lighting switch turns the lamps off | Kenney UI Pack 2.0, `Sounds/switch-a.ogg`, copied from `assets/kenney/ui-pack/` | CC0 |
| `minigame_success.wav` | An activity finishes | procedural via `tools/build_audio.py` | project-owned |
| `debris_cleared.wav` | One log leaves the hydro tailrace | procedural via `tools/build_audio.py` | project-owned |
| `water_flowing.wav` | The river starts through the turbine | procedural via `tools/build_audio.py` | project-owned |
| `cloud_cleared.wav` | A cloud is swept off the panel | procedural via `tools/build_audio.py` | project-owned |
| `solar_aligned.wav` | The panel locks onto the sun | procedural via `tools/build_audio.py` | project-owned |
| `wind_aligned.wav` | The rotor catches the wind | procedural via `tools/build_audio.py` | project-owned |
| `branch_cleared.wav` | The branch leaves the turbine blades | procedural via `tools/build_audio.py` | project-owned |
| `battery_charging.wav` | Surplus power goes into the battery | procedural via `tools/build_audio.py` | project-owned |
| `battery_discharging.wav` | The battery hands power back | procedural via `tools/build_audio.py` | project-owned |

`tools/build_audio.py` generates the nine WAVs with the Python standard
library only (44100 Hz, 16-bit, mono, fixed seeds). Rebuild with
`python tools/build_audio.py`; a rebuild is byte-identical. Every sound uses a
soft raised-cosine attack and release and peaks near 0.45, because a click or
a pop is worse than no sound at all for players who startle easily.

**`water_flowing.wav` is loop-ready content played one-shot.** Its last 0.12 s
are crossfaded into its first 0.12 s, so the wrap point is sample-continuous
and the file loops with no seam. The import leaves `edit/loop_mode` on its
default (detect from WAV, no loop metadata), which is deliberate:
`AudioManager.play_sfx` has no stop path, a looping stream never emits
`finished`, so an import-time loop would pin one of the six SFX voices forever
and double the river on a second visit. If an ambient loop with a stop path is
ever built, setting `edit/loop_mode=2` (Forward) in the `.import` file is the
whole change, and `tests/test_audio.gd` will fail until it is made
deliberately.

### Narration

There are no narration recordings yet. When a narration id has no file,
`AudioManager` speaks the sentence in `data/narration_texts.gd` through the
system's text-to-speech voice, so the game talks out of the box on Windows,
macOS and most desktop Linux. Where no TTS exists (headless, or a machine with
no voice) the queue treats the line as said and moves on; nothing stalls.

To replace the synthesized voice, drop a recording at
`assets/audio/narration/<id>.ogg` (or `.wav`, `.mp3`), named after the id
exactly, for example `assets/audio/narration/instruction_solar_clouds.ogg`.
Recordings always win over TTS and need no code change. The words the TTS
voice reads are in `data/narration_texts.gd`; `tests/test_audio.gd` fails if
they drift from the `.tres` instruction/completion texts, the scene prompt
texts or the calibration prompts.

### Semantic symbols and progress

`tools/build_ui_vectors.py` generates the project-owned SVG files below.
These are geometric diagrams, not Kenney artwork. Rebuild them with
`python tools/build_ui_vectors.py`. No image library or Aseprite is required.

| Folder | Purpose |
| --- | --- |
| `assets/ui/symbols/icon_*.svg` | Solar panel, wind turbine, water drop, battery, and city instruction badges |
| `assets/ui/symbols/energy_bolt_*.svg` | Solid bolt for available power, dash for an empty slot |
| `assets/ui/symbols/battery_*.svg` | Zero through four filled battery blocks |
| `assets/ui/symbols/sun.svg`, `arrow_wind.svg` | Direction and weather cues in the 3D activities |
| `assets/ui/symbols/aim.svg` | Exact cursor centre |
| `assets/ui/dwell/dwell_ring_00..20.svg` | Progress-driven ring with a moving knob |

The dwell rule remains `frame = round(progress * 20)`, clamped to 0 through 20.
It follows progress decay and never runs on a separate animation clock.

The energy meter has a dark backing so its words and pips remain readable over
terrain and sky. UI texture filtering is linear for these vector assets.
Battery billboards also use linear filtering. The 3D models are unchanged.

## The gotcha that will bite the next person

**Kenney GLBs reference their texture atlas externally.** Each pack folder holds
its own `Textures/colormap.png` at exactly that relative path, and every `.glb`
in the folder points at it. Move a `.glb` away from its sibling `Textures/`
folder and Godot re-imports it untextured — no error, no warning, just a white
model. Keep pack folders intact:

```
assets/models/<pack>/
  thing-a.glb
  thing-b.glb
  Textures/colormap.png      <- do not move, do not rename, do not share
```

The Nature Kit is the exception: it has no colormap and its models carry vertex
colours instead. A Nature Kit model with no texture is correct, not broken.

`assets/kenney/` holds the raw downloaded packs and their `License.txt` files. It
carries a `.gdignore` so Godot never walks it. **Do not remove that file** — the
raw packs contain FBX, OBJ and preview PNGs that would otherwise all be imported.

## The packs

All six model packs are Creative Commons Zero (CC0 1.0 Universal), from https://kenney.nl.
Credit is appreciated but not required. Licence text is in each pack's
`License.txt` under `assets/kenney/`.

| Pack | Version | Source | Local folder |
| --- | --- | --- | --- |
| City Kit Industrial | 2.0 | https://kenney.nl/assets/city-kit-industrial | `assets/models/industrial/` |
| City Kit Commercial | 2.1 | https://kenney.nl/assets/city-kit-commercial | `assets/models/commercial/` |
| City Kit Suburban | 2.0 | https://kenney.nl/assets/city-kit-suburban | `assets/models/suburban/` |
| City Kit Roads | 2.1 | https://kenney.nl/assets/city-kit-roads | `assets/models/roads/` |
| Nature Kit | 2.1 | https://kenney.nl/assets/nature-kit | `assets/models/nature/` |
| Car Kit | 3.1 | https://kenney.nl/assets/car-kit | `assets/models/vehicles/` |

## Scale

One Kenney city-kit unit is one road tile. A commercial building is about
0.9 x 1.3 x 0.9 units at import scale, a windmill 1.8 tall, a shipping container
3.0 long. `scenes/city.tscn` scales props by 1.4 to 2.8 so a building stands
about 3 units tall, and the camera sits 15 units back at a 27 degree downward
pitch with a 50 degree field of view.

Those camera numbers are fixed for the life of the scene. Targets are picked in
screen space against a pixel radius (see the 3D revision in `CONTRACTS.md`), so a
camera that changed its distance or pitch between sites would silently change how
much precision the game demands. `CityController.camera_back_offset()` is the one
vector the camera keeps from whatever it is looking at.

## What each model is used for

### Solar farm

| Model | Use |
| --- | --- |
| `industrial/solar-panel-landscape-group.glb` | The array. Nine groups in a 3x3 grid on a concrete apron. |
| `industrial/building-c.glb` | Inverter house at the edge of the array. |

`RotatableTarget` drives `rotation_degrees.y` on a panel group. Yaw only — the
panels turn to follow the sun about the vertical axis and no activity asks for a
second axis.

**Tilt the array, or half of it goes blank.** Kenney's panel is flat, and its
blue cells sit in a recess behind a raised silver rim. Laid flat, panels beyond
about eight units are seen edge-on enough that the rim hides the cells and they
render as plain white slabs, while the near ones stay blue — an odd-looking band
across the farm. `ModelRow.pitch_degrees = 20` tips the faces toward the camera
and every panel reads. Chased this through LOD, mipmaps, texture filtering and
specular first; it is none of those, it is the model's own geometry.

### Wind farm

| Model | Use |
| --- | --- |
| `industrial/windmill.glb` | Three turbines at scales 2.2 to 2.7. |

`windmill.glb` exposes its rotor as a child `MeshInstance3D` named `blades`, so
no model surgery is needed. The node path inside an instanced windmill is
`<instance>/windmill/blades`, and `TurbineAnimation` spins it about **X** (the
sail is thin along X, so X is the shaft). Speed follows
`EnergyProducer.output()`, and reduced motion stops it dead.

### Battery station

| Model | Use |
| --- | --- |
| `industrial/shipping-container-a/b/c.glb` | Two ranks of six, the battery banks. |
| `industrial/detail-tank.glb`, `detail-tank-large.glb` | Cooling plant beside the yard. |
| `industrial/building-c.glb` | Control house. |

Containers are not a substitution or a compromise. Grid-scale storage genuinely
is rows of shipping containers packed with cells, so this is the accurate answer
as well as the available one.

**They are all one model, and there is a battery drawn over them.** Three
colours of container mixed at random read as a container yard, because the
colour variation carries no meaning and the eye spends its attention on it.
Accuracy is worth nothing if the audience cannot tell what they are looking at,
so the yard is twelve identical containers and a `BatteryGauge` billboard above
it showing the charge as a count of blocks. The block count, not a colour and
not a number, is what makes the charge readable without colour vision.

### Hydro plant

| Model | Use |
| --- | --- |
| `industrial/building-e.glb` | Powerhouse at the toe of the dam. |
| `industrial/water-tower.glb` | Water tower on the opposite apron. |
| `industrial/detail-tank.glb` | Plant detail. |
| `nature/cliff_block_rock.glb`, `cliff_blockSlope_rock.glb` | Gorge walls either side of the river. |
| `nature/log.glb`, `log_large.glb`, `campfire_logs.glb` | The blockage in the tailrace. |

The dam is given depth by four buttress ribs standing proud of the downstream
face, a crest that oversails it and a toe wall at the base, and the three
spillway sheets carry `FlowingWater` so the water visibly falls. A pale box with
three flat rectangles on it read as a white wall near water and nothing more.

**Deviation from the planned mapping.** The site was specced as
`cliff_waterfall_rock` + `cliff_waterfallTop_rock` + `cliff_block_rock`. Those
tiles were tried at several scales and arrangements and they never read as a dam:
from the game's fixed camera they are featureless brown boxes, and the waterfall
tiles show no visible water at all from the front. What shipped instead is a
**concrete dam built from primitives** — one box for the wall, one for the crest,
three pale boxes for the spillway sheets — with the Nature Kit cliff blocks
demoted to the gorge walls, which is a job they do well. This is the
"procedural primitive rather than block" fallback from `ARCHITECTURE.md`.

The logs are the debris. They are natural, harmless and slightly comic. Nothing
in this game is an enemy and the art must not let anyone think otherwise.

### Smart city and the city block

| Model | Use |
| --- | --- |
| `roads/road-straight.glb` | One road running the length of the map, 64 tiles. |
| `roads/light-square.glb` | Ten street lights, five each side, and nine in the smart-lighting activity through `scenes/minigames/street_lamp.tscn`. |
| `industrial/building-c.glb` | Three large control cabinets, one per lighting district. |
| `commercial/building-a/b/c/d/f/h.glb` | Tower, offices, shops, school, apartments, library. |
| `suburban/building-type-a/b/d.glb` | Three houses on the south side. |
| `vehicles/sedan.glb` | Two cars on the road. |
| `vehicles/van.glb` | The electric bus. |

The cabinets reuse the existing Kenney industrial model. Only the current
district's cabinet pulses. Its nearby lamps turn off as the player reaches it;
all three districts light again when night automation takes over.

**Substitution: the van stands in for the electric bus.** Kenney's Car Kit has no
bus. `vehicles/van.glb` is used as an electric city shuttle, wearing the
`BusCharger` `CityBuilding` so it lights up with the rest of the block. If a bus
model turns up later this is a one-line change in `scenes/city.tscn`.

### Landscape

| Model | Use |
| --- | --- |
| `nature/tree_simple.glb`, `tree_pineDefaultA.glb` | Woods and verges between sites. |
| `nature/rock_largeA.glb`, `plant_bushSmall.glb`, `grass.glb` | Ground cover. |

`ModelRow` stamps these in jittered grids. Without them the ground between sites
is a bare green plane and the world reads as props floating on felt.

## Procedural pieces

Three things in the world are built in code, not imported.

| Thing | Where | Why |
| --- | --- | --- |
| Clouds | `world/procedural_cloud.gd` | No Kenney pack has a cloud, and the solar activities cannot do without one. Flattened spheres, merged, with an unlit white material. |
| Ground, water, dam, aprons | `scenes/city.tscn` sub-resources | Flat planes and boxes with `StandardMaterial3D`. Nothing in a kit covers a river or a hardstanding. |
| Building status marks | `world/city_building.gd` | A `BoxMesh` when powered, a `TorusMesh` when not. See below. |
| Waterwheel | `scenes/minigames/waterwheel.tscn` | No pack has a water turbine. Two rims, a hub and six paddles, shaft along X so `TurbineAnimation` drives it unchanged. Used by the hydro activity and by the hydro site in the city. |
| Moving water | `minigames/base/flowing_water.gd` | Spillway sheets and the river below the dam. It generates its own banded texture and scrolls the UVs, because scrolling a plain coloured material shows nothing and no pack ships water. |
| Street lamp head and pool | `scenes/minigames/street_lamp.tscn` | Kenney's `roads/light-square.glb` is a bare post. A sphere on the head and an `OmniLight3D` give it a lit state that is a shape appearing, not just a brightness. |

`ProceduralCloud` defaults to an **opaque** material. Translucent overlapping
spheres show a seam at every intersection; opaque ones merge into one soft mass.
Only drop the alpha when a minigame is deliberately fading a cloud out.

## Nothing depends on colour alone

This survived the move to 3D intact, and it is the part most likely to be
quietly broken by a later change.

**A lit building differs from a dark one by more than brightness.** Emission on
the window material carries the brightness half. A mark on the roof carries the
shape half: a **solid block** when the building has power, a **hollow ring** when
it does not. That is the 3D descendant of the 2D art's solid-versus-hollow
windows, and `tests/test_components.gd` asserts both halves change. The ring is
tilted 63 degrees to stand square to the camera, because lying flat it projects
to a filled ellipse from a 27-degree downward view and stops being a ring.

**Highlights never write to the shared pack material.** Every model in a Kenney
pack draws from one `colormap` material resource. Setting emission on it in place
lights up every building in the city at once. `Highlightable` duplicates the
material and installs the copy as a per-surface override — per *surface*, not
`material_override`, because the Nature Kit meshes carry several materials at
once and a single override would flatten rock, grass and water into one colour.
`Highlightable.own_surface_material()` is the one place that happens;
`CityBuilding` calls it too rather than repeating it.

**Battery level is a count of blocks**, zero through four, readable with no
colour vision at all. **Energy pips** keep one footprint and change the glyph
inside it: a hollow socket with a flat dash when off, a solid zigzag bolt when
on. **The dwell ring** carries a knob at the head of the arc, so the angle of the
knob states progress on its own. **A full star** is solid; an empty
one is a hollow outline.

**Day and night is not a tint alone.** `DayNightController` swings the sun's
pitch as well as its colour and energy, and the building marks change shape, so
night is readable with the colour removed entirely.

## Archived Aseprite interface

The following tables document the retained legacy files. Active scenes and
scripts now use the interface assets listed above. The 16-colour palette is
embedded in the `.aseprite` sources beside their PNG exports.

### Palette

| Name | Hex | Used for |
| --- | --- | --- |
| ink | `#0B0E14` | outlines, the unlit status ring |
| white | `#FFFFFF` | outer rim, clouds |
| slate | `#2A3140` | window wells, night sky |
| steel | `#5C6780` | posts, frames |
| grey | `#8A94A6` | off states, empty star |
| silver | `#D8DEE9` | metal, lamp heads |
| yellow | `#FFD531` | active energy, lit windows, cursor, the lit status block |
| amber | `#FF9E1B` | secondary energy, accent ring |
| ember | `#F25C26` | low charge |
| green | `#3DD16A` | full charge, complete state |
| pine | `#1F8A4C` | green shadow |
| sky | `#2FA8E0` | day sky, water |
| deep | `#1667A8` | river, arrow chevrons |
| cyan | `#7FE3F0` | focus halo |
| violet | `#B45CFF` | reserved |
| brown | `#8B5A2B` | riverbank |

The world's sky and ground materials use `sky` and a darker `pine`-ward green, so
the 3D world and the 2D HUD sit in the same palette.

Contrast does not come from the fill colour, it comes from the outline. Each
sprite carries a 5 to 6 px ink outline and a 3 px white rim outside that, so one
of the two always has strong contrast against whatever is behind it: 7.17:1
against the day sky, 13.03:1 against the night city, 19.32:1 against a blown-out
projector.

### Cursor and dwell

| File | Size | Notes |
| --- | --- | --- |
| `cursor/cursor_hand.png` | 128x128 | Yellow open hand, ink outline, white rim. Hotspot is the image centre `(64, 64)`. |
| `cursor/dwell_ring_frames/dwell_ring_00..20.png` | 256x256 | 0% to 100% in 5% steps. |
| `cursor/dwell_ring_sheet.png` | 1792x768 | 7 columns by 3 rows of 256x256. |
| `cursor/focus_halo.png` | 256x256 | Cyan corner brackets plus four inward arrows. |

Do not play the dwell ring as a timed animation. Drive it from progress:
`frame = round(progress * 20)`, clamped 0..20.

The cursor is never tinted. Its readability comes from the baked outline and rim,
and a `modulate` would destroy exactly that.

### Energy and status

| File | Size | Notes |
| --- | --- | --- |
| `status/energy_bolt_on.png` | 96x96 | Amber frame, yellow bolt. |
| `status/energy_bolt_off.png` | 96x96 | Grey hollow frame, flat dash. |
| `status/battery_empty/low/half/high/full.png` | 176x112 | 0 to 4 blocks. |
| `status/battery_sheet.png` | 880x112 | 5 cells, left to right empty to full. |
| `status/arrow_wind.png` | 320x160 | Points along +X at rotation 0. |
| `status/sun.png` | 256x256 | 8 rays. |
| `status/sun_dim.png` | 256x256 | 4 rays plus a cloud. |
| `status/energy_flow_frames/energy_flow_00..07.png` | 192x64 | Chevrons travelling right, 70 ms each. |
| `status/energy_flow_sheet.png` | 1536x64 | 8 columns of 192x64. |

`energy_flow` tiles horizontally with a 64 px period and loops seamlessly.

### UI

| File | Size | Notes |
| --- | --- | --- |
| `ui/panel_bg.png` | 384x256 | 9-slice instruction panel, patch margins 44 on all four sides. |
| `ui/icon_solar.png` | 128x128 | Tilted panel and a sun. |
| `ui/icon_wind.png` | 128x128 | Turbine, rotor offset 30 degrees from vertical. |
| `ui/icon_hydro.png` | 128x128 | Water drop over two waves. |
| `ui/icon_battery.png` | 128x128 | Battery with 3 charge bars. |
| `ui/icon_city.png` | 128x128 | Three buildings with lit windows. |
| `ui/star_filled.png` | 128x128 | Solid yellow star with sparkles. |
| `ui/star_empty.png` | 128x128 | Hollow grey star. |

Keep panel text and controls inside a 56 px inset from the panel edge, which
leaves a 272x144 content area at the source size. `panel_bg` is the only opaque
sprite in the set.

## Retired 2D world art

The generated world sprites were **moved, not deleted**, to
`assets/sprites/_unused_2d/`:

```
_unused_2d/sites/       solar panel, wind tower and blades, hydro dam,
                        water flow, battery station, street lights
_unused_2d/city/        four buildings lit and unlit, school, bus
_unused_2d/obstacles/   debris, clouds, turbine obstruction
```

Nothing points at them any more. All eight activity scenes are 3D and the whole
`_unused_2d` folder can go whenever someone wants the disk space back.

## Regenerating the 2D art

`assets/sprites/_aseprite_tools/art.lua` is the drawing library every sprite was
built with. It holds the palette, the shape primitives, the `finish()` function
that applies the ink outline and white rim, and the export helpers that write the
`.aseprite`, the frame PNGs and the sheet. Load it from an Aseprite script with
`dofile` and an absolute path.

## Adding a model

1. Put the `.glb` in `assets/models/<pack>/`, beside the pack's existing
   `Textures/` folder. Never in a folder of its own.
2. Let Godot import it, then check it in the viewport. A white model means the
   colormap is not where the GLB expects it.
3. Add a row to the table above naming the pack, the file and what it is for.
4. If no pack has what you need, build a primitive and add it to the procedural
   table. Missing art never blocks gameplay work.
