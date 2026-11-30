[Português](Como-Jogar)

## The hub

The hub is the first screen after calibration. It has one large tile per
minigame, each with its name and a short line, then Play together and
Settings. Hold a still hand on a tile for your selection time, or click it,
to open it. With more than four minigames, the hub lays them out in two even
rows. There are six minigames:

| Minigame | Page |
| --- | --- |
| Energy Slice | [below](#energy-slice) |
| Sort it | [Sort it](Sort-It) |
| Plant the city | [Plant the city](Plant-the-City) |
| Traffic conductor | [Traffic conductor](Traffic-Conductor) |
| EcoBot | [below](#ecobot) |
| Salvar e Descartar | [below](#salvar-e-descartar) |

Energy Slice, Sort it, Plant the city and Traffic conductor open on a title
panel with their instructions, Start, Play together, Settings and Games. Games
goes back to the hub. Their pause and end panels have the same Settings and
Games buttons, and the end panel has Play again. EcoBot and Salvar e Descartar
keep their own start, pause and result screens, and neither has Play together.

The Difficulty setting offers Easy, Normal and Hard and applies from the next
round to every minigame except EcoBot and Salvar e Descartar. Each game page
lists what changes.

## Starting, pausing and losing track

The readiness check and the freeze below apply to Energy Slice, Sort it, Plant
the city and Traffic conductor. EcoBot and Salvar e Descartar have no readiness
check, countdown, clock or lives.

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
| Easy | Each target gets its own throw, so targets rise to different heights. Near the top, the target slows down and drifts through its peak for about a second, then speeds back up as it falls. |
| Normal | Each target flies up from the bottom and falls back down. |
| Hard | 45 percent of throws fly as on Normal, 30 percent are angled, and 25 percent are high. |

Easy gives each target its own lane until it has gone, and picks a height clear
of the others, so two targets never overlap while they float.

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

## EcoBot

### The goal

Sort each recyclable item into the right bin, one item at a time, across three
city sectors. Hold a hand on the scanner for a moment to pick the item up, carry
it to a bin, and hold it there to drop it. With the mouse, click the scanner and
then the bin. A bin does nothing while your hand is empty. If the sensor loses
the carrying hand for half a second, the item goes back to the scanner.

| Phase | Bins | Items to sort |
| --- | --- | --- |
| 1, Residential Village | Plastic, Paper | 5 |
| 2, Commercial District | Plastic, Paper, Metal | 8 |
| 3, Smart City Hub | Plastic, Paper, Metal, Glass | 12 |

Plastic is red, paper is blue, metal is yellow and glass is green. Every bin
and item also has its name in writing. There are 12 different items, three per
bin, and the game says each item's name aloud.

### Mistakes and help

There are no timers and no lives, so you can try as many times as you need.

- After the first mistake on an item, EcoBot gives a short message.
- From the second mistake, EcoBot says which bin is right, in text and by
  voice, and the bin lights up.

### Ending a phase

Next Phase opens the next sector. After the third sector the screen has Play
Again and Games. `Esc` or the Pause button pauses, and the pause screen has
Settings and Games. Difficulty does not change EcoBot.

Rules source: `minigames/ecobot/ecobot_catalog.gd` and
`minigames/ecobot/ecobot_session.gd`, tested by `tests/test_ecobot.gd`.

## Salvar e Descartar

### The goal

Take clean energy to its structure and discard the bad energy, over three
phases.

| Phase | Take to the Good energy zone | Its structure | Take to the Bad energy zone |
| --- | --- | --- | --- |
| 1 | Wind | Wind turbines | Coal |
| 2 | Sun | Solar panels | Oil |
| 3 | Water | Hydroelectric plants | Nuclear waste |

### How to play a phase

Each phase has six energy orbs, three clean and three bad.

1. Hold a still hand on an orb for 1.25 seconds. The orb follows your hand.
2. Move it into the Good energy zone on the right or the Bad energy zone on the
   left. It lands as soon as your hand enters the zone.

A check mark or a cross shows whether it was right. A wrong placement counts as
an error and does not stop the phase. There are no timers and no lives.

### Results

After each phase, a panel shows your correct placements and errors. After the
third phase it also shows the totals, and the hub keeps correct placements as
your score, 18 at most. `Esc` or the Pause button pauses. Difficulty does not
change Salvar e Descartar, and the Background setting changes only its start
screen, because each phase has its own background.

Rules source: `minigames/salvar_e_descartar/salvar_e_descartar.gd`, tested by
`tests/test_salvar_e_descartar.gd`.
