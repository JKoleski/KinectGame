## Second generation sensor. Cleaner skeletal data and the player can sit
## closer, so it needs less smoothing.
##
## This declaration is the whole of the generation difference on the game side.
class_name UTFKctKinectV2Adapter
extends UTFKctKinectBridgeAdapter


func get_expected_dev() -> StringName:
	return SOURCE_KINECT_V2


func get_source_id() -> StringName:
	return SOURCE_KINECT_V2


func get_smoothing_default() -> float:
	return 0.20


func get_min_player_distance() -> float:
	return 0.5
