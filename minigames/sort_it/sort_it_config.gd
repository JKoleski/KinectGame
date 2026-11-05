## Sort it tuning in one place. Change a value, save, and run the game.
## Times are seconds. The belt is measured in slots, one item wide.
## The tests check a few defaults (points, multipliers, grab time), so a changed rule may fail them.
extends RefCounted


## Same values as GameSettings.DIFFICULTY_*.
const EASY := 0
const NORMAL := 1
const HARD := 2

const PAPER: StringName = &"paper"
const PLASTIC: StringName = &"plastic"
const GLASS: StringName = &"glass"
const METAL: StringName = &"metal"
const ORGANIC: StringName = &"organic"
## Easy's one bin for paper, plastic, glass and metal together.
const RECYCLABLE: StringName = &"recyclable"
const RECYCLABLES: Array[StringName] = [PAPER, PLASTIC, GLASS, METAL]


# --- Per difficulty ----------------------------------------------------------

## Easy, Normal, Hard.
## bins: the bins on screen, left to right.
## score_multiplier: applied to everything scored or lost.
## wrong_penalty: a wrong bin costs this many times the item's first-try points.
## wrong_loses: a wrong bin ends the round.
## guide_after: wrong tries before the item glides into its bin by itself. 0 never does.
## front_wait: time an item waits at the front before it leaves the belt. 0 waits forever.
## miss_penalty: an item leaving the belt costs this many times its first-try points.
## miss_loses: an item leaving the belt ends the round.
## queue_limit: items on the belt that count as too many. 0 turns this off.
## queue_grace: time the belt may stay that full before the round ends.
## interval_start, interval_min: time between new items, at the start and after ramp_seconds.
## belt_slots_per_second: how fast items ride toward the front.
## time_limit: the round ends here. 0 means no limit.
const DIFFICULTIES: Array[Dictionary] = [
	{
		"bins": [RECYCLABLE, ORGANIC] as Array[StringName],
		"score_multiplier": 0.8,
		"wrong_penalty": 2.0, "wrong_loses": false, "guide_after": 2,
		"front_wait": 0.0, "miss_penalty": 0.0, "miss_loses": false,
		"queue_limit": 8, "queue_grace": 12.0,
		"interval_start": 6.0, "interval_min": 2.5, "ramp_seconds": 240.0,
		"belt_slots_per_second": 0.8,
		"time_limit": 0.0,
	},
	{
		"bins": [PAPER, PLASTIC, GLASS, METAL] as Array[StringName],
		"score_multiplier": 1.0,
		"wrong_penalty": 2.0, "wrong_loses": false, "guide_after": 3,
		"front_wait": 5.0, "miss_penalty": 2.0, "miss_loses": false,
		"queue_limit": 0, "queue_grace": 0.0,
		"interval_start": 5.0, "interval_min": 2.0, "ramp_seconds": 180.0,
		"belt_slots_per_second": 1.0,
		"time_limit": 180.0,
	},
	{
		"bins": [PAPER, PLASTIC, GLASS, METAL, ORGANIC] as Array[StringName],
		"score_multiplier": 1.5,
		"wrong_penalty": 2.0, "wrong_loses": true, "guide_after": 0,
		"front_wait": 3.0, "miss_penalty": 2.0, "miss_loses": true,
		"queue_limit": 0, "queue_grace": 0.0,
		"interval_start": 4.0, "interval_min": 1.6, "ramp_seconds": 150.0,
		"belt_slots_per_second": 1.5,
		"time_limit": 0.0,
	},
]


# --- Points ------------------------------------------------------------------

## Points for an item in the right bin, before the multiplier, on the first try and after a wrong one.
const POINTS_FIRST_TRY := 10
const POINTS_RETRY := 5
## Each item after the first in a streak adds this many points, up to STREAK_BONUS_CAP times.
const STREAK_BONUS := 5
const STREAK_BONUS_CAP := 4
## Penalties never take the score below this.
const SCORE_FLOOR := 0
## Shares of items sorted right on the first try. One star just for playing.
const TWO_STARS_AT := 0.6
const THREE_STARS_AT := 0.85
## Stars count at least this many items, so one lucky item is not three stars.
const STARS_MIN_ITEMS := 10


