[Português](Jogar-Juntos)

Play together lets several people share one round on one screen. This page covers what players see. For the roster, the bridges
and the multiplayer API, see the
[utfpr_kinect wiki](https://github.com/lucthesloth/utfpr_kinect/wiki).

## How many players

| Input | Seats |
| --- | --- |
| Kinect v2 | 6 |
| Kinect v1 | 2 |
| Mouse | 1 |

## Joining in the lobby

1. In the hub or on a minigame's start panel, hold your hand on Play
   together. EcoBot and Salvar e Descartar do not have this button.
2. The lobby asks for one seat at a time, always the lowest free one:
   "Player 1, raise your hand!", then Player 2, and so on.
3. Hold a raised hand for 600 ms to take the seat. The game says "Hello,
   Player 1!" and asks for the next player.
4. When everyone is in, any seated player holds Start.

Each seat has a card with the seat color, a "P1" style badge, the player's
name and a state: free, joined or come back. The badge text carries identity,
so nobody has to tell colors apart. The seat being asked for has a yellow
border. Every prompt is spoken as well as shown.

If two players raise a hand at once, both get seats. If a player walks away,
the seat stays reserved for 1.5 seconds and shows "Come back". After that the
seat is free again and the lobby asks for it.

With the mouse, hold the left button to raise the simulated player's hand.

## Start and Back

- Start keeps the seats and returns to the hub or the minigame you came
  from.
- Back frees every seat and returns to the same place.
- Seats never survive a restart of the game.

Opening the lobby turns multiplayer on for that run only. New players can join
only while the lobby is open.

## During the round

- Every seated player keeps a colored, labeled cursor and plays with it.
- Energy Slice: everyone cuts on one board and shares the score and the
  lives.
- Sort it: each extra player adds items, belt space and 15 seconds, up to
  three minutes.
- Plant the city: everyone plants on the same city.
- Traffic conductor: the map starts with one crossroad per player, and anyone can switch any light.
- Kinect body shadows show the players who are taking part.
- The round keeps going if one player loses tracking while another is still
  seen. A lost player cannot act until they come back.
- The lead controls pause: the player with the lowest number, until someone
  touches their head with their right hand between rounds. A seated player who
  does that becomes the lead, and anyone else takes the lead's seat.

## Pointers in a group

While multiplayer is on, the Movement and selection settings page shows a
Pointers in a group tile with two choices:

- One per player: each player points with one hand.
- Both hands: each player gets a cursor for each hand.

## Known limits

- The lobby always says "raise your hand". The `stand_still` join mode seats a
  player who holds a hand out in front, and the prompt does not say that yet.
- Multi-person tracking has been tested with SimBridge only. The v1 and v2
  multiplayer code has not run against a real sensor yet.

## For developers

With the `F1` overlay open, `F11` toggles multiplayer and `Shift+F11` cycles
the join mode: `raise_hand`, `stand_still`, `either`. To have SimBridge play
several bodies, pass `--bridge-players=<1..6>` to the game after `--`.

The lobby and the shared round are tested by `tests/test_lobby.gd` and
`tests/test_energy_slice_multiplayer.gd`.
