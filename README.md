# City Power

A Kinect game where you keep a small city's renewable energy running. Water gets
blocked, panels point the wrong way, clouds roll in, a branch jams a turbine. You
fix them with small hand movements, and the lights come back on.

Built for players with intellectual disabilities, limited range of movement,
seated play, and one-arm play. There are no lives, no timers by default, no game
over, and nothing is scored on how fast or how precisely you move.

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

## Interaction vocabulary

Four gestures, reused everywhere, nothing else:

1. Small hand movement left and right — aim and rotate
2. Small swipe left or right — push things away
3. Hold your hand still over a large target — select or activate
4. Small torso lean — an optional binary choice, never required

Either hand works. Nothing asks you to grab, close your hand, raise both arms,
crouch, or reach. Hand open/closed detection is Kinect v2 only and has no v1
equivalent, so it is absent from the design entirely and dwell does that job.
