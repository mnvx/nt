shader_type spatial;
// Tall houses of modern cities: the whole wall is one quad, the shader draws the floors and the windows.
// UV is in meters: along the wall and down from the roof. COLOR.a is the look: 1.0 a wall of glass, 0.6 bands of glass, 0.3 a wall with windows.
uniform float windows = 0.0;      // light in the windows at night
varying flat vec4 paint;
varying flat float id;

float rand(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float band(float x, float edge, float w) { return 1.0 - smoothstep(edge - w, edge + w, x); }

void vertex() {
	paint = COLOR;
	id = floor(dot(NORMAL, vec3(7.0, 0.0, 13.0)));
}

void fragment() {
	int look = paint.a > 0.8 ? 0 : paint.a > 0.45 ? 1 : 2;
	vec2 size = look == 0 ? vec2(1.5, 3.8) : look == 1 ? vec2(1.6, 3.6) : vec2(3.4, 3.3);
	vec2 uv = UV / size;
	vec2 w = max(fwidth(uv), vec2(0.0005));
	vec2 f = abs(fract(uv) - 0.5);             // 0 in the middle of a cell, 0.5 at its edge
	vec2 fade = 1.0 - smoothstep(vec2(0.3), vec2(0.9), w);
	vec2 half_ = look == 0 ? vec2(0.475, 0.47) : look == 1 ? vec2(0.48, 0.29) : vec2(0.31, 0.29);
	vec2 in_ = mix(min(half_ * 2.0, vec2(1.0)), vec2(band(f.x, half_.x, w.x), band(f.y, half_.y, w.y)), fade);
	float glass = in_.x * in_.y;
	vec2 cell = floor(uv);
	float far = min(fade.x, fade.y);
	vec3 col = pow(paint.rgb, vec3(2.2));
	vec3 wall = look == 0 ? col * 0.45 + 0.05 : look == 1 ? mix(vec3(0.5), col * 1.6, 0.4) : col;
	if (look == 2) {
		// Every third bay is a balcony: a slab and dark glass behind it.
		float bay = step(0.66, fract(cell.x / 3.0 + 0.01));
		float rail = bay * band(abs(fract(uv.y) - 0.83), 0.15, w.y) * fade.y;
		wall = mix(wall, wall * 0.62, rail);
		wall *= 1.0 - 0.22 * band(abs(fract(uv.y) - 0.97), 0.025, w.y) * fade.y;      // a line between the floors
		vec2 g = abs(vec2(fract(uv.x) - 0.5, fract(uv.y) - 0.5));
		float bars = max(band(abs(g.x - 0.1), 0.008, w.x), max(band(abs(g.x - half_.x + 0.012), 0.012, w.x), band(abs(g.y - half_.y + 0.012), 0.012, w.y))) * far;
		glass *= 1.0 - bars;
		wall = mix(wall, vec3(0.55), bars * in_.x * in_.y);
	}
	vec3 pane = look == 2 ? vec3(0.035, 0.042, 0.05) : col * 0.32;
	pane *= mix(1.0, 0.8 + 0.4 * rand(vec3(cell, id)), far);          // no two panes are the same
	ALBEDO = mix(wall, pane, glass);
	METALLIC = glass * (look == 2 ? 0.2 : 0.75);
	ALBEDO = mix(ALBEDO, col * 0.95, glass * (look == 2 ? 0.0 : 0.6));
	ROUGHNESS = mix(0.8, look == 2 ? 0.12 : 0.09, glass);
	SPECULAR = 0.5;
	// The panes are not quite flat, so the sky breaks in them.
	vec2 bend = (vec2(rand(vec3(cell, id + 1.0)), rand(vec3(cell, id + 2.0))) - 0.5) * 0.02 * glass * far;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(bend.x, bend.y, bend.x, 0.0)).xyz);
	vec2 room = look == 2 ? cell : vec2(floor(cell.x / 3.0), cell.y);
	float lit = step(look == 2 ? 0.72 : 0.74, rand(vec3(room, id + 3.0)));
	vec3 light = look == 2 ? vec3(1.0, 0.68, 0.34) : vec3(1.0, 0.8, 0.55);
	EMISSION = light * glass * mix(0.27, lit * (0.35 + 0.65 * rand(vec3(room, id + 4.0))), far) * windows * (look == 2 ? 0.75 : 0.4);
}
