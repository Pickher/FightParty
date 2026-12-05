extends RefCounted
## The deployed markers are rig-space endpoints. Hinges turn in their parent
## frames, so each outboard casting follows an arc about the inboard pin.

class Joint:
	var pivot: Node3D
	var cruise: Transform3D
	var defender: Transform3D

	func seek(stroke: float) -> void:
		var bearing := cruise.basis.slerp(defender.basis, stroke)
		pivot.transform = Transform3D(bearing, cruise.origin.lerp(defender.origin, stroke))

class Nozzle:
	var rig: Node3D
	var trunnion: Node3D
	var cruise: Basis
	var sweep_arc: Quaternion
	var tilt_arc: Quaternion
	var clocking: Basis

	func bind(airframe: Node3D, pivot: Node3D, stop: Node3D, exhaust: Node3D, outboard: Vector3) -> void:
		rig = airframe
		trunnion = pivot
		var to_rig := rig.global_basis.inverse()
		cruise = (to_rig * pivot.global_basis).orthonormalized()
		var defender := (to_rig * stop.global_basis).orthonormalized()
		var bore := (pivot.global_basis.inverse() * exhaust.global_basis.x).normalized()
		# Orient the nozzle about its live trunnion. The wing arm underneath
		# also pitches, so interpolating the nozzle in parent space makes it
		# point into the ground before it has swung out past the fuselage.
		sweep_arc = Quaternion((cruise * bore).normalized(), outboard)
		tilt_arc = Quaternion(outboard, (defender * bore).normalized())
		var untwisted := Basis(tilt_arc) * Basis(sweep_arc) * cruise
		clocking = untwisted.inverse() * defender

	func seek(swing: float, tilt: float) -> void:
		var yaw := Basis(Quaternion.IDENTITY.slerp(sweep_arc, swing))
		var pitch := Basis(Quaternion.IDENTITY.slerp(tilt_arc, tilt))
		# Roll the casting around its own bore as its two trunnions turn.
		var roll := Basis.IDENTITY.slerp(clocking, 0.45 * swing + 0.55 * tilt)
		var carrier := trunnion.get_parent_node_3d()
		trunnion.basis = carrier.global_basis.inverse() * rig.global_basis * pitch * yaw * cruise * roll

var _nozzles: Array[Nozzle] = []
var _joints: Dictionary = {}
var _previous := -1.0

func bind(airframe: Node3D) -> bool:
	const PAIRED := [&"Crown", &"Cheek", &"Engine", &"Wing", &"WingRail", &"Nozzle", &"CradleCheek"]
	const CENTRAL := [&"AftSpine", &"GunLink", &"CannonPitch", &"CannonSlide"]
	for family: StringName in PAIRED + CENTRAL:
		var sections: Array[Joint] = []
		var paired := PAIRED.has(family)
		for side in (["P", "N"] if paired else [""]):
			var key := String(family) + String(side)
			var pivot := airframe.find_child(key, true, false) as Node3D
			var stop := airframe.find_child("Defender" + key, true, false) as Node3D
			if pivot == null or stop == null:
				return false
			if family == &"Nozzle":
				var exhaust := pivot.find_child("Exhaust" + String(side), true, false) as Node3D
				if exhaust == null:
					return false
				var nozzle := Nozzle.new()
				nozzle.bind(airframe, pivot, stop, exhaust, Vector3.BACK if side == "P" else Vector3.FORWARD)
				_nozzles.append(nozzle)
				continue
			var carrier := pivot.get_parent_node_3d()
			var carrier_stop := airframe.find_child("Defender" + String(carrier.name), true, false) as Node3D
			var carrier_frame := carrier_stop.global_transform if carrier_stop != null else carrier.global_transform
			var section := Joint.new()
			section.pivot = pivot
			section.cruise = pivot.transform
			section.defender = carrier_frame.affine_inverse() * stop.global_transform
			sections.append(section)
		_joints[family] = sections
	return true

# Accelerate to working speed, hold it through the stroke, then brake at the
# travel stop. Every pose is a pure function of progress, including the latches.
static func stroke(start: float, finish: float, progress: float) -> float:
	var t := clampf((progress - start) / (finish - start), 0.0, 1.0)
	const RAMP := 0.25
	if t < RAMP:
		return t * t / (2.0 * RAMP * (1.0 - RAMP))
	if t > 1.0 - RAMP:
		return 1.0 - (1.0 - t) * (1.0 - t) / (2.0 * RAMP * (1.0 - RAMP))
	return (t - 0.5 * RAMP) / (1.0 - RAMP)

func _drive(family: StringName, t: float) -> void:
	for joint: Joint in _joints[family]:
		joint.seek(t)

func seek(p: float) -> void:
	if _previous == p:
		return
	_previous = p
	# Lift the cheek plates off the nacelles before swinging the heavy rear
	# yokes. The nozzles tip after the inner bearings have cleared the tail.
	_drive(&"Crown", stroke(0.0, 0.095, p))
	_drive(&"Cheek", stroke(0.025, 0.18, p))
	# The side pods over-open their sockets, then pull back against the
	# stops as the aft assemblies take the load.
	var pod := stroke(0.025, 0.155, p)
	var clearance := 0.32 * pod * (1.0 - stroke(0.175, 0.43, p))
	_drive(&"Engine", pod + clearance)
	var sweep := stroke(0.078, 0.255, p)
	_drive(&"Wing", sweep)
	# The tubes need clearance to tip. Run each outrigger slightly past
	# its hover stop while they are broadside, then draw it back into its
	# sleeve as the nozzles stand up. The sleeve overlaps by 0.24 in hover.
	var extension := stroke(0.09, 0.25, p)
	var clearance_travel := 0.085 * extension * (1.0 - stroke(0.253, 0.375, p))
	for rail: Joint in _joints[&"WingRail"]:
		rail.seek(extension)
		rail.pivot.position += rail.cruise.origin.direction_to(rail.defender.origin) * clearance_travel
	var tilt := stroke(0.25, 0.505, p)
	for nozzle in _nozzles:
		nozzle.seek(sweep, tilt)
	_drive(&"AftSpine", stroke(0.15, 0.48, p))
	# The loaded arm drops first; its wrist counterturns to set the firing
	# angle. Only then does the barrel run along its own guide and seat.
	var carriage := 0.43 * stroke(0.19, 0.435, p) + 0.57 * stroke(0.475, 0.735, p)
	_drive(&"GunLink", carriage)
	_drive(&"CannonPitch", carriage)
	_drive(&"CradleCheek", stroke(0.52, 0.74, p))
	var slide := stroke(0.625, 0.90, p)
	var seat := 0.025 * smoothstep(0.83, 0.90, p) * (1.0 - smoothstep(0.90, 0.97, p))
	_drive(&"CannonSlide", slide + seat)
