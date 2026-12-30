extends Node3D
## Continuous preview of a single straight pass. The origin stays at the start
## of the pass, so the controller can rewind or seek without a history buffer.
const TRAIL := preload("res://scripts/visuals/mother_trail.gdshader")
const WIDTH := 2.90
var surface := MeshInstance3D.new()
var mud := ShaderMaterial.new()

func setup() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE*WIDTH
	plane.subdivide_width = 64
	plane.subdivide_depth = 168
	surface.mesh = plane
	surface.custom_aabb = AABB(Vector3(-WIDTH*.5,-.03,-WIDTH*.5),Vector3(WIDTH,.23,WIDTH))
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mud.shader = TRAIL
	mud.render_priority = -10
	surface.material_override = mud
	add_child(surface)

func sample(t: float, travel: float, duration: float, distance: float, ripple: float) -> void:
	var moving := duration>0. and not is_zero_approx(distance)
	var length_z := distance if moving else 0.
	var seconds_per_unit := duration/absf(distance) if moving else 0.
	var stretch := 1.+absf(length_z)/WIDTH
	surface.scale.z = stretch
	surface.position = Vector3(0.,.003,length_z*.5)
	mud.set_shader_parameter("path",Vector2(stretch,surface.position.z))
	mud.set_shader_parameter("age",maxf(0.,t))
	mud.set_shader_parameter("reach",travel if moving else 0.)
	mud.set_shader_parameter("seconds_per_unit",seconds_per_unit)
	mud.set_shader_parameter("wake",1.-smoothstep(duration,duration+.36,t) if moving else 0.)
	mud.set_shader_parameter("ripple",ripple)
	# Ripples stay centred on the action even if the mother is retreating.
	var origin := travel if moving else 0.
	if moving and ripple>0.:
		origin = distance*clampf((t-ripple)/duration,0.,1.)
	mud.set_shader_parameter("origin",origin)
