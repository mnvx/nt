shader_type spatial;
// One layer of the ground. The shapes come from the mesh, so all edges are sharp.
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float scale = 0.4;
uniform vec3 tone = vec3(0.2);
uniform float tone_mix = 0.5;
uniform float bright = 1.0;
uniform float is_grass = 0.0;
uniform float patched = 0.0;
uniform float calm = 0.0;     // takes the grain out of the asphalt
varying vec3 wp;

void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wp.xz;
	float big = texture(noise, p * 0.013).r;
	float mid = texture(noise, p * 0.09).r;
	vec3 tex = texture(albedo_map, p * scale).rgb;
	// The second scale hides the repeat of the texture far away.
	tex = mix(tex, texture(albedo_map, p * scale * 0.19).rgb, 0.4);
	float luma = dot(tex, vec3(0.3, 0.6, 0.1));
	float flat_luma = dot(textureLod(albedo_map, p * scale, 12.0).rgb, vec3(0.3, 0.6, 0.1));
	vec3 col = mix(tex, tone * luma / max(flat_luma, 0.01), tone_mix) * bright;
	col = mix(col, tone * bright, calm);
	col *= mix(0.72, 1.08, mid);
	col *= mix(1.0, mix(0.8, 1.25, big), is_grass);
	float patches = smoothstep(0.56, 0.6, texture(noise, p * vec2(0.021, 0.034) + 0.3).r);
	col *= mix(1.0, 0.76, patches * patched);
	ALBEDO = col;
	ROUGHNESS = mix(0.75, 0.95, mid);
	SPECULAR = 0.35;
	NORMAL_MAP = texture(normal_map, p * scale).rgb;
}
