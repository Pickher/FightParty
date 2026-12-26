extends SceneTree
## Presentation fixtures only. No battle scene, combat rules or simulation.
const Visual := preload("res://scripts/rifle_visual.gd")
const KIND := Visual.ASSAULT
var failures := 0
var checks := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var v := Visual.new()
	var runner := {"kind":KIND,"id":1,"team":0,"pos":Vector2(.225,0),"prev":Vector2.ZERO,"attack_frame_dt":.1}
	var injured := {"kind":KIND,"id":2,"team":0,"pos":Vector2(0,.1125),"prev":Vector2.ZERO,"attack_frame_dt":.1,"injured":true}
	var guard := {"kind":KIND,"id":3,"team":0,"pos":Vector2.ZERO,"prev":Vector2.ZERO}
	var legacy := {"kind":"rifle","id":4,"team":0,"pos":Vector2(.1125,0),"prev":Vector2.ZERO,"injured":true}
	var live := [runner,injured,guard,legacy]
	var original := live.duplicate(true)
	v.observe(live)
	check(v.poses[1].state=="move" and Visual.frame_for(KIND,"move",.55)==9,"Ten-frame run")
	check(v.poses[2].state=="limp" and v.poses[2].direction==2,"Injured member limps in direction of travel")
	check(v.poses[3].state=="idle" and v.poses[4].state=="move","Idle guard and legacy infantry retain their poses")
	check(Visual.frame_for(KIND,"limp",.87)==13 and Visual.frame_for(KIND,"limp",.881)==0,"Limp wraps at .88 seconds")
	check(Visual.frame_for("rifle","move",.65)==7,"Legacy stride unchanged")
	var snapshot := {1:runner,2:injured,3:guard,4:legacy}
	v.prepare_events(snapshot,live)
	for id in [1,2,3,4]:
		var style: String = ["burn","corrode","unknown","corrode"][id-1]
		v.event({"type":"death","id":id,"pos":snapshot[id].pos,"death_style":style},snapshot,live,true)
	check(v.corpses[0].death_style=="burn" and v.corpses[0].impulse==Vector2.ZERO,"No knockback during burning")
	check(v.corpses[1].death_style=="corrode" and v.corpses[1].impulse==Vector2.ZERO,"Corrosion stays in place")
	check(v.corpses[2].death_style=="death" and not v.corpses[3].has("death_style"),"Fallback and original rifle deaths")
	check(live==original,"Visuals do not edit the snapshots")
	v.observe([])
	v.update(1.5)
	check(v.corpses.size()==2 and v.take_corroded(2).is_empty(),"Leave both long deaths onscreen until their clips finish")
	v.update(1.8)
	check(v.corpses.size()==2 and Visual.frame_for(KIND,"burn",3.3)==33,"Burn reaches its charred final frame")
	v.update(3600.)
	check(v.corpses.size()==1 and Visual.frame_for(KIND,"corrode",v.clock)==26,"Corrosion holds the final frame indefinitely")
	check(v.take_corroded(1).is_empty(),"Only the requested body can be transferred")
	var body := v.take_corroded(2)
	check(body.get("pos")==injured.pos and body.get("direction")==2,"Preserve anchor and facing for conversion")
	check(v.corpses.is_empty() and v.take_corroded(2).is_empty(),"Conversion consumes the body exactly once")
	check(v._death_textures.is_empty(),"Observing offscreen deaths does not allocate large atlases")
	for clip in Visual.ASSAULT_COUNTS:
		var atlas := v.assault_texture(clip)
		check(atlas!=null and atlas.get_size()==Vector2(192*Visual.ASSAULT_COUNTS[clip],192*8),"Atlas dimensions "+clip)
	v.reset()
	check(v._death_textures.is_empty() and v.corpses.is_empty(),"Reset frees optional assets and held corpses")
	print("Assault presentation: ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