# --- Hands -------------------------------------------------------------------

## Hold still on an item to pick it up. 0 uses the player's own hold time from settings.
## The item stops on the belt while a hand holds on it.
const PICK_HOLD_SECONDS := 0.6
## Hold a carried item over a bin to drop it. 0 uses the player's own hold time.
const DROP_HOLD_SECONDS := 0.0
## Hand kept closed on an item before it is grabbed, skipping the hold. Kinect v2 and the mouse only.
const GRAB_SECONDS := 0.2
## A carried item with no bin under it for this long goes back to the belt.
const CARRY_TIMEOUT_SECONDS := 8.0
## Pick radius around an item centre, as a share of the view height. Grab gets more slack.
const PICK_RADIUS_SHARE := 0.09
const GRAB_RADIUS_SCALE := 1.5


# --- Belt --------------------------------------------------------------------

## Slots between the front of the line and where items come in.
const BELT_SLOTS := 8.0
## Most items on the belt at once. New items wait until there is room.
const BELT_CAPACITY := 9
## When the first item comes.
const FIRST_SPAWN_AT := 0.5
## An item that bounces off a wrong bin keeps at most this share of its front wait used up.
const BOUNCE_WAIT_SHARE := 0.5


# --- Playing together --------------------------------------------------------

const MAX_PLAYERS := 6
## Each extra player brings items this much faster: 0.35 means 35 percent.
const SPAWN_SPEEDUP_PER_PLAYER := 0.35


# --- Feedback ----------------------------------------------------------------

## How long the right bin glows after a wrong drop. It pulses at HINT_PULSE_HZ, well under 3 Hz.
const HINT_SECONDS := 1.6
const HINT_PULSE_HZ := 1.25


# --- Bins --------------------------------------------------------------------

## CONAMA Resolution 275/2001: paper blue, plastic red, glass green, metal yellow, organic brown.
const BIN_COLOURS: Dictionary = {
	PAPER: Color("1f5fbf"),
	PLASTIC: Color("d63a2f"),
	GLASS: Color("2e9e48"),
	METAL: Color("f2c21b"),
	ORGANIC: Color("7a4a24"),
	RECYCLABLE: Color("f4f6f8"),
}


# --- Items -------------------------------------------------------------------

## Whether the "Remove hard items" setting starts on. The player's saved choice wins.
const REMOVE_HARD_ITEMS_DEFAULT := false
## Items that setting takes out: the material is hidden or disputed, the right bin depends
## on how clean the item is, it looks like another material, the same object goes in two
## bins, or people do not think of it as trash.
const HARD_ITEMS: Array[StringName] = [
	&"milk_carton", &"juice_carton", &"foam_box", &"egg_carton", &"pizza_box", &"fries_box",
	&"shake_cup", &"perfume_bottle", &"foil_ball", &"soda_bottle", &"plastic_cap", &"crown_cap",
	&"old_pan", &"old_pot", &"old_knife",
]

## How an item faces the fixed orthographic camera: Kenney's three-quarter view from above.
## The kit models their labels and cut faces toward +X, ours toward +Z.
const ITEM_TILT_DEGREES := 22.0
const KIT_TURN_DEGREES := -62.0
const OWN_TURN_DEGREES := -28.0

