shader_type spatial;
// Leaf and grass cards: two-sided, light passes through, wind moves them a little.
render_mode cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float sway = 0.06;
uniform float cut = 0.4;
varying float shade;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * 1.3 + w.x * 0.35 + w.z * 0.27;
	float k = sway * COLOR.a;
	VERTEX += vec3(sin(t) + 0.4 * sin(t * 2.7 + w.y), 0.0, cos(t * 0.8)) * k;
	shade = COLOR.r;
}

void fragment() {
	vec4 c = texture(tex, UV);
	// Mipmaps make thin leaves vanish far away, so the alpha grows with the mip level.
	float lod = max(0.0, textureQueryLod(tex, UV).x);
	ALPHA = clamp(c.a * (1.0 + lod * 0.22), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = cut;
	ALBEDO = c.rgb * tint * shade * 0.8;
	ROUGHNESS = 0.7;
	SPECULAR = 0.25;
	BACKLIGHT = c.rgb * tint * vec3(0.4, 0.46, 0.15);
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
}
