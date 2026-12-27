shader_type spatial;
render_mode cull_disabled;
// Far tiles: plain colors, and drawn windows on the walls of houses.
uniform float windows = 0.0;      // light in the windows at night
uniform float hide_near = 0.0;    // the horizon goes under the ground closer than this, or it shows inside arches and niches
varying vec3 wp;
varying vec4 paint;

float rand(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	paint = CUSTOM0;
	if (distance(wp.xz, CAMERA_POSITION_WORLD.xz) < hide_near) {
		VERTEX.y -= 300.0;
	}
}

void fragment() {
	vec3 n = normalize(cross(dFdy(wp), dFdx(wp)));
	n *= sign(dot(n, CAMERA_POSITION_WORLD - wp));
	vec3 col = pow(paint.rgb, vec3(2.2));
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	if (paint.a < 0.35 && abs(n.y) < 0.4) {
		// Towers of glass: thin lines between the floors, the sky in the rest.
		vec2 uv = vec2(dot(wp.xz, normalize(vec2(n.z, -n.x))) / 4.5, wp.y / 3.8);
		vec2 w = fwidth(uv);
		float fade = 1.0 - smoothstep(0.35, 0.9, max(w.x, w.y));
		float line = mix(0.12, smoothstep(0.42 - w.y, 0.42 + w.y, abs(fract(uv.y) - 0.5)), fade);
		float lit = step(0.74, rand(vec3(floor(uv), floor(n.x * 3.0))));
		col = mix(col, col * 0.45 + 0.05, line);
		METALLIC = 0.65 * (1.0 - line);
		ROUGHNESS = 0.14;
		SPECULAR = 0.5;
		EMISSION = vec3(1.0, 0.8, 0.55) * (1.0 - line) * mix(0.17, lit * 0.65, fade) * windows * 0.45;
	} else if (paint.a < 0.6 && abs(n.y) < 0.4) {
		// Walls with windows: 3.2 m wide bays, 2.8 m high levels.
		vec2 uv = vec2(dot(wp.xz, normalize(vec2(n.z, -n.x))) / 3.2, wp.y / 2.8);
		vec2 w = fwidth(uv);
		vec2 f = abs(fract(uv) - 0.5);
		vec2 in_ = 1.0 - smoothstep(vec2(0.24, 0.26) - w, vec2(0.24, 0.26) + w, f);
		float glass = in_.x * in_.y;
		float fade = 1.0 - smoothstep(0.35, 0.9, max(w.x, w.y));
		glass = mix(0.25, glass, fade);
		float lit = step(0.72, rand(vec3(floor(uv), floor(n.x * 3.0))));
		col = mix(col, vec3(0.03, 0.035, 0.045), glass * 0.85);
		EMISSION = vec3(1.0, 0.72, 0.4) * glass * mix(0.28, lit, fade) * windows;
	} else if (paint.a < 0.9) {
		// Woods: uneven color, so they do not look like a table.
		float r = rand(floor(wp * vec3(0.25, 0.4, 0.25)));
		col *= mix(0.65, 1.25, mix(0.5, r, 1.0 - smoothstep(150.0, 900.0, length(VERTEX))));
	}
	ALBEDO = col;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
