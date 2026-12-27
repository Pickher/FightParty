shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
uniform vec3 boots[3];
uniform vec3 fourth_boot=vec3(0.,60.,0.);
uniform float scroll=0.;
uniform float destination=0.;
uniform vec3 carrier;
uniform vec3 cargo;
uniform float opacity;
varying vec2 p;
void vertex(){ p=(MODEL_MATRIX*vec4(VERTEX,1.)).xz; }
float band(float d,float radius){ return 1.-smoothstep(radius,radius+max(.003,fwidth(d)),abs(d)); }
float contact(vec3 origin,vec2 r) {
	vec2 d=(p-origin.xz)/r;
	return exp(-dot(d,d)*2.) * (1.-smoothstep(.0,1.25,origin.y));
}
void fragment(){
	vec2 q=(p+vec2(0.,scroll))/2.;
	vec2 f=abs(fract(q+.5)-.5);
	float seams=band(min(f.x,f.y),.0027);
	float bolts=band(length(f-vec2(.046)),.009);
	float grain=fract(sin(dot(floor(q),vec2(4.45,91.5487)))*2754.242);
	vec3 c=mix(vec3(.085,.138,.19),vec3(.215,.284,.34),exp(-.021*p.x*p.x));
	c+=vec3((grain-.5)*.015)+vec3(.031)*bolts-vec3(.049)*seams;
	c=mix(c,c*vec3(.73,1.05,1.09),destination);
	float lane=abs(p.x)-3.82;
	float curb=band(lane,.044)+.4*band(lane-.22,.015);
	c=mix(c,vec3(.86,.535,.23),.6*curb);
	c+=vec3(.22,.24,.245)*band(lane+.23,.056)*step(.88,fract(q.y));
	c+=vec3(.06,.115,.13)*band(lane-1.16,.81)*step(.6,fract(q.y*1.004+p.x*.59));
	c+=vec3(.2,.51,.63)*band(lane-.55,.068)*step(.92,fract(q.y*.5));
	c+=vec3(.19,.21,.22)*band(abs(p.x)-2.8,.40)*band(abs(fract(q.y/4.+.50)-.5)-.021,.004);
	float r=length(vec2(p.x,mod(2.*q.y+16.,32.)-16.));
	float ring = band(r-3.06,.03) + band(r-3.21,.009);
	c+=vec3(.21,.224,.23)*ring*step(.28,fract(atan(p.y,p.x)*1.91+.12));
	vec2 v=(p-carrier.xz)/vec2(2.88,4.);
	c*=1.-opacity*exp(-dot(v,v)*1.65);
	c*=1.-.81*contact(cargo,vec2(2.05,2.71));
	for (int i=0;i<3;i++){
		c*=1.-.76*contact(boots[i],vec2(.535,.45));
	}
	c*=1.-.76*contact(fourth_boot,vec2(.535,.45));
	c*=1.-.52*dot((SCREEN_UV-.5)*vec2(1.31,1.),(SCREEN_UV-.5)*vec2(1.31,1.));
	c=mix(c,vec3(.033,.062,.104),smoothstep(14.,39.,abs(p.x)));
	ALBEDO=c*.38;
	EMISSION=c*.62;
}
void light(){
	if(LIGHT_IS_DIRECTIONAL && LIGHT_COLOR.r>LIGHT_COLOR.b) DIFFUSE_LIGHT+=vec3(ATTENUATION);
}
