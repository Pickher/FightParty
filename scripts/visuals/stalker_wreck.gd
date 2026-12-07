extends "res://scripts/visuals/thor_wreck.gd"
## The psionic discharge runs through the hull before the four spars give way.
var core_position := Vector3.ZERO

func _locked_shift(age: float) -> Vector3:
	var twitch := sin(age * 47.0) * smoothstep(0.00, 0.045, age) * (1.0 - smoothstep(0.08, 0.27, age))
	return Vector3.UP * (twitch * 0.018 - 0.105 * smoothstep(0.09, 0.31, age))

func _emit_core(_center: Vector3) -> void:
	var origin := core_position
	_add_burst(Effect.FLASH, origin, Vector3.UP * 0.075, 0.00, 0.14, 0.70, 0.0, Color("c1edff"))
	_add_burst(Effect.FLASH, origin, Vector3.UP * 0.045, 0.12, 0.34, 0.88, 0.40, Color("9a69fa"))
	for i in 10:
		var angle := i * 2.40 + 0.26
		var drift := (_forward * cos(angle) + _side * sin(angle)) * (0.32 + 0.043*i) + Vector3.UP * (0.12 + 0.10*cos(i))
		_add_burst(Effect.SPARK, origin, drift, 0.06 + 0.008 * i, 0.42, 0.12, angle, Color("a3d8ff") if i % 2 == 0 else Color("bb8bff"))
