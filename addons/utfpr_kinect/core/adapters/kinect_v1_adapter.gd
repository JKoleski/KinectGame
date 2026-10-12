## First generation sensor. Noisier skeletal data and the player has to stand
## further back, so it asks for heavier smoothing.
##
## This declaration is the whole of the generation difference on the game side.
## Joint counts, SDK calls, field of view and depth resolution are absorbed by
## the bridge process and the wire protocol.
class_name UTFKctKinectV1Adapter
extends UTFKctKinectBridgeAdapter


func get_expected_dev() -> StringName:
	return SOURCE_KINECT_V1


func get_source_id() -> StringName:
	return SOURCE_KINECT_V1


func get_smoothing_default() -> float:
	return 0.35


func get_min_player_distance() -> float:
	return 0.8
