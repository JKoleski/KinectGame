[Português](Separe-o-Lixo)

## The goal

Waste rides in on a belt across the upper part of the screen. Put each item in the
bin of the right colour along the bottom. Every bin and every item carries
its name in writing, so the colours are a help and never the only cue.

The bin colours follow the Brazilian CONAMA Resolution 275/2001:

| Bin | Colour | Items |
| --- | --- | --- |
| Paper | blue | Newspaper, Cardboard box, Crumpled sheet, Old notebook, Bread bag, Shopping sack, Toilet roll tube, Fries box, Egg box, Milk carton, Juice carton, Clean pizza box |
| Plastic | red | Water bottle, Yogurt pot, Detergent bottle, Party cup, Ketchup bottle, Mustard bottle, Shampoo bottle, Margarine tub, Milkshake cup, Bag, Foam box, Soda bottle cap |
| Glass | green | Juice bottle, Olive jar, Beer bottle, Jam jar, Wine bottle, Soda bottle, Olive oil bottle, Pickle jar, Perfume bottle |
| Metal | yellow | Drink can, Soup tin, Tomato tin, Crushed can, Tuna tin, Takeout tray, Old fork, Old spoon, Old knife, Jar lid, Shiny ball, Beer bottle cap, Old frying pan, Old pot |
| Food waste | brown | Old banana, Banana peel, Leftover apple, Apple core, Stale bread, Old carrot, Squeezed lemon, Leftover pizza, Old sandwich, Old burger, Old strawberry, Eggshell, Fish bones, Leftover pear, Tomato slice, Corn cob, Old broccoli, Moldy cheese, Stale croissant, Coconut shell, Tea bag, Old avocado, Onion scraps, Mussel shell, Rib bones |
| Recycling | white, Easy only | everything that is not food waste |

## Controls

Holding works with every sensor and with the mouse:

1. Hold your hand still on an item to pick it up. The item follows your hand.
2. Move it over a bin and hold still again to drop it.

With a Kinect v2 or the mouse you can also grab, which skips the hold. Keep
your hand closed on an item for 0.2 seconds, move it, and open your hand over a bin. With the mouse, press the left
button on an item and let go over the bin. The title panel shows the grab
line only when your sensor can read hand shapes.

An item you carry for 8 seconds without a bin under it goes back on the belt.

## Scoring

- An item in the right bin on the first try scores 10 points. After a wrong
  try it scores 5.
- Right items in a row build a streak. Each item after the first in a streak
  adds 5 points, up to 20 extra.
- A wrong bin costs twice the item's points. The item bounces back, the right
  bin glows for 1.6 seconds, and the streak resets. On Hard it ends the round.
- After 2 wrong tries on Easy, or 3 on Normal, the item glides into the right
  bin by itself for no points.
- Every score and penalty uses the difficulty's multiplier. The score never goes below 0.

The end panel shows your score, how many you sorted and how many were right the first time. Stars:

- 1 star for playing.
- 2 stars when at least 60 percent went in right the first time.
- 3 stars at 85 percent or more. Stars count at least 10 items.

## Difficulty

| | Easy | Normal | Hard |
| --- | --- | --- | --- |
| Bins | Recycling, Food waste | Paper, Plastic, Glass, Metal | Paper, Plastic, Glass, Metal, Food waste |
| Space between bins | a fifth of the screen width | 1.5% of the screen width | 1.5% of the screen width |
| Points | x0.8 | x1 | x1.5 |
| Item at the front of the belt | waits until you sort it | leaves after 5 s | leaves after 3 s |
| Item that leaves the belt | never happens | costs twice its points | ends the round |
| Wrong bin | costs twice its points | costs twice its points | ends the round |
| Round ends | 8 or more items on the belt for 12 s | after 3 min | on the first miss or wrong bin |
| Time between items, start to fastest | 6 s to 2.5 s over 4 min | 5 s to 2 s over 3 min | 4 s to 1.6 s over 2 min 30 s |

Items ride in from the right and line up at the left. They come faster the longer the round goes on.

Holding a hand on an item, or closing a hand on it, stops it on the belt.

Every number here is in `minigames/sort_it/sort_it_config.gd`.

## Remove hard items

The Remove hard items tile in Settings takes these items out of Sort it: Milk
carton, Juice carton, Foam box, Egg box, Clean pizza box, Fries box, Milkshake
cup, Perfume bottle, Shiny ball, Soda bottle, Soda bottle cap, Metal bottle
cap, Old frying pan, Old pot and Old knife. Their material is hidden or
disputed, their bin depends on how clean they are, they look like another
material, or people do not think of them as trash. The list is `HARD_ITEMS` in
the config file.

## Which bin

Items go where they commonly go in Brazil, and towns differ. Foam is the
clearest case: some towns collect it with plastic and others do not recycle it.

## Playing together

Each extra player makes items come 35 percent faster. Any player can pick up
any free item, and nobody can take an item another player is holding.

Rules source: `minigames/sort_it/sort_it_rules.gd`, tested by
`tests/test_sort_it.gd`.
