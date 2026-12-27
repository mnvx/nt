shader_type spatial;
// The walls of a flat: wallpaper in rolls, paint or tiles. UV are meters along the wall and down from the floor (MeshBuilder).
// pattern: 0 paint, 1 stripes, 2 small flowers, 3 diamonds, 4 damask, 5 checks, 6 tiles.
// age: 0 new, 1 old: faded, stained, seams apart, torn pieces at the floor and the ceiling show the plaster.
uniform vec3 base : source_color = vec3(0.85, 0.8, 0.7);
uniform vec3 ink : source_color = vec3(0.6, 0.5, 0.4);
uniform int pattern = 0;
uniform float age = 0.0;
uniform float seed = 0.0;
uniform float scale = 1.0;             // of the picture
uniform float high = 2.6;              // the ceiling

const float ROLL = 0.53;
const vec3 PLASTER = vec3(0.78, 0.76, 0.72);

float hash(vec2 p) { return fract(sin(dot(p + seed, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return noise(p) * 0.55 + noise(p * 2.1) * 0.3 + noise(p * 4.3) * 0.15; }

// How much ink a point of the picture has, 0..1. p: meters inside a roll, with the drop of the pattern.
float picture(vec2 p) {
	p /= scale;
	if (pattern == 1) {
		float x = fract(p.x / 0.0883);
		return smoothstep(0.02, 0.05, x) * (1.0 - smoothstep(0.32, 0.35, x)) + 0.5 * smoothstep(0.6, 0.62, x) * (1.0 - smoothstep(0.66, 0.68, x));
	}
	if (pattern == 2) {
		vec2 c = vec2(0.0883, 0.11);
		vec2 q = p / c;
		vec2 cell = floor(q);
		q = fract(q + vec2(mod(cell.y, 2.0) * 0.5, 0.0)) - 0.5;
		float r = length(q);
		float a = atan(q.y, q.x);
		float petal = 0.28 + 0.1 * cos(a * 5.0);
		return (1.0 - smoothstep(petal - 0.03, petal, r)) * (0.6 + 0.4 * step(r, 0.08));
	}
	if (pattern == 3) {
		vec2 q = fract(p / vec2(0.1325, 0.18)) - 0.5;
		float d = abs(q.x) * 1.36 + abs(q.y);
		return smoothstep(0.43, 0.46, d) * (1.0 - smoothstep(0.49, 0.52, d)) + (1.0 - smoothstep(0.06, 0.09, d)) * 0.7;
	}
	if (pattern == 4) {
		vec2 q = p / vec2(0.265, 0.36);
		vec2 f = fract(q) - 0.5;
		f.x = abs(f.x);
		float v = sin(f.x * 18.0 + sin(f.y * 12.0) * 1.5) * cos(f.y * 14.0 - f.x * 6.0);
		float shape = 1.0 - smoothstep(0.32, 0.36, length(f * vec2(1.4, 1.0)));
		return smoothstep(0.35, 0.55, v) * shape * 0.8;
	}
	if (pattern == 5) {
		vec2 q = floor(p / 0.0662);
		return mod(q.x + q.y, 2.0) * 0.55;
	}
	return 0.0;
}

void fragment() {
	vec2 uv = vec2(UV.x, -UV.y);       // meters along, meters up
	vec3 col;
	float rough = 0.85;
	if (pattern == 6) {
		vec2 t = fract(uv / 0.2);
		float grout = step(t.x, 0.03) + step(t.y, 0.03);
		vec2 cell = floor(uv / 0.2);
		col = mix(base * mix(0.94, 1.04, hash(cell)), vec3(0.62, 0.6, 0.57), clamp(grout, 0.0, 1.0));
		col *= 1.0 - age * 0.25 * fbm(uv * 3.0);
		rough = mix(0.15, 0.9, clamp(grout, 0.0, 1.0));
	} else if (pattern == 0) {
		col = base * mix(0.95, 1.03, fbm(uv * 6.0));
		col = mix(col, col * vec3(0.92, 0.88, 0.8), age * fbm(uv * 1.3));
	} else {
		float strip = floor(uv.x / ROLL);
		float fx = fract(uv.x / ROLL);
		vec2 p = vec2(fx * ROLL, uv.y + mod(strip, 2.0) * 0.18 * scale);      // the half drop of the next roll
		col = mix(base, ink, picture(p));
		// Old paper: yellow and pale, stains, dirt at the bottom.
		vec3 faded = mix(col, vec3(dot(col, vec3(0.3, 0.6, 0.1))) * vec3(1.05, 0.98, 0.82), 0.45);
		col = mix(col, faded, age);
		col *= 1.0 - age * 0.22 * smoothstep(0.55, 0.8, fbm(uv * 0.9 + 3.0));
		col *= 1.0 - age * 0.15 * (1.0 - smoothstep(0.0, 0.35, uv.y));
		// The seams between rolls: a dark line, wider on old paper, the edges lift and go lighter.
		float d = min(fx, 1.0 - fx) * ROLL;
		float seam = 1.0 - smoothstep(0.0, 0.0012 + age * 0.0025, d);
		float lift = age * (1.0 - smoothstep(0.0, 0.012, d)) * smoothstep(0.55, 0.75, noise(vec2(strip * 3.1, uv.y * 2.0)));
		col = mix(col, col * 0.6, seam * (0.4 + age * 0.4));
		col = mix(col, col * 1.12, lift * 0.6);
		// Torn pieces at the seams, more at the floor and under the ceiling, and some in the middle of old walls.
		float edge = max(1.0 - smoothstep(0.0, 0.25, uv.y), 1.0 - smoothstep(0.0, 0.3, high - uv.y));
		float torn_seam = (1.0 - smoothstep(0.0, 0.03 + 0.05 * noise(vec2(strip, uv.y * 7.0)), d)) * edge;
		float torn_spot = smoothstep(0.82, 0.86, fbm(uv * 2.2 + 7.0)) * (0.3 + edge);
		float tear = step(1.0 - age * 0.9, max(torn_seam * hash(vec2(strip, floor(uv.y * 3.0))), torn_spot * 0.95)) * step(0.35, age);
		col = mix(col, PLASTER * mix(0.85, 1.0, fbm(uv * 9.0)), tear);
		rough = mix(0.8, 0.95, tear);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
}
