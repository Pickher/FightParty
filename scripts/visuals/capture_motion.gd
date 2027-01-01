extends RefCounted
## Fraction of the live pull, from attachment (0) to impact (1). The simulation
## owns horizontal displacement. The cup peels away just before the apex.
const LET_GO := .54

static func lift(u: float) -> float:
	if u <= .035 or u >= 1.: return 0.
	if u < LET_GO: return smoothstep(.035,LET_GO,u)
	var fall := (u-LET_GO)/(1.-LET_GO)
	return 1.-fall*fall

# The protection timer starts on contact, unlike the general stun timer
# which may include a longer effect. No caster lookup is needed after launch.
static func progress(unit: Dictionary, sim, alpha: float) -> float:
	var immune: int = unit.get("tongue_immune_until_tick",0)
	if immune<=sim.tick or unit.get("stun_until_tick",0)<=sim.tick: return -1.
	if sim.catalog[unit.kind].layer!="ground": return -1.
	var rule: Dictionary = sim.catalog.assimilator_coroner.skills.capture_tongue
	var rate := float(sim.rules.tick_rate)
	var hit := immune-ceili(rule.immunity_seconds*rate)
	var age: float = (sim.tick+alpha-hit)/rate
	if age<0. or age>=rule.stun_seconds: return -1.
	return age/rule.pull_duration

static func offset(u: float) -> Vector3:
	# Match the oblique projection of the expedition ground rigs.
	return Vector3(0.,.46,-.405)*lift(u)
