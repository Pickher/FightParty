// A single continuous hull. The two lateral nacelles swing around the narrow
// bridges to the cockpit. Only the lit front collar recoils on each pulse.
void interceptor_pose(inout vec3 p, inout vec3 n, float phase, float walk,
		float shot, float side, float born, float death,
		out float muzzle, out float engine) {
	float outward = sign(p.x);
	float x = abs(p.x);
	float wing = smoothstep(.163, .323, x);
	float active_pod = step(0.0, side * outward) * wing;
	float collar = smoothstep(.245, .358, p.z);
	float lens = 1.0 - smoothstep(.125, .185, length(vec2(x-.541, p.y)));
	float core = smoothstep(.433, .459, p.z) * lens;
	float rim = 1.0 - smoothstep(.016, .037, abs(p.z-.354));
	muzzle = active_pod * shot * max(core, .82*rim);
	float crystal = smoothstep(.398, .451, -p.z) * wing;
	float thrust = (.47 + .41*walk + .09*sin(phase*38.0 + 1.9*outward))
			* smoothstep(.0, .21, born);
	// One engine fails first. The roll of the hull continues past flameout.
	thrust *= 1.0 - smoothstep(.0, .24 + .14*outward, death);
	engine = crystal * thrust;
	p.z -= crystal * (.086*walk + .023*sin(phase*32.0 + outward)) * thrust;
	float kick = 6.75*shot*shot*(1.0-shot);
	p.z -= active_pod * collar * .056 * kick;

	float folded = 1.0 - smoothstep(.035, .89, born);
	float fold = .94*folded - .13*sin(3.141593*born);
	fold += (.083 + .025*sin(phase*4.7)) * (1.0 - walk);
	fold += .36*smoothstep(.08, .62, death)*(1.0 + .55*outward);
	float angle = outward * fold * wing;
	float c = cos(angle);
	float s = sin(angle);
	mat2 hinge = mat2(vec2(c,s), vec2(-s,c));
	vec2 pivot = vec2(.212*outward, .0);
	p.xy = hinge*(p.xy-pivot)+pivot;
	n.xy = hinge*n.xy;
}
