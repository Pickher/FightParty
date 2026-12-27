extends Node3D
## Root is the touchdown mark. The actor faces +X in its own frame.
## Sample independently of frame rate, with t=0 at first ground contact.
const Suit := preload("res://scripts/visuals/assault/drop_suit.gdshader")
const GRAVITY := 9.81
const RELEASE_SPEED := .35
const PUFFS := 24
var actor
var offset := Node3D.new()
var _paint: Array[ShaderMaterial] = []
var _dust := MultiMeshInstance3D.new()
var _load := 1.

func setup(body: Script, weight := 1.) -> void:
	_load = weight
	actor = body.new()
	add_child(offset)
	offset.add_child(actor)
	actor.setup()
	for part in actor.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var paint := part.get_active_material(i) as StandardMaterial3D
			if not paint or not paint.albedo_texture: continue
			var finish := ShaderMaterial.new()
			finish.shader = Suit
			finish.set_shader_parameter("paint_map",paint.albedo_texture)
			finish.set_shader_parameter("panel_map",paint.metallic_texture)
			finish.set_shader_parameter("relief",paint.normal_texture)
			finish.set_shader_parameter("lamps",paint.emission_texture)
			part.set_surface_override_material(i,finish)
			_paint.append(finish)
	add_child(_dust)
	var quad := QuadMesh.new()
	var dust := ShaderMaterial.new()
	dust.shader = Shader.new()
	dust.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
void vertex() {
	vec3 center=(MODELVIEW_MATRIX*vec4(0.,0.,0.,1.)).xyz;
	vec2 size=vec2(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz));
	POSITION=PROJECTION_MATRIX*vec4(center+vec3(VERTEX.xy*size,0.),1.);
}
void fragment() {
	vec2 d=2.*UV-1.;
	float w=max(0.,1.-dot(d,d));
	ALBEDO=COLOR.rgb;
	ALPHA=COLOR.a*w*w;
}"""
	quad.material = dust
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = quad
	batch.instance_count = PUFFS
	batch.visible_instance_count = 0
	_dust.multimesh = batch
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.custom_aabb = AABB(Vector3(-3,-.5,-3),Vector3(6,2,6))

static func fall_time(height: float) -> float:
	return (sqrt(RELEASE_SPEED*RELEASE_SPEED+2.*GRAVITY*height)-RELEASE_SPEED)/GRAVITY

func sample(t: float, height: float, velocity: Vector3, heading := 0., show_hatch := true) -> void:
	var fall := fall_time(height)
	visible = t >= -fall
	if not visible: return
	var air := minf(t,0.)
	var down := RELEASE_SPEED + GRAVITY*fall
	offset.position = air*velocity + Vector3.UP*maxf(0.,-air*(down+.5*GRAVITY*air))
	offset.rotation.y = -heading
	actor.pose_drop(t)
	# A camera looking under a wing must not see a whole body appear at once.
	var normal := global_basis.inverse().transposed().y
	var plane := Vector4(-normal.x,-normal.y,-normal.z,normal.dot(global_position)+(height+.014 if show_hatch else 100.))
	for material in _paint:
		material.set_shader_parameter("hatch",plane)
	_impact(t)

func _impact(t: float) -> void:
	var used := 0
	if t>0. and t<.66:
		for i in PUFFS:
			var side := -1. if i%2==0 else 1.
			var angle := i*2.39996
			var u := (t-.013*(i%4))/(.36+.04*(i%7))
			if u<0. or u>=1.: continue
			var dir := Vector3(cos(angle),0.,sin(angle))
			var p := Vector3(.21*side,.012,-.14*side)+dir*(.09+(.45+.076*(i%5))*(1.-pow(1.-u,3.)))
			p.y += .16*u+.055*sin(u*PI)
			var size := Vector3(.49,.21,.4)*(.49+1.35*u)*_load
			_dust.multimesh.set_instance_transform(used,Transform3D(Basis.from_scale(size),p*_load))
			_dust.multimesh.set_instance_color(used,Color(.59,.55,.47,.48*(1.-u)*smoothstep(0.,.12,u)))
			used += 1
	_dust.multimesh.visible_instance_count = used
