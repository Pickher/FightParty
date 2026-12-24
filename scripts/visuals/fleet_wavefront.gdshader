shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Along each ray the X axis follows both sockets in 3D. Rotate just the
// cross-section into the camera so elevation never thins it to a hairline.
varying flat vec4 params;
void vertex() {
	params = INSTANCE_CUSTOM;
	vec3 axis = MODELVIEW_MATRIX[0].xyz;
	vec3 across = vec3(-axis.y, axis.x, 0.);
	if (dot(across,across) < 1e-8) across = vec3(0.,1.,0.);
	vec3 v = MODELVIEW_MATRIX[3].xyz + VERTEX.x*axis;
	v += VERTEX.y * normalize(across) * length(MODELVIEW_MATRIX[1].xyz);
	POSITION = PROJECTION_MATRIX*vec4(v,1.);
}

float filament(float d, float r) {
	return 1.-smoothstep(r*.22,r+min(.06,fwidth(d)*.64),abs(d));
}

// Two oppositely wound filaments enclose the white-hot column. Faster
// compression fronts and small irregular arcs run outwards underneath them.
vec3 column(float x, float y, float t, float phase) {
	float f = x*params.w;
	float front = .5+.5*cos(f*5.8-t*18.+phase);
	float envelope = smoothstep(0.,.20,x)*(1.-smoothstep(.81,1.,x));
	float knot = exp(-68.*pow(abs(x-t*1.47),2.));
	float coil = sin(f*6.2-t*14.+phase);
	float wave = (.21+.06*front+.095*knot)*envelope*coil;
	float crack = (.045*sin(f*47.-t*26.)+.072*sin(f*17.+t*18.))*envelope;
	float glow = exp(-abs(y)*3.8);
	float width = (.116+.055*front+.17*knot)*(1.-.78*t);
	vec3 light = vec3(.037,.21,1.1)*glow*(.99+.63*front+1.8*knot);
	light += vec3(.10,.86,1.)*filament(y,width*1.47);
	light += vec3(1.,1.,1.)*filament(y,width*.68);
	light += vec3(.055,.53,1.)*filament(abs(y)-abs(wave),.04)*envelope;
	light += vec3(.34,.22,1.)*filament(y+wave*1.53+crack,.025)*envelope;
	light += vec3(.25,.67,1.)*filament(y-wave*1.41+crack*.74,.022)*envelope;
	return light*(1.-smoothstep(.23,1.,t));
}

vec3 lance(float x, float y, float t, float phase) {
	// The tip is locked to the sampled path. A pair of curved, dark-gold
	// prongs surrounds the core and opens towards the wake.
	float a = (x-.60)*2.55;
	float d = abs(y);
	float w = max(0.,1.-abs(a)*1.44);
	float shine = exp(-3.2*length(vec2(a*.72,y)));
	float wing = .37*sin(clamp((.45-a)*2.05,0.,3.14159));
	float mask = smoothstep(-1.1,-.34,a)*(1.-smoothstep(.26,.48,a));
	float thread = sin(6.*a+phase+t*17.)*.19*mask;
	vec3 light = vec3(1.,.22,.013)*shine*1.45;
	light += vec3(1.,.54,.035)*filament(y,.245*w)*w;
	light += vec3(.98,1.,.81)*filament(y,.16*w)*sqrt(w);
	light += vec3(.99,.55,.068)*filament(d-wing,.067)*mask;
	light += vec3(.95,.26,.023)*filament(y-thread,.04)*mask;
	light += vec3(1.,.83,.37)*exp(-22.*abs(a-.08)-3.*d);
	return light;
}

vec3 burst(vec2 p, float t, float phase, bool gold) {
	float r = length(p);
	float a = atan(p.y,p.x+.00001);
	float radius = .08+.83*(1.-pow(1.-t,3.));
	float ripple = abs(r-radius);
	float segments = pow(.5+.5*sin(6.*a+phase+3.*t),2.);
	float line = filament(ripple,.019+.018*(1.-t));
	float corona = exp(-ripple*13.);
	float star = pow(abs(cos(3.*a+phase)),26.);
	vec3 hue = gold ? vec3(1.,.35,.033) : vec3(.036,.45,1.);
	vec3 rim = gold ? vec3(1.,.91,.35) : vec3(.32,.95,1.);
	vec3 light = hue*(corona*.59+exp(-4.8*r)*1.5);
	light += rim*line*(.24+.83*segments);
	light += rim*star*(1.-smoothstep(.08,.92,r))*(1.-t);
	light += vec3(1.,1.,.91)*exp(-r*7.)*2.9*(1.-t);
	return light*(1.-smoothstep(.14,1.,t));
}

void fragment() {
	float t = params.y;
	float y = UV.y*2.-1.;
	vec3 light;
	if (params.x < .5) {
		light = column(UV.x,y,t,params.z);
	} else if (params.x < 1.5) {
		light = lance(UV.x,y,t,params.z);
	} else {
		light = burst(vec2(UV.x*2.-1.,y),t,params.z,params.x>2.5);
	}
	float peak = max(light.r,max(light.g,light.b));
	ALPHA = clamp(peak,0.,1.);
	ALBEDO = light / max(.001,ALPHA);
}
