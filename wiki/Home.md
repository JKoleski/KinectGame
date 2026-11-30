[Português](Inicio)

Energy Slice is a set of six Kinect minigames about a cleaner city. You pick
one from the hub:

- [Energy Slice](How-to-Play#energy-slice): sweep your hands through flying
  oil, gas and coal, and leave water, wind and solar alone.
- [Sort it](Sort-It): move waste from a belt into the bin of the right colour.
- [Plant the city](Plant-the-City): share out trees and solar panels across a
  generated city.
- [Traffic conductor](Traffic-Conductor): switch the lights of a growing city
  and keep the traffic jam small.
- [EcoBot](How-to-Play#ecobot): sort recyclable items into the right bin across
  three city sectors.
- [Salvar e Descartar](How-to-Play#salvar-e-descartar): carry clean energy to its
  structure and discard the bad energy.

Every minigame plays on Kinect v1, Kinect v2 and the mouse. A closed hand,
which Kinect v2 and the mouse can report, is a shortcut and never a
requirement.

The game is built for players with intellectual disabilities, a limited range
of movement, seated play, or one working arm. One hand is enough, and
calibration turns whatever reach you have into the whole screen. With no
sensor attached, the mouse and keyboard run everything.

This wiki is the readable guide. The full English reference lives in the
repository's [docs folder](https://github.com/lucthesloth/KinectGame/tree/main/docs).

## Play and set up

- [Getting Started](Getting-Started): clone with the submodule, open the
  project, play with a Kinect, the mouse or SimBridge.
- [How to Play](How-to-Play): the hub, the shared panels, and the rules of
  Energy Slice, EcoBot and Salvar e Descartar.
- [Sort it](Sort-It), [Plant the city](Plant-the-City) and
  [Traffic conductor](Traffic-Conductor): the rules and difficulty levels of
  each game.
- [Accessibility and Settings](Accessibility-and-Settings): calibration and
  every settings tile.
- [Play Together](Play-Together): the lobby and shared rounds for up to six
  players.

## Work on the project

- [Architecture](Architecture): layers, scene flow, how to add a minigame,
  and how to use the game as a template.
- [Localization](Localization): how text is loaded and how to add a language.
- [Testing](Testing): the headless suites and their runners.
- [Exporting](Exporting): building a Windows executable and shipping the
  bridges.
- [Assets and Credits](Assets-and-Credits): where every model, icon and sound
  came from.
- [Troubleshooting](Troubleshooting): problems the docs already know about.

## Related

- Repository: [lucthesloth/KinectGame](https://github.com/lucthesloth/KinectGame)
- Kinect module: [lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect)
  and its [wiki](https://github.com/lucthesloth/utfpr_kinect/wiki), which
  covers the input API, the bridges, the wire protocol and multiplayer.

The Godot project and the exported executable are still named "City Power".
The `user://` save folder follows that name, so renaming the project would
reset saved settings.
