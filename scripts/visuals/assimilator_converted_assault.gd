extends "res://scripts/visuals/converted_infantry.gd"
## The infected arm drags the service rifle up for one three-shot burst.
const MODEL := preload("res://assets/models/assimilator_converted_assault/assimilator_converted_assault.glb")
const CLIPS := ["idle","move","attack","hit","death"]
const NAMES := ["痉挛","跛行","连射","受击","倒地"]
const LENGTHS := [2.4,1.16,1.43,.68,2.15]

func setup() -> void:
	_bind(MODEL, false, .94, [.46,.60,.74])
