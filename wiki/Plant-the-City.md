[Português](Cidade-Verde)

## The goal

Every round builds a new city with its own outline, streets, rail lines and
districts: downtown, industry and suburbs. Each district has two goals: enough cool tiles, and enough solar power. The
happiness meter at the top of the screen shows the whole city. It fills as districts
reach their goals, and it is full when every district has reached both, which finishes the round.

On the map, a tile that is too hot shows a sweat or anger emote, and a light bulb
stands on a district that still needs power. A happy face stands on a district that is done.

You have a limited stock of trees and panels, so spending too much on one district
leaves another short. Going past a goal earns nothing.

What you place depends on the tile:

| Tile | Takes | What it does |
| --- | --- | --- |
| Open ground | trees | Cools the tile and the tiles around it, also across a street or into the next district, but not across a rail line |
| Roof | solar panels | Adds the roof's output to its district and cools that roof only |
| Street | nothing | |
| Rail line | nothing | Stops a tree's cooling, so tiles on the far side stay hot |
| Forest | nothing | Hills, rock and trees past the city limits. They count toward no goal |

Bigger roofs make more power. The hover shows it as "+1", "+2" or "+3". Over open
ground, the hover outlines in green each tile that a tree would turn cool.

## Controls

- Hold a still hand on a tile for your selection time to place its item. This
  works with every sensor and with the mouse.
- With a Kinect v2, close your hand over a tile to place at once. With the mouse,
  click. The title panel shows this line only when your sensor can read hand
  shapes.
- Hold a hand on **Undo** to take the last item back into your stock. Each undo
  comes off a limited count, and one hold takes back one item.
- When nothing is left to place, **Finish** appears. You can still use an undo to
  move something instead.

One hand or both hands place. A tile takes one item.

## Scoring

Your score is the progress of your weakest district, as a percentage. The city is
only as balanced as its worst part. The round ends when every district is done,
when you press Finish, when the clock runs out, or when you have nothing left to
place and no undos left.

- 3 stars for balancing the city within 2 minutes 30 seconds. On Easy, balancing it
  at any time gives 3 stars.
- 2 stars for balancing it later, or for ending with the weakest district at three
  quarters or more.
- 1 star otherwise.

## Difficulty

| | Easy | Normal | Hard |
| --- | --- | --- | --- |
| Map | 10 by 7 | 12 by 8 | 14 by 8 |
| Districts | 3 | 3 | 4 |
| Rail lines | 1 | 2 | 2 |
| Tiles to cool in each district | 55 percent | 65 percent | 70 percent |
| Roof output to install in each district | 35 percent | 45 percent | 50 percent |
| Stock above what the generator's plan needs | 50 percent | 15 percent | 5 percent |
| Undos | 5 | 3 | 2 |
| Time limit | none | 4 min | 3 min 30 s |
| Tree cooling | stronger | normal | weaker |
| Heat waves | no | no | yes |

The city fills about three quarters of the map, and forest fills the rest. Every rail
line runs through the city, with city on both sides for at least three tiles.

The generator builds its own winning plan for each city and sets the stock from it,
so every city can be won.

On Hard, a heat wave starts 30 seconds in and then every 35 seconds. The game shows
"Heat wave coming" and outlines the area 6 seconds ahead. For 12 seconds the wave
then warms the open tiles in an area of up to 3 by 3 tiles. Tiles with an item stay
cool. The extra heat goes when the wave ends, so a wave can delay a win but never
costs stock. During the warning the outline pulses once a second, well under the
flash limit. Calmer screen holds it steady.

## Life in the city

Cars, people and trains move through the city. Roads and rail lines run off the edge of
the map, and cars drive in and out along them. Cars stop at a level crossing while a
train passes. When a district reaches its goals, people nearby cheer and more come
outside. Calmer screen keeps them still.

## Playing together

Every seated player places on the same city with their own cursor. The stock and the
undos are shared.

Rules source: `minigames/plant_city/plant_city_rules.gd`, tested by
`tests/test_plant_city.gd`.
