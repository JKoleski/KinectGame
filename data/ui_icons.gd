## Finds an icon by bare file name. An icon the module ships is kept only in the module, so the game looks there first.
extends RefCounted

const MODULE := "res://addons/utfpr_kinect/ui/theme/icons/"
const GAME := "res://assets/ui/theme/icons/"


static func path(file: String) -> String:
	return MODULE + file if ResourceLoader.exists(MODULE + file) else GAME + file
