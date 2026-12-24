shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// The gold organs stay lit as a sweep passes from the rear eye to the brow.
// Keep the borrowed single texture dark enough for external lights to model it.
uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform float focus;
uniform float sweep;
uniform float age;
uniform float seed;
uniform float floor_y;
varying vec3 local_pos;

vec3 spin(vec3 offset, vec3 axis, float angle) {
	float c = cos(angle);
	return offset*c + cross(axis,offset)*sin(angle) + axis*dot(axis,offset)*(1.-c);
}

void vertex() {
	local_pos = VERTEX;
	if (age >= 0.) {
		// UV2 is constant on each plate. The bound claw's three links
		// depart in one piece while the tendrils curl under their own weight.
		vec2 p = UV2*2.-1.;
		float hash = fract(dot(p,vec2(34.33,19.67))+seed*.88);
		bool lower = abs(p.x) > .164 && p.y > .12 && p.y < .404;
		bool rope = p.y < -.20 && abs(p.x) < .325;
		float level = lower ? .678 : (rope ? .72 : 1.49);
		if (p.y > .54) level = 1.12;
		vec3 pivot = vec3(p.x,level,p.y);
		vec2 ray = normalize(p+.041*vec2(sin(17.*hash),cos(11.*hash)));
		float t = max(0., age-.017-.063*hash);
		float launch = (.47+hash*1.57)*(lower || rope ? .46 : 1.);
		float span = (launch + sqrt(launch*launch + 17.*(level-floor_y-.13)))/8.5;
		float u = min(t,span);
		float hit = clamp((t-span)/.171,0.,1.);
		float boost = smoothstep(.0,.23,t);
		float fade = smoothstep(.61+.21*hash,1.14+.18*hash,t);
		vec3 axis = normalize(vec3(ray.y,1.25-2.5*hash,-ray.x));
		float angle = (u+.068*hit)*(4.+9.1*hash);
		vec3 offset = spin(VERTEX-pivot,axis,angle)*((1.-.36*boost)*(1.-fade));
		offset.y *= 1.-.64*smoothstep(span-.1,span+.10,t);
		VERTEX = pivot+offset;
		VERTEX.xz += ray*(.41+.823*hash)*(1.-exp(-6.4*u)+.058*hit);
		VERTEX.y += launch*u-4.25*u*u+.32*hit*(1.-hit);
		VERTEX.y = max(floor_y,VERTEX.y);
		NORMAL = spin(NORMAL,axis,angle);
	}
}

void fragment() {
	vec3 color = texture(pigment,UV).rgb;
	if (!FRONT_FACING) color = vec3(.19,.015,.056);
	float iris = smoothstep(.27,.76,color.r)*smoothstep(.115,.45,color.g)*smoothstep(.04,.23,color.g-color.b);
	iris *= smoothstep(1.23,1.50,local_pos.y);
	float scan = pow(max(0.,cos(sweep-local_pos.z*4.4)),5.);
	float charge = focus*(.59+.74*scan);
	float flood = (1.-smoothstep(.02,.19,age))*smoothstep(.0,.02,age);
	float alive = 1.-smoothstep(.0,.13,age);
	ALBEDO = color*(.79+.14*alive);
	EMISSION = color*.153 + vec3(1.,.42,.038)*iris*(.24+charge*1.6)*alive;
	EMISSION += smoothstep(1.45,1.81,local_pos.y)*color*charge*.73*alive;
	EMISSION += vec3(.52,.026,.076)*flood;
	ROUGHNESS = mix(.64,.28,iris);
	METALLIC = .04;
}
