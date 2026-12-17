shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Only bound after the fatal hit. UV2 identifies the source triangles of
// each fragment even as skinning finishes the final partial wing stroke.
uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float age;
uniform float fall_time;
uniform float handedness;
uniform float floor_y;
uniform float fade_time;

mat3 rotate_about(vec3 axis, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	vec3 r = axis * (1. - c);
	return mat3(axis.x*r + vec3(c, axis.z*s, -axis.y*s),
				axis.y*r + vec3(-axis.z*s, c, axis.x*s),
				axis.z*r + vec3(axis.y*s, -axis.x*s, c));
}

void vertex() {
	vec2 p = 2.*UV2-1.;
	float side = sign(p.x);
	bool wing = abs(p.x) > .4;
	bool horn = !wing && abs(p.x) > .16;
	bool barb = p.y > .31;
	bool stem = p.y < -.14;
	// A heavy central carapace with lighter fragments pitched outward.
	float span = fall_time;
	float height = .97;
	float kick = .52;
	float rest = .207;
	float twist = 5.04;
	vec2 push = vec2(.16*handedness,.21);
	vec3 axis = vec3(.8,.36,handedness);
	if (horn) {
		height = 1.23;
		span += .046*side;
		kick = 1.37;
		twist = 10.6;
		rest = .071;
		push = vec2(.776*side,-.85);
		axis = vec3(-side,.72,1.);
	} else if (barb || stem) {
		height = barb ? .29 : .34;
		span -= barb ? .065 : .135;
		kick = barb ? 1.27 : .68;
		twist = barb ? 7.2 : 5.92;
		rest = .144;
		push = barb ? vec2(-.34*handedness,.879) : vec2(.24*handedness,-.84);
		axis = vec3(-1.,1.,-.71*handedness);
	} else if (wing) {
		// Lower inertia, higher drag. One wing catches the air for longer.
		float windward = side*handedness;
		height = 1.;
		span += .19 + .07*windward;
		kick = 1.04+.27*windward;
		rest = .097;
		push = vec2(side*(1.035+.093*windward),side*(.85+.117*handedness));
		p.x = .722*side;
	}
	float u = min(1.,age/span);
	float bounce = clamp((age-span)/.173,0.,1.);
	float slide = 1.-pow(1.-u,3.)+.072*bounce;
	float arc = u*(1.-u);
	vec3 pivot = vec3(p.x,height,p.y);
	vec3 center = pivot;
	center.xz += push*slide;
	center.y = mix(height,floor_y+rest,u*u)+kick*arc+.47*bounce*(1.-bounce);
	mat3 rotation;
	if (wing) {
		float bank = side*(6.2831853*(u+.45*arc)+.31*sin(13.*u)*arc);
		float yaw = side*(1.34+.33*handedness)*(u+.51*arc+.09*bounce);
		float pitch = 2.54*arc*sin(9.*u+side);
		rotation = rotate_about(vec3(0,1,0),yaw)*rotate_about(vec3(1,0,0),pitch)
				 * rotate_about(vec3(0,0,1),bank);
		center.xz += .59*arc*vec2(sin(12.*u+side),cos(10.*u));
	} else {
		rotation = rotate_about(normalize(axis),twist*(u+.33*arc+.064*bounce));
	}
	float size = 1.-smoothstep(span+.107,fade_time-.073*(1.-side),age);
	vec3 local = rotation*(VERTEX-pivot);
	local.y *= 1.-(wing ? .435 : .276)*smoothstep(.91,1.,u);
	VERTEX = center+local*size;
	VERTEX.y = max(floor_y,VERTEX.y);
	NORMAL = rotation*NORMAL;
	TANGENT = rotation*TANGENT;
	BINORMAL = rotation*BINORMAL;
}

void fragment() {
	vec3 color = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	if (!FRONT_FACING) color = vec3(.19,.012,.065);
	ALBEDO = color*(1.-.38*smoothstep(.12,1.3,age));
	EMISSION = vec3(.28,.012,.07)*(1.-smoothstep(.005,.11,age));
	ROUGHNESS = max(.37,orm.g);
	METALLIC = orm.b*.55;
	NORMAL_MAP = texture(relief,UV).rgb;
}
