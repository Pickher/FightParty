extends "res://scripts/visuals/converted_infantry.gd"
## The two forearm cannons discharge in turn. The opposite arm takes the load.
const MODEL := preload("res://assets/models/assimilator_converted_demolisher/assimilator_converted_demolisher.glb")
const CLIPS := ["idle","move","attack","hit","death"]
const NAMES := ["蛰伏","重踏","交替炮击","受击","倒地"]
const LENGTHS := [2.6,1.44,1.94,.83,2.54]

func setup() -> void:
	_bind(MODEL, true, .83, [.58,1.06])
