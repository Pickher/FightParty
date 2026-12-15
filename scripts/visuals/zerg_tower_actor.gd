extends Node3D
## Art only. Feed local targets (one unit per map cell, +Y up) and a visual
## clock. This actor never picks an enemy, resolves a hit, or starts a cooldown.
const RIG_PATH := "res://assets/models/zerg_tower_cluster/zerg_tower_rig.glb"
const Mount = preload("res://scripts/visuals/zerg_tower_mount.gd")
const Shot = preload("res://scripts/visuals/zerg_tower_shot.gd")
const Rupture = preload("res://scripts/visuals/zerg_tower_rupture.gd")
# Append order of the independent mounts in the four growth stages.
const SLOTS := ["SpineC", "SporeL", "SpineL", "SpineR", "SporeR"]
const UNLOCKED := [0, 1, 2, 4, 5]
const DEATH_TIME := 2.5
const PROJECTILE_SPEED := 20.0

var level := 0
var wreck_age := -1.0
var _time := 0.0
var _base: MeshInstance3D
var _roots: MeshInstance3D
var _mounts: Array[Mount] = []
var _shots: Array[Shot] = []
var _rupture: Rupture

func setup(model: PackedScene, initial_level: int = 1, visual_seed: int = 1) -> bool:
	if model == null or level != 0:
		return false
	var scene := model.instantiate() as Node3D
	if not scene:
		return false
	_base = scene.find_child("TowerBase", true, false) as MeshInstance3D
	if not _base:
		scene.free()
		return false
	_roots = _base.get_node_or_null("TowerRoots")
	if not _roots:
		scene.free()
		return false
	for i in SLOTS.size():
		var mount := Mount.new()
		if not mount.bind(_base, SLOTS[i], visual_seed*257 + i*199):
			_mounts.clear()
			scene.free()
			return false
		_mounts.append(mount)
	add_child(scene)
	set_level(initial_level, false)
	return true

func set_level(next: int, grow: bool = true) -> void:
	if wreck_age >= 0.0:
		return
	next = clampi(next, 1, 4)
	var first := UNLOCKED[level] as int
	level = next
	for i in _mounts.size():
		var mount := _mounts[i]
		if i >= UNLOCKED[level]:
			mount.active = false
			mount.stem.visible = false
			mount.aim(Vector3.INF)
		elif not mount.active:
			mount.emerge(grow, 0.116*maxi(0,i-first))

func _available(slot: int) -> bool:
	return wreck_age < 0.0 and slot >= 0 and slot < _mounts.size() and _mounts[slot].active

func aim(slot: int, target: Vector3) -> void:
	if _available(slot):
		_mounts[slot].aim(target)

func fire(slot: int, target: Vector3, duration: float = -1.0) -> Shot:
	if not _available(slot) or not target.is_finite():
		return null
	var mount := _mounts[slot]
	var launch := _base.transform * mount.discharge(target)
	var bolt: Shot
	for available in _shots:
		if not available.visible:
			bolt = available
			break
	if not bolt:
		bolt = Shot.new()
		add_child(bolt)
		bolt.setup()
		_shots.append(bolt)
	if duration < 0.0:
		duration = Vector2(target.x, target.z).length()/PROJECTILE_SPEED
	bolt.launch(mount.payload.mesh, launch, target, duration, mount.air, mount.tip.position)
	return bolt

# Standalone previews advance the whole rig. The battlefield samples each
# projectile separately on the interpolated attack timeline.
func advance(delta: float, advance_shots: bool = true) -> void:
	if delta <= 0 or not visible or level == 0:
		return
	if advance_shots:
		for shot in _shots:
			if shot.visible:
				shot.advance(delta)
	if wreck_age >= 0.0:
		_collapse(delta)
		return
	_time += delta
	_roots.scale = Vector3(1.0, 1.0 + 0.036*sin(_time*2.48), 1.0)
	for mount in _mounts:
		if mount.active:
			mount.advance(delta)

func start_death() -> void:
	if wreck_age >= 0 or level == 0:
		return
	wreck_age = 0.0
	_rupture = Rupture.new()
	add_child(_rupture)
	_rupture.setup()
	for mount in _mounts:
		if mount.active:
			mount.capture_death()

func _collapse(delta: float) -> void:
	var before := wreck_age
	wreck_age += delta
	_rupture.advance(delta)
	for mount in _mounts:
		if not mount.active:
			continue
		if mount.air and before < mount.rupture_at and wreck_age >= mount.rupture_at and mount.stem.visible:
			var local := mount.stem.transform * mount.head.transform
			_rupture.burst_sac(local * (mount.tip.position*0.52), signf(mount.stem.position.z))
		mount.collapse(wreck_age, self, _rupture)
	if before < 0.85 and wreck_age >= 0.85:
		_rupture.burst_base(Vector3.UP*0.37)
	var sink := smoothstep(0.73, 1.42, wreck_age)
	var spread := 1.0 + 0.14*sin(PI*sink)
	var shrink := 1.0 - 0.994*smoothstep(1.27, 1.95, wreck_age)
	_base.scale = Vector3(spread, 1.0-0.88*sink, spread) * shrink
	_roots.scale = Vector3(1.0+0.13*sink, 1.0-0.31*sink, 1.0+0.13*sink)
	_base.visible = wreck_age < 1.95
	if wreck_age >= DEATH_TIME:
		hide()
