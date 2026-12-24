extends RefCounted
## Local +Z points down the flight path. Both sockets are on the +X nacelle.
## Mirror the X coordinate for the other side before applying the model pose.
const MUZZLE := Vector3(.541, 0., .475)
const EXHAUST := Vector3(.541, 0., -.626)


# Position is an offset in source mesh units. The owner supplies the actual
# path, timeline and projection, even through a turn or a change of target.
static func pose(heading: float, roll: float, phase: float, moving: float,
		shot: float, born: float, death: float) -> Transform3D:
	var course := Basis(Vector3.UP, PI*.5 - heading)
	var launch := 1. - smoothstep(.0, .86, born)
	var surge := sin(born * PI) * (1. - death)
	var idle := (1. - moving) * (1. - death)
	var pitch := .085*moving + .21*absf(roll) + .045*idle*sin(phase*3.4)
	# Nose comes up on launch and recoils briefly on each pulse.
	pitch += -.38*launch + .16*surge - .093*shot
	var bank := roll + .053*sin(phase*4.7)*idle
	var rise := .073*idle*sin(phase*3.4 - .65) - .19*absf(roll) - .39*launch + .16*surge
	# A failed thruster pulls the hull into a tightening corkscrew.
	var spin := death * death
	bank += .71*death + 4.9*spin
	pitch += 1.32*smoothstep(.05, .94, death)
	var offset := Vector3(-.41*spin, rise - 2.25*spin, -.048*shot + .97*death)
	var frame := course * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, bank)
	return Transform3D(frame, course * offset)
