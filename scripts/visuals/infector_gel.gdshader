shader_type spatial;
render_mode cull_disabled;
uniform bool stream;
uniform float age;
varying vec3 local;
void vertex() {
	local = VERTEX;
	float w = sin(4.0*VERTEX.x + 3.5*VERTEX.y - age*21.0) * cos(3.6*VERTEX.z + 12.0*age);
	if (!stream) VERTEX *= 1. + .082*w;
}
void fragment() {
	float facing = max(0.,dot(VIEW,NORMAL));
	float glint = pow(1.-facing,2.5);
	float swirl = sin(local.y*7.+age*10.+cos(local.z*9.+local.x*2.));
	if (stream) swirl = sin(57.*(UV.x-age/.42)+2.7*UV.y+sin(100.*(UV.x-age/.42)));
	vec3 acid = mix(vec3(.04,.34,.035),vec3(.67,.94,.055),.28+.46*facing+.17*swirl);
	ALBEDO = acid*.54;
	EMISSION = acid*.68 + vec3(.34,.72,.11)*glint;
	ROUGHNESS = .24;
	SPECULAR = .33;
}
