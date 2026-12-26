shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
uniform float scroll;
uniform float motion;
uniform float contact;
uniform bool airfield;
uniform float pad_scale;
uniform float toe;
uniform vec2 center;
uniform vec3 boots[3];
uniform vec2 radius;
varying vec2 world;
void vertex(){world=VERTEX.xz;}
float hair(float d,float w){return 1.-smoothstep(w,w+max(.001,fwidth(d)),abs(d));}
void fragment(){
	vec2 p=world;
	vec2 q=p+vec2(0.,scroll);
	float r=length(p);
	float a=atan(p.x,p.y);

	vec3 lo=vec3(.043,.075,.12), hi=vec3(.23,.309,.374);
	vec3 c=mix(lo,hi,exp(-.127*dot(p-vec2(.65,.58),p-vec2(.65,.58))));
	vec2 line=abs(fract(q+.5)-.5);
	c-=vec3(.021,.022,.024)*hair(min(line.x,line.y),.002);
	c+=vec3(.076)*hair(max(line.x,line.y),.012);
	float short_ticks=hair(fract(a*15.27887+.5)-.5,.024)*hair(r-1.508,.012);
	float long_ticks=hair(fract(a*1.90986+.5)-.5,.006)*hair(r-1.508,.039);
	float rim=hair(r-1.46,.002)+.37*hair(r-1.55,.001)+short_ticks+long_ticks;
	c+=vec3(.069,.093,.111)*rim*(1.-motion);
	c+=motion*vec3(.122,.11,.071)*hair(abs(p.x)-1.16,.014)*step(.45,fract(q.y*1.5));
	c+=.003*(fract(sin(dot(FRAGCOORD.xy, vec2(12.9898,78.233)))*43758.5)-.5);
	if(airfield){
		vec2 g=vec2(.25,.21)*(p-vec2(0.,toe));
		c=mix(lo,hi,exp(-.192*dot(g,g)));
		c-=.035*hair(min(line.x,line.y),.007);
		c+=.065*hair(max(line.x,line.y),.036);
		c+=vec3(.145,.103,.048)*hair(abs(p.x)-.96,.026)*step(.28,fract(p.y))*step(p.y,toe);
		c+=vec3(.19,.154,.11)*hair(p.y-toe+.16,.036)*step(abs(p.x),.94);
		float pad=length(p);
		c+=vec3(.13,.159,.17)*(hair(pad-pad_scale*.98,.023)+hair(pad-pad_scale*.94,.047))*step(.25,fract(a*5.09));
		for (int i=0; i<3; i++){
			vec2 delta=p-boots[i].xz;
			c*=1.-.68*exp(-dot(delta,delta)*8.)*(1.-smoothstep(0.,.33,boots[i].y));
		}
	}
	float shade=length((p-center)/radius);
	c*=1.-contact*(.56*exp(-2.1*shade*shade)+.23*exp(-.61*shade*shade));
	c*=1.0-.39*dot((SCREEN_UV-.5)*vec2(1.38,1.1),(SCREEN_UV-.5)*vec2(1.38,1.1));
	ALBEDO=c*.43;
	EMISSION=c*.57;
}
// Use only the warm key as a shadow mask to ground boots and discarded weapons.
void light(){
	if(LIGHT_IS_DIRECTIONAL && LIGHT_COLOR.r>LIGHT_COLOR.b) DIFFUSE_LIGHT+=vec3(ATTENUATION);
}
