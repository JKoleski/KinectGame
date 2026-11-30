[Português](Guarda-de-Transito)

## The goal

You run the traffic lights of a city that keeps growing. There is no time
limit. The shift ends when the traffic jam, or the pedestrians' patience, gets
out of hand and stays that way. The longer you last, the more each vehicle is
worth.

Only one road is ever green at a crossroad. When you switch, the green road
turns amber, then both roads stay red until the crossroad is empty, then the
other road turns green.

## Controls

- Hold a still hand, or the mouse, on a traffic light to give its road green.
  Each light stands beside the road it runs: the left-right light above the left
  arm, the up-down light by the bottom arm. The light already green is not a
  target.
- With **One big signal** on (Settings, Options by game), each crossroad has one signal
  in its middle instead. Its left and right lamps show the left-right road, and
  its top and bottom lamps show the up-down road. Hold it to switch roads. Lift
  your hand before you switch again.
- Keys, at the crossroad nearest your hand or mouse: Left or Right for the
  left-right road, Up or Down for the up-down road, Space to switch.
- With a Kinect v2, close your hand over a traffic light to pick it at once.
  With the mouse, click it.

The road shows the same thing. Arrows run along a road that has green, and a
thick bar lies across a road that does not. Each lamp on the big signal carries
a mark as well as a colour: an arrow for go, a dot for amber, a bar for stop.

## Scoring

A vehicle scores once, when it leaves the last crossroad on its road. A
pedestrian scores on reaching the far side.

| | Points |
| --- | --- |
| Car | 5 |
| Police, fire truck, ambulance | 15 |
| Truck, garbage truck, delivery truck, bus | 20 |
| Pedestrian | 5 |

Points are multiplied by how long you have lasted. The multiplier starts at
x1.0 and rises by 0.5 every 30 seconds, up to x5.0. The screen doesn't show it.

## How a shift ends

The number over a crossroad is how many vehicles are waiting there, the ones
queued off screen included.

- **Traffic jam.** When a crossroad reaches the jam limit, a countdown starts.
  If it runs out, the shift ends. It runs back down once the queue is under the
  limit.
- **Pedestrians.** A pedestrian waiting at the kerb loses patience, which the
  bar over them shows. At zero they are fed up. Too many fed-up pedestrians at
  one crossroad start a countdown of their own.

## Pedestrians and trains

Pedestrians cross a road while it is red, so a pedestrian on the left-right
road's zebra needs the up-down road to go green. Nobody starts across once you
have asked for a change, and the new green waits for anyone still on the zebra.

No vehicle ever stands on a zebra, in a crossroad or on a track. A vehicle waits
at the stop line, even on green, if the queue ahead could leave it standing there.

Trains run north to south across every left-right road. Each barrier arm closes
behind the last vehicle, the train passes, and traffic waits. Nothing you do
opens a barrier early, so plan for the queue it leaves. From 9 seconds before a
train, vehicles only start across a crossroad if they would fit before the track.

## New crossroads

On Normal and Hard the map grows from one crossroad to 2, 4 and then 6. A new
road grows out across the map, the crossroad is built for at least 4 seconds
with cones around it, and then its lights rise and traffic starts using it. It
opens once no queue stands on the site, green for the road that already had
traffic. A new row brings one crossroad per
column, because every two roads meet at a crossroad.

## Difficulty

| | Easy | Normal | Hard |
| --- | --- | --- | --- |
| Crossroads | 1 | up to 6 | up to 6 |
| A new crossroad every | never | 70 s | 55 s |
| Pedestrians | no | yes | yes |
| Trains | no | no | every 26 to 42 s per track |
| Seconds between vehicles on a lane | 11, falling to 3.6 over 300 s | 9.5, falling to 3.4 over 280 s | 8, falling to 3 over 240 s |
| Jam limit | 12 | 12 | 12 |
| Time allowed over the jam limit | 20 s | 18 s | 16 s |
| Patience of one pedestrian | | 40 s | 32 s |
| Fed-up pedestrians allowed | | 3 | 3 |
| Time allowed at that limit | | 15 s | 12 s |
| Amber | 2 s | 1.6 s | 1.4 s |
| All red, at least | 1 s | 0.8 s | 0.7 s |
| Shortest green | 2 s | 1.5 s | 1.2 s |

Every number here is a constant in `minigames/traffic/traffic_config.gd`.

## Playing together

The map starts with at least one crossroad per seated player, rounded up to a
full grid. Any player can switch any light.

Rules source: `minigames/traffic/traffic_rules.gd`, tested by
`tests/test_traffic.gd`.
