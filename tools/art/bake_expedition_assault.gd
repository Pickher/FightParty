extends SceneTree
## Run with a graphics context after importing the GLB. Field infantry uses the atlases, boarding uses the rig.
const Actor := preload("res://scripts/visuals/assault/trooper.gd")
const TILE := 192
const OUT := "res://assets/units/expedition_assault/"
var stage := SubViewport.new()
var actor := Actor.new()

func _initialize() -> void:
	call_deferred("_bake")

func _light(angles: Vector3, color: Color, energy: float) -> void:
	var lamp := DirectionalLight3D.new()
	stage.add_child(lamp)
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.rotation_degrees = angles

func _bake() -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OUT+"manifest.json"))
	var density := float(spec.pixels_per_metre)
	stage.size = Vector2i.ONE*TILE*2
	stage.own_world_3d = true
	stage.transparent_bg = true
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dbeaff")
	env.ambient_light_energy = .81
	stage.find_world_3d().environment = env
	_light(Vector3(-44,42,0),Color("ffe3ba"),1.15)
	_light(Vector3(-24,-135,0),Color("a5d3ff"),1.34)
	_light(Vector3(-37,-62,0),Color("ecf5ff"),.55)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = TILE/density
	stage.add_child(camera)
	var view := Vector3(0.,8.,7.).normalized()
	var focus := Vector3.UP*(float(spec.anchor[1])-TILE*.5)/(view.z*density)
	camera.position = focus+view*10.
	camera.look_at(focus)
	stage.add_child(actor)
	actor.setup()
	await RenderingServer.frame_post_draw
	for state in spec.animations:
		if not OS.get_cmdline_user_args().is_empty() and not state in OS.get_cmdline_user_args():
			continue
		var anim: Dictionary = spec.animations[state]
		var count := int(anim.frames)
		var sheet := Image.create_empty(TILE*count,TILE*spec.directions.size(),false,Image.FORMAT_RGBA8)
		for d in spec.directions.size():
			for frame in count:
				actor.pose(state,float(frame)/(count if anim.loop else count-1),d*PI*.25)
				await RenderingServer.frame_post_draw
				var tile := stage.get_texture().get_image()
				tile.convert(Image.FORMAT_RGBA8)
				tile.resize(TILE,TILE,Image.INTERPOLATE_LANCZOS)
				var rect := tile.get_used_rect()
				if not rect.has_area() or not Rect2i(2,2,TILE-4,TILE-4).encloses(rect):
					push_error("Invalid frame %s %d %d %s" % [state,d,frame,rect])
					quit(1)
					return
				sheet.blit_rect(tile,Rect2i(0,0,TILE,TILE),Vector2i(frame,d)*TILE)
		if sheet.save_png(OUT+anim.texture) != OK:
			quit(1)
			return
		print("Baked ",state," ",sheet.get_size())
	quit()
