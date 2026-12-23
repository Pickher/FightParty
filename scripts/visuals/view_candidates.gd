extends RefCounted
## All 3D layers share the same ordered slice. Standalone layer previews may
## expose only a simulation and a camera, so keep their local bounds checks.
static func units(game) -> Array:
	if game.has_method("view_model_units"):
		return game.view_model_units()
	if game.has_method("view_units"):
		return game.view_units()
	return game.sim.units
