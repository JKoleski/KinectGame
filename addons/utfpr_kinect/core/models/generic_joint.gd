## The complete joint vocabulary the game is allowed to know about.
##
## This is the intersection of what both supported sensor generations track
## reliably. Gameplay code may not ask for anything outside this list.
class_name UTFKctGenericJoint
extends RefCounted

enum Id {
	HEAD,
	TORSO,
	HIP_CENTER,
	SHOULDER_LEFT,
	SHOULDER_RIGHT,
	ELBOW_LEFT,
	ELBOW_RIGHT,
	WRIST_LEFT,
	WRIST_RIGHT,
	HAND_LEFT,
	HAND_RIGHT,
}

## Confidence the source has in a joint. 1:1 with both sensor generations.
enum Tracking {
	NOT_TRACKED = 0,
	INFERRED = 1,
	TRACKED = 2,
}

const WIRE_NAMES: Array[String] = [
	"head",
	"torso",
	"hip_center",
	"shoulder_left",
	"shoulder_right",
	"elbow_left",
	"elbow_right",
	"wrist_left",
	"wrist_right",
	"hand_left",
	"hand_right",
]


## Maps a wire key to an [enum Id]. Returns -1 for anything unrecognised so a
## future protocol revision that adds joints cannot break an older client.
static func id_from_wire(key: String) -> int:
	return WIRE_NAMES.find(key)


static func wire_from_id(id: int) -> String:
	if id < 0 or id >= WIRE_NAMES.size():
		return ""
	return WIRE_NAMES[id]


## True when the id names one of the two hands.
static func is_hand(id: int) -> bool:
	return id == Id.HAND_LEFT or id == Id.HAND_RIGHT


## The hand that is not the one given. Falls back to the right hand.
static func other_hand(id: int) -> int:
	return Id.HAND_LEFT if id == Id.HAND_RIGHT else Id.HAND_RIGHT
