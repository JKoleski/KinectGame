[Português](Arte-e-Som)

Every external asset has a line in
[docs/ASSETS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ASSETS.md)
naming the pack, the file and the license. This page is the summary.

## Kenney packs

All of these are CC0 1.0 Universal from [Kenney](https://kenney.nl). Credit is
appreciated but not required. Each pack's license text sits beside the copies
in the repository.

| Pack | Version | Used for |
| --- | --- | --- |
| [City Kit Industrial](https://kenney.nl/assets/city-kit-industrial) | 2.0 | the Classic (A) oil, gas, water, wind and solar targets |
| [Nature Kit](https://kenney.nl/assets/nature-kit) | 2.1 | the Classic (A) coal target |
| [Cursor Pack](https://kenney.nl/assets/cursor-pack) | 1.1 | the hand cursor |
| [UI Pack](https://kenney.nl/assets/ui-pack) | 2.0 | panels, life stars |
| [Game Icons](https://kenney.nl/assets/game-icons) | 1.0 | settings icons, the cross mark in Salvar e Descartar |
| [Board Game Icons](https://kenney.nl/assets/board-game-icons) | | settings icons |

## Targets

The Item style setting picks one of two model sets. Paths are under
`assets/models/`.

| Target | Classic (A) | Stylized (B) |
| --- | --- | --- |
| Oil | `industrial/detail-tank-large.glb` | `stylized/oil.glb`, a black ribbed drum |
| Gas | `industrial/detail-tank.glb` | `stylized/gas.glb`, a red-orange LPG bottle |
| Coal | `nature/rock_largeA.glb` | `stylized/coal.glb`, four faceted dark lumps |
| Water | `industrial/water-tower.glb` | `stylized/water.glb`, a smooth blue drop with a white highlight |
| Wind | `industrial/windmill-low.glb` | `stylized/wind.glb`, a white three-blade turbine with a spinning rotor |
| Solar | `industrial/solar-panel-landscape.glb` | `stylized/solar.glb`, a tilted blue panel on a short post |

Energy Slice loads only these six Kenney models. To use another one,
download the pack from its page and copy the model together with the pack's
`Textures/` folder.

## Made for this project

- The three leaf backgrounds in `assets/ui/backgrounds/` were supplied for
  this project.
- Project-made icons in `assets/ui/theme/icons/` include `globe.svg`,
  `comet.svg`, `tiles.svg`, `leaf.svg`, `robot.svg` and `wind_turbine.svg`.
  `data/ui_icons.gd` finds an icon by file name, and an icon the module ships,
  such as `seat.svg` or `wave.svg`, lives only in
  `addons/utfpr_kinect/ui/theme/icons/`.
- `tools/build_ui_vectors.py` generates the aim mark and the 21 frames of the
  dwell ring.
- `tools/build_sfx.py` builds the sound effects from their OpenGameArt.org
  sources.
- `tools/build_ui_theme.gd` generates the game theme,
  `assets/ui/theme/game_theme.tres`.
- `tools/build_models.py` generates the six Stylized (B) models in
  `assets/models/stylized/` with the Python standard library only. They fall
  under the project's MIT license. Each stays under 2,500 triangles, uses
  plain colors with no textures, and rebuilds byte for byte the same.

Rebuild them with:

```bash
python tools/build_ui_vectors.py
python tools/build_sfx.py
python tools/build_models.py
godot --headless --path . -s tools/build_ui_theme.gd
```

`python tools/build_models.py --check` verifies the model files without
writing them.

## EcoBot and Salvar e Descartar art

The owner's two groupmates supplied the art in `assets/ecobot/` and
`assets/salvar_e_descartar/`. The zips carry no source or license information.
The owner must confirm its origin and license before distribution.

## Sound

The game plays a looping track on each screen: Eye of the Storm by Joth and Summer Park by Scribe (CC0), and Drum Dirty Loop by Gega, Mysterious Calm by bart and Happy Land by Retimer of WrathGames Studio (CC BY 3.0). EcoBot reuses Plant the city's track, and Salvar e Descartar reuses Sort it's. It also plays 21 sound effects, all CC0 files from
[OpenGameArt.org](https://opengameart.org) by qubodup, artisticdude, Robin Lamb, rubberduck, themightyglider, looneybits, PWL and Kenney. docs/ASSETS.md
lists which file plays when and where each one came from.

`tools/build_sfx.py` gives every file a short fade in and a fade out and keeps
peaks at or below -6 dB, because a click or pop is worse than no sound for players
who startle easily.

There are no narration recordings yet. The calibration prompts and the spoken
lines of EcoBot and Salvar e Descartar use the system's text-to-speech voice. See
[Accessibility and Settings](Accessibility-and-Settings) to add recordings.

## Rules for working with the models

- Keep each pack folder intact. Kenney GLBs point at `Textures/colormap.png`
  by relative path. Move a `.glb` away from that folder and Godot imports it
  untextured, with no error.
- The Nature Kit has no colormap. Its models use vertex colors, so an
  untextured Nature Kit model is correct.
- Every model in a pack shares one `colormap` material. Tinting it in place
  changes every model in the pack. Tint a duplicate or use a per-surface
  override instead.
- `assets/kenney/` holds the pack licenses. It has a
  `.gdignore`, so Godot never imports it.
- The game fits every prop from either set so its longest side is 1, and
  centers it on its real bounding box, so it spins about its middle. That
  centering fixed the Kenney solar panel, which used to spin off-center.
- Every prop gets an outline glow, orange for fossil and blue for renewable.
  `minigames/energy_slice/shaders/model_outline.gdshader` draws it as an
  inverted hull: a copy of the mesh pushed out along averaged normals, so hard
  edges do not crack.
- In Stylized (B), the turbine's blades and hub are the child node `Rotor`,
  with its origin at the hub center. The game spins that node.
