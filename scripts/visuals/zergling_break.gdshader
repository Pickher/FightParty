shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D shell : source_color, filter_linear_mipmap;
uniform float age;
uniform float phase;

varying float plate;
varying float splitting;

vec3 spin(vec3 p, vec3 axis, float angle) {
	float c = cos(angle);
	return p*c+cross(axis,p)*sin(angle)+axis*dot(p,axis)*(1.-c);
}

void vertex() {
	// UV2 is constant across the entire detached limb, wing or section of armour.
	vec2 anchor = 2.*UV2-1.;
	float r = fract(dot(anchor,vec2(17.43,5.79))+.29*phase);
	plate = r;
	vec3 joint = vec3(anchor.x,.48+.17*sin(22.*anchor.x+5.*anchor.y),anchor.y);
	vec2 ray = normalize(anchor + .31*vec2(cos(39.*r), sin(39.*r)));
	float t = max(0., age-.013-.025*r);
	splitting = smoothstep(0.,.12,t);
	float impulse = 2.0+3.46*r;
	float flight = (impulse + sqrt(impulse*impulse + 54.*(joint.y-.072)))/27.;
	float u = min(flight,t);
	float bounce = clamp((t-flight)/.157,0.,1.);
	float h = joint.y + impulse*u - 13.5*u*u + .32*bounce*(1.-bounce);
	float travel = (1.04+1.27*fract(36.57*r))*(1.-exp(-6.5*u))+.18*bounce;
	vec3 axis = normalize(vec3(ray.y,.52-r,-ray.x));
	float angle = (u+.036*bounce)*(9.+13.*fract(7.64*r));
	float fade = 1.-smoothstep(.49+.24*r,.88+.23*r,t);
	float size = (1.-.40*splitting)*fade;
	vec3 offset = spin(VERTEX-joint,axis,angle);
	VERTEX = vec3(anchor.x+travel*ray.x,h*fade,anchor.y+travel*ray.y) + size*offset;
	VERTEX.y = max(.002,VERTEX.y);
	NORMAL = spin(NORMAL,axis,angle);
}

void fragment() {
	vec3 color = texture(shell,UV).rgb;
	if (!FRONT_FACING) color = vec3(.31,.018,.052);
	color = mix(color,vec3(.26,.009,.031),splitting*(.21+.26*plate));
	float flash = smoothstep(.0,.022,age)*(1.-smoothstep(.028,.101,age));
	ALBEDO = color*(1.-.32*splitting);
	ROUGHNESS = .5;
	EMISSION = .19*color + vec3(.88,.122,.023)*flash;
}
