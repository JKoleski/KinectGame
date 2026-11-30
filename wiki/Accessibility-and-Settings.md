[Português](Acessibilidade-e-Ajustes)

## Who the game is for

Every minigame is designed first for people with intellectual disabilities, a
limited range of movement, seated play, and one-arm play. The rules below hold
everywhere in the game:

- One hand is enough. Both hands work at once. Nothing needs two hands, a
  closed hand or a raised arm. The one exception is taking a seat in
  [Play Together](Play-Together), which by default asks for a raised hand.
- No menu, setting or calibration step has a deadline. Only target spawning
  in a round runs on a timer.
- Text always comes with an icon. An icon never carries meaning alone.
- Settings tiles are at least 280 px on a side, and a tile keeps focus for
  24 px past its edge, so a tremor does not drop a hold.
- A lost track freezes play instead of costing a life.

## Calibration

Calibration measures how far you can reach left, right, up and down, and that
range becomes the whole play area. Someone who can move ten centimeters gets
the same reach in the game as someone who can move eighty. The measurement is
relative to your own shoulders, so it does not matter where you sit, how tall
you are, or which Kinect generation is watching.

[Getting Started](Getting-Started) walks through the four steps. Rerun it with
`F2` or the Calibrate movement tile.

## Two hands, two cursors

Each hand has its own cursor, smoothing and hold. A cursor moves only on
samples the sensor marks as tracked, so a doubtful frame freezes that hand
alone and never swaps the cursors. A hand below 10 percent of your calibrated
height counts as resting and is ignored until it rises past 16 percent. There
is no setting for which hand plays.

## Choosing an option

Move your hand onto an option and hold it still. A ring fills while you hold,
and a knob at the head of the ring shows progress without relying on color.
A setting with more than two values opens a picker with every choice on
screen. A two-value setting flips with one hold.

Open settings from the Settings tile in the hub, or from the Settings button
on any minigame's start or pause panel. Energy Slice, Sort it, Plant the city
and Traffic conductor also have it on the end panel. Difficulty applies to every
minigame except EcoBot and Salvar e Descartar.

## Movement and selection

| Tile | Choices | What it changes |
| --- | --- | --- |
| Selection time | Quick, Standard, Slow, Slowest | How long your hand stays still on an option before it is chosen |
| Movement distance | Small movement, Standard, Big movement | How far your hand has to travel to count as a swipe |
| Position | Sitting, Standing | Whether you play seated or standing |
| Steady my hand | Off, Light, Medium, Heavy | Steadies the cursor if your hand shakes. Stronger feels slower. |
| Calibrate movement | | Runs calibration again |
| Pointers in a group | One per player, Both hands | How many hands each player points with. Shown only while multiplayer is on. |

## Difficulty, sound and language

| Tile | What it changes |
| --- | --- |
| Language | The language of the text and the spoken instructions. The picker names each language in its own words. |
| Difficulty | Easy, Normal or Hard. Not in EcoBot or Salvar e Descartar. [How to Play](How-to-Play) has Energy Slice's details, and each game page has its own. |
| Sound | Volume and music from 0 to 100%, each with a slider and -10% and +10% buttons. Music starts at 40%. Voice instructions read the setup steps aloud |
| Dyslexia font | Off or On. Details are under [Options by game](#options-by-game). |
| Calmer screen | No slash trails or sparks. The turbine rotor turns slower, and combo fire is a still glow. |
| Restore defaults | Puts the settings back to their defaults, including Difficulty, Item style and Extra graphics. Language, Dyslexia font and Pointers in a group keep their values. |
| Options by game | Opens the page below |

## Options by game

| Tile | Choices | Games |
| --- | --- | --- |
| Hand trail | Blue, Orange, Green, Purple | Energy Slice |
| Item style | Classic (A), Stylized (B) | Energy Slice |
| Extra graphics | Off, On | Energy Slice |
| Hand size | -20, -5, +5, +20 | Energy Slice |
| Background | Dark green, Green, Light green | Energy Slice, Sort it, the start screen of Salvar e Descartar |
| Remove hard items | Off, On | Sort it |
| One big signal | Off, On | Traffic conductor |

Classic (A) is the Kenney model set. Stylized (B) is a set made for this game,
and its wind turbine has a spinning rotor. The picker shows oil, wind and
solar from each set as a lit 3D sample. In both sets every target has a glow
outline, orange for fossil and blue for renewable.

Dyslexia font swaps every font in the game, menus and minigames alike, for
OpenDyslexic Bold, and sets text a little smaller so it still fits its tile.
The tile's own title is always in OpenDyslexic, so you can spot it before
turning it on. It takes effect at once and is saved.

Extra graphics is off by default. When you turn it on, every target gets a rim
light in its category color and a stronger outline, and a combo sets the
screen on fire:

- Heat starts at a combo of 2 and is full at a combo of 8. It fades once
  1.4 seconds pass without a cut.
- Flames rise from the head of each hand trail.
- The pieces of a cut fossil target burn and shed embers.
- A flame glow rises along the bottom 34 percent of the screen. It sits
  behind the targets, so it never hides one.
- At 65 percent heat or more, each fossil cut throws a burst of 12 embers.

With Calmer screen on, the fire is a still glow with no flames or embers, and
burning pieces glow without flickering. Otherwise the fire on a burning piece
wavers at about 1.3 times a second at most, so nothing strobes.

Leaving settings returns to the hub or to the minigame you opened them from.

## Voice

Calibration speaks its prompts. When no recording exists for a line, the
operating system's text-to-speech voice reads it, picked to match the line's
language where the system has one. On a machine with no voice, the game
treats the line as said and moves on.

To use a human recording, put a file named after the line's id in
`assets/audio/narration/`, for example `calibrate_left.ogg`. `.wav` and `.mp3`
work too. A recording always wins over text-to-speech, with no code change.

## Where settings are saved

| File | Owner | Holds |
| --- | --- | --- |
| `user://profile.cfg` | the Kinect module | your calibration and accessibility profile |
| `user://settings.cfg` | the game | language, voice instructions, hand trail, background, difficulty, item style and extra graphics |
| `user://bridge.cfg` | the Kinect module | bridge choices from the debug overlay |

`user://` is the "City Power" folder that Godot creates for the project. In
`settings.cfg`, the `[game]` section keeps Difficulty, Item style, Extra
graphics and Dyslexia font under the keys `difficulty`, `model_style`,
`extra_graphics` and `dyslexic_font`.

Full details: [ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md)
and the "Hard rules" section of
[CONTRACTS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/CONTRACTS.md).