## material sets the bin, following common practice in Brazil. Where towns differ, the
## item is on HARD_ITEMS. tier is the lowest difficulty that deals the item. "kit" names a
## model in Kenney's Food Kit; items without it use a model of ours. "tilt" overrides
## ITEM_TILT_DEGREES for items that lie flat.
const ITEMS: Array[Dictionary] = [
	{"id": &"newspaper", "material": PAPER, "tier": EASY, "tilt": 58.0},
	{"id": &"cardboard_box", "material": PAPER, "tier": EASY},
	{"id": &"crumpled_paper", "material": PAPER, "tier": EASY},
	{"id": &"notebook", "material": PAPER, "tier": EASY, "tilt": 52.0},
	{"id": &"paper_bag", "material": PAPER, "tier": NORMAL, "kit": "bag"},
	{"id": &"paper_sack", "material": PAPER, "tier": NORMAL, "kit": "bag-flat", "tilt": 40.0},
	{"id": &"toilet_roll", "material": PAPER, "tier": NORMAL, "tilt": 34.0},
	{"id": &"fries_box", "material": PAPER, "tier": NORMAL, "kit": "fries-empty"},
	{"id": &"egg_carton", "material": PAPER, "tier": HARD, "tilt": 38.0},
	{"id": &"milk_carton", "material": PAPER, "tier": HARD, "kit": "carton"},
	{"id": &"juice_carton", "material": PAPER, "tier": HARD, "kit": "carton-small"},
	{"id": &"pizza_box", "material": PAPER, "tier": HARD, "kit": "pizza-box", "tilt": 30.0},
	{"id": &"pet_bottle", "material": PLASTIC, "tier": EASY},
	{"id": &"yogurt_cup", "material": PLASTIC, "tier": EASY},
	{"id": &"detergent_bottle", "material": PLASTIC, "tier": EASY},
	{"id": &"plastic_cup", "material": PLASTIC, "tier": NORMAL, "kit": "soda"},
	{"id": &"ketchup_bottle", "material": PLASTIC, "tier": NORMAL, "kit": "bottle-ketchup"},
	{"id": &"mustard_bottle", "material": PLASTIC, "tier": NORMAL, "kit": "bottle-musterd"},
	{"id": &"shampoo_bottle", "material": PLASTIC, "tier": NORMAL},
	{"id": &"margarine_tub", "material": PLASTIC, "tier": NORMAL, "tilt": 36.0},
	{"id": &"shake_cup", "material": PLASTIC, "tier": NORMAL, "kit": "frappe"},
	{"id": &"plastic_bag", "material": PLASTIC, "tier": HARD},
	{"id": &"foam_box", "material": PLASTIC, "tier": HARD, "kit": "styrofoam"},
	{"id": &"plastic_cap", "material": PLASTIC, "tier": HARD, "tilt": 48.0},
	{"id": &"glass_bottle", "material": GLASS, "tier": EASY, "kit": "wine-white"},
	{"id": &"glass_jar", "material": GLASS, "tier": EASY, "kit": "honey"},
	{"id": &"beer_bottle", "material": GLASS, "tier": EASY},
	{"id": &"jam_jar", "material": GLASS, "tier": EASY, "kit": "peanut-butter"},
	{"id": &"wine_bottle", "material": GLASS, "tier": NORMAL, "kit": "wine-red"},
	{"id": &"soda_bottle", "material": GLASS, "tier": NORMAL, "kit": "soda-bottle"},
	{"id": &"oil_bottle", "material": GLASS, "tier": NORMAL, "kit": "bottle-oil"},
	{"id": &"pickle_jar", "material": GLASS, "tier": NORMAL},
	{"id": &"perfume_bottle", "material": GLASS, "tier": HARD},
	{"id": &"drink_can", "material": METAL, "tier": EASY, "kit": "soda-can"},
	{"id": &"food_tin", "material": METAL, "tier": EASY, "kit": "can-open"},
	{"id": &"tomato_tin", "material": METAL, "tier": EASY, "kit": "can"},
	{"id": &"crushed_can", "material": METAL, "tier": NORMAL, "kit": "soda-can-crushed"},
	{"id": &"tuna_tin", "material": METAL, "tier": NORMAL, "kit": "can-small"},
	{"id": &"foil_tray", "material": METAL, "tier": NORMAL, "tilt": 46.0},
	{"id": &"old_fork", "material": METAL, "tier": NORMAL, "kit": "utensil-fork", "tilt": 58.0},
	{"id": &"old_spoon", "material": METAL, "tier": NORMAL, "kit": "utensil-spoon", "tilt": 58.0},
	{"id": &"old_knife", "material": METAL, "tier": NORMAL, "kit": "utensil-knife", "tilt": 58.0},
	{"id": &"metal_lid", "material": METAL, "tier": HARD, "kit": "pot-lid", "tilt": 50.0},
	{"id": &"foil_ball", "material": METAL, "tier": HARD},
	{"id": &"crown_cap", "material": METAL, "tier": HARD, "tilt": 48.0},
	{"id": &"old_pan", "material": METAL, "tier": HARD, "kit": "frying-pan", "tilt": 48.0},
	{"id": &"old_pot", "material": METAL, "tier": HARD, "kit": "pot", "tilt": 32.0},
	{"id": &"banana", "material": ORGANIC, "tier": EASY, "kit": "banana"},
	{"id": &"banana_peel", "material": ORGANIC, "tier": EASY, "tilt": 36.0},
	{"id": &"apple_half", "material": ORGANIC, "tier": EASY, "kit": "apple-half"},
	{"id": &"apple_core", "material": ORGANIC, "tier": EASY},
	{"id": &"stale_bread", "material": ORGANIC, "tier": EASY, "kit": "loaf"},
	{"id": &"old_carrot", "material": ORGANIC, "tier": EASY, "kit": "carrot"},
	{"id": &"squeezed_lemon", "material": ORGANIC, "tier": EASY, "kit": "lemon-half", "tilt": 38.0},
	{"id": &"leftover_pizza", "material": ORGANIC, "tier": EASY, "kit": "pizza", "tilt": 52.0},
	{"id": &"old_sandwich", "material": ORGANIC, "tier": EASY, "kit": "sandwich", "tilt": 30.0},
	{"id": &"old_burger", "material": ORGANIC, "tier": EASY, "kit": "burger"},
	{"id": &"old_strawberry", "material": ORGANIC, "tier": EASY, "kit": "strawberry"},
	{"id": &"egg_shell", "material": ORGANIC, "tier": NORMAL, "kit": "egg-half", "tilt": 34.0},
	{"id": &"fish_bones", "material": ORGANIC, "tier": NORMAL, "kit": "fish-bones", "tilt": 50.0},
	{"id": &"leftover_pear", "material": ORGANIC, "tier": NORMAL, "kit": "pear-half"},
	{"id": &"tomato_slice", "material": ORGANIC, "tier": NORMAL, "kit": "tomato-slice", "tilt": 52.0},
	{"id": &"corn_cob", "material": ORGANIC, "tier": NORMAL, "kit": "corn"},
	{"id": &"old_broccoli", "material": ORGANIC, "tier": NORMAL, "kit": "broccoli"},
	{"id": &"moldy_cheese", "material": ORGANIC, "tier": NORMAL, "kit": "cheese-cut", "tilt": 48.0},
	{"id": &"stale_croissant", "material": ORGANIC, "tier": NORMAL, "kit": "croissant"},
	{"id": &"coconut_shell", "material": ORGANIC, "tier": HARD, "kit": "coconut-half", "tilt": 38.0},
	{"id": &"tea_bag", "material": ORGANIC, "tier": HARD},
	{"id": &"avocado_half", "material": ORGANIC, "tier": HARD, "kit": "advocado-half"},
	{"id": &"onion_half", "material": ORGANIC, "tier": HARD, "kit": "onion-half"},
	{"id": &"mussel_shell", "material": ORGANIC, "tier": HARD, "kit": "mussel-open", "tilt": 40.0},
	{"id": &"rib_bones", "material": ORGANIC, "tier": HARD, "kit": "meat-ribs", "tilt": 44.0},
]
