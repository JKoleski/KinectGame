[Português](Como-Jogar)

## The hub

The hub is the first screen after calibration. It has one large tile per
minigame, each with its name and a short line, then Play together and
Settings. Hold a still hand on a tile for your selection time, or click it,
to open it. There are four minigames:

| Minigame | Page |
| --- | --- |
| Energy Slice | [below](#energy-slice) |
| Sort it | [Sort it](Sort-It) |
| Plant the city | [Plant the city](Plant-the-City) |
| Traffic conductor | [Traffic conductor](Traffic-Conductor) |

Every minigame opens on a title panel with its instructions, Start, Play
together, Settings and Games. Games goes back to the hub. The pause and end
panels have the same Settings and Games buttons, and the end panel has Play
again.

The Difficulty setting offers Easy, Normal and Hard and applies to every
minigame from its next round. Each game page lists what changes.

## Starting, pausing and losing track

- Each round, and each return from pause, starts with a readiness check. The
  game waits until it has seen at least one hand, or the mouse, for one
  second, then counts down from 3.
- `Esc` pauses. So does holding a still hand on the Pause button in the
  top-right corner. A hand moving faster than 420 px/s across it does not
  count, so a slice through the corner never pauses the game.
- If the sensor loses you, the round freezes until it sees you again. A lost
  track never costs a life or time on the clock.

## Buttons

Buttons on the start, pause and end panels take a click or a hand held
still for your selection time. One hand holds a button at a time. If it
leaves, the other hand can start its own hold. A button that is under your
hand when its panel opens waits for the hand to leave first, so nothing fires
by accident.

## Energy Slice

### The goal

Cut the dirty energy and spare the clean energy.

| Cut these | Leave these |
| --- | --- |
| OIL, a large tank | WATER, a water tower |
| GAS, a small tank | WIND, a windmill |
| COAL, a rock | SOLAR, a solar panel |

Each target is a 3D model inside a glowing orb, orange for fossil and blue for
renewable, and each carries its name in writing. The model shape and the label
are enough on their own, so the game never depends on color.

### Scoring

- A fossil cut scores 10 points times your combo, up to 50.
- Cuts less than 1.4 seconds apart keep the combo going.
- Lives and score are always written as numbers. Stars in the HUD show lives
  too: filled for each life left, outlined for each one lost.

### Lives

- You start with three.
- Cutting a renewable costs a life and resets your combo and your recovery
  count.
- Letting a fossil target fall off the bottom, or leave through a side edge,
  costs a life and resets the combo only. A renewable that leaves costs
  nothing.
- Below three lives, twelve fossil cuts without cutting a renewable give a life
  back.
- At zero lives the round ends. The panel says "Run over" and shows your score
  with a Play again button, which starts a fresh round in the same scene.

### Pacing

- The gap between targets shrinks from 1.55 seconds to 0.57 seconds over the
  first 95 seconds.
- After 11 seconds fossil targets can arrive in pairs. After 38 seconds they
  sometimes arrive in threes, so one long sweep can cut several.
- About 72 percent of targets are fossil.
- An arc at the bottom of the screen shows where the next target will come
  from: amber for fossil, teal for renewable.

### Difficulty

In Energy Slice, Difficulty changes how targets fly and nothing else.
Score, lives and pacing stay the same. A new choice takes effect at the start
of the next round.

| Difficulty | How targets fly |
| --- | --- |
| Easy | Each target rises as on Normal and hovers at the top for 1.5 seconds. Then it falls, starting at 3/9.8 of Normal gravity and easing back to full gravity over 1.2 seconds. |
| Normal | Each target flies up from the bottom and falls back down. |
| Hard | 45 percent of throws fly as on Normal, 30 percent are angled, and 25 percent are high. |

While an Easy target hovers, it bobs up and down by 1 percent of the screen
height. Calmer screen holds it still.

On Hard:

- An angled throw starts 3 to 8 percent of the screen width in from the left
  or right edge. It crosses toward the other side, covering half to all of the
  screen width over its flight.
- A high throw peaks 10 to 40 percent of the screen height above the top of
  the screen, then falls back into view.
- A fossil target that leaves through a side edge costs a life, the same as
  one that falls off the bottom.

### How a cut works

Every frame the game takes each tracked hand's position on screen and checks
the line between the last two positions against each target's circle. A
movement shorter than about 1.2 percent of the screen width does not count,
so a hand held still over a target never cuts it. Hit size depends on how big
the target looks on the display, not on its depth in the 3D scene.

Both hands cut at once when both are tracked. With the mouse, only a drag with
the left button held cuts.

Full details: [ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md), "Minigames", "Energy Slice interaction" and "Energy Slice rules".
