shader_type spatial;
render_mode cull_disabled;
// Only the portion of the model below the belly is visible during release.
// Keep the plane in world space so this also works under a rotated preview root.
uniform vec4 hatch;
uniform sampler2D paint_map : source_color;
uniform sampler2D panel_map;
uniform sampler2D relief : hint_normal;
uniform sampler2D lamps : source_color, hint_default_black;
varying float exposed;
void vertex() {
	exposed = dot(hatch, MODEL_MATRIX * vec4(VERTEX,1.0));
}
void fragment() {
	if (exposed < 0.0) discard;
	vec3 p = texture(panel_map,UV).rgb;
	ALBEDO = texture(paint_map,UV).rgb * mix(.23,1.,smoothstep(.0,.48,exposed));
	ROUGHNESS = p.g;
	METALLIC = p.b;
	NORMAL_MAP = texture(relief,UV).rgb;
	EMISSION = texture(lamps,UV).rgb;
}
