# City Power

A Kinect game where hand movement keeps a small city's renewable energy running.
Water gets blocked, panels point the wrong way, clouds roll in, and a branch
jams a turbine. You restore generation, store solar power, and stop daylight
lighting waste. The story connects [clean energy (UN Goal 7)](https://sdgs.un.org/goals/goal7)
with [sustainable cities (UN Goal 11)](https://sdgs.un.org/goals/goal11).

Built for players with intellectual disabilities, limited range of movement,
seated play, and one-arm play. The City Power story has no lives, no timers by
default, and no game over. The optional Energy Slice game has a score and lives.

The main story asks for repeatable, comfortable movement: broad swipes ease each
log from the hydro intake, four diagonal reaches move surplus solar power into a
battery, three swipes loosen a turbine branch, and three large district controls
switch off lights that are wasting power in daylight. The battery also accepts
an optional two-hand bridge between stations. Water, storage, turbine
speed, and district lights change as the player acts. The solar and wind farms
use gentle aiming; clouds and stored power show how the city adapts when a
renewable source produces less. Progress depends on completed actions, not
movement speed or range.

## Requirements

- Godot 4.7.2 or newer
- Optional: Kinect for Xbox 360 (v1) with SDK 1.8, or Kinect for Xbox One (v2)
  with SDK 2.0, plus the matching bridge from `bridge/`
- The game runs fully on mouse and keyboard with no sensor attached

## Running it

```bash
godot --path .
```

With no Kinect connected, the mouse/keyboard adapter takes over automatically.
Move the mouse to move the hand cursor, hold it still to dwell-select, and press
`A`/`D` or the arrow keys to swipe. `F1` opens the input debug overlay.

The main menu offers the City Power story, Energy Slice, and Settings. In Energy
Slice, sweep either or both hands through flying 3D oil, gas, and coal props.
Leave water, wind, and solar targets alone. The props use Kenney CC0 models,
split on a cut, and can arrive in volleys for combo sweeps. A missed fossil
target or a cut renewable target costs one of
three lives. Correct cuts in a short sequence build a score combo, and twelve
correct cuts restore one missing life. Targets arrive faster as the run goes
on. With a mouse, drag across a target to cut it. The game has pause, retry,
and main-menu controls.

To test with a simulated sensor, start the simulator bridge first:

```bash
dotnet run --project bridge/SimBridge -- --dev kinect_v1 --reach 0.10
```

The game detects it over the wire and switches adapters on its own. A `--reach`
of 0.10 simulates a player who can move their hand about ten centimetres, which
is the case the calibration system exists for.

With real hardware, run the bridge for your sensor generation instead. See
`bridge/README.md`.

## How it is put together

Hardware-specific code stops at the input adapter. Each Kinect generation gets
its own standalone bridge process that links only its own SDK and streams
normalized joints over loopback UDP, so the v1 and v2 runtimes never have to
share a process and the game never links either SDK.

Everything above that layer sees the same eleven joints and the same 0..1
normalized hand position, whichever sensor is attached or none at all.

```
bridge process -> input adapter -> InputManager -> AccessibilityManager
    -> gesture detectors -> reusable components -> minigame controller
    -> GameManager -> UI and feedback
```

- `docs/ARCHITECTURE.md` — layers, folder map, session script, asset policy
- `docs/CONTRACTS.md` — every class, signal and method signature, binding
- `docs/PROTOCOL.md` — the Kinect bridge wire format
- `docs/ASSETS.md` — what art came from where, and its licence

## Calibration

Before playing, the game asks you to move your hand as far left as is
comfortable, then as far right. Whatever range you show becomes the full control
range. Someone who can move ten centimetres gets exactly the same reach in the
game as someone who can move eighty. The measurement is taken relative to your
own shoulders, so it does not matter where you sit, how tall you are, or which
Kinect generation is watching.

Each step shows its number. After you hold still at one edge, the next step
waits until you move your hand toward the new edge. Keeping your hand at the
old edge cannot record the next limit.

## Sound and voice

The game makes sounds for every cue and speaks every instruction. When no
recorded voice file exists for a line, it is read aloud by your operating
system's built-in text-to-speech voice, chosen to match the line's language
where the system offers one, so the game talks out of the box on Windows,
macOS and most desktop Linux. To use a human recording instead, drop
a file named after the line's id (for example
`assets/audio/narration/instruction_solar_clouds.ogg`) into
`assets/audio/narration/` and it replaces the synthesized voice for that line,
no code needed. The full list of sound files and their sources is in
`docs/ASSETS.md`.

## Languages

The game ships in English, German and Brazilian Portuguese. Every word on
screen and every spoken line comes from a JSON file in `locales/` (`en.json`
is the authoritative set, `de.json` and `pt-br.json` the same keys in German
and Brazilian Portuguese). To add a language, copy `en.json`,
translate the values, keep every key, and save it as
`locales/<code>.json` — the game picks the file up by its name, and the
key-set equality between locales is enforced by `tests/test_localization.gd`.

A key missing from the chosen language falls back to the English value for
that same key, so a partly translated file still shows real words everywhere.
A key missing from every file shows the key itself and is logged once.

You change language on the settings screen: hold your hand on the language
tile and it cycles through the shipped languages, and the choice is saved
immediately. It is stored in your save file (`user://profile.cfg`, section
`profile`, key `locale`). The tile names every language in that language's
own words, so it is findable no matter which language is currently active.
With nothing saved, the game starts in Brazilian Portuguese. Locales needing
CJK or right-to-left scripts need a font addition first; see
`docs/ARCHITECTURE.md`.

## Interaction vocabulary

Five gestures, reused everywhere:

1. Small hand movement left and right — aim and rotate
2. Calibrated sweep left or right — push things away
3. Hold your hand still over a large target — select or activate
4. Reach diagonally across the calibrated play area — carry energy between stations
5. Small torso lean — an optional binary choice, never required

Either hand works. The battery has an optional two-hand shortcut, and Energy
Slice accepts two hands at once; one hand can complete both games. Nothing asks
you to grab, close your hand, crouch, or jump. Hand open/closed detection is Kinect v2 only and has no v1
equivalent, so it is absent from the design entirely and dwell does that job.
Energy Slice also uses continuous sweeps through flying targets. In the battery
activity, moving up-left to Solar, down to Battery, then up-right to City carries
energy; the zones use the player's calibrated horizontal and vertical reach.
