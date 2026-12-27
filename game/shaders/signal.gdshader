shader_type spatial;
// Lenses of traffic lights. They switch by themselves: the color of a vertex holds
// r: the lens (0 red, 1 yellow, 2 green, 3 red man, 4 green man) / 8, g: which of the two directions of the crossroads, b: the shift of its clock.
uniform float power = 2.6;
const float CYCLE = 60.0;
varying flat vec3 what;

void vertex() {
	what = COLOR.rgb;
}

float line(vec2 p, vec2 a, vec2 b, float r) {
	vec2 d = b - a;
	return length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0)) - r;
}

void fragment() {
	int lens = int(what.r * 8.0 + 0.5);
	bool man = lens > 2;
	// People go while the cars of the same road stand.
	float other = man ? 1.0 - step(0.5, what.g) : step(0.5, what.g);
	float t = mod(TIME + floor(what.b * 255.0 + 0.5) - other * 30.0, CYCLE);
	float blink = step(0.5, fract(t));
	float on;
	if (lens == 0) on = step(29.0, t);
	else if (lens == 1) on = max(step(26.0, t) * step(t, 29.0), step(58.0, t));
	else if (lens == 2) on = t < 23.0 ? 1.0 : t < 26.0 ? blink : 0.0;
	else if (lens == 3) on = step(24.0, t);
	else on = t < 21.0 ? 1.0 : t < 24.0 ? blink : 0.0;
	vec3 col = lens == 0 || lens == 3 ? vec3(1.0, 0.03, 0.015) : lens == 1 ? vec3(1.0, 0.42, 0.01) : vec3(0.02, 0.9, 0.35);
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float px = fwidth(p.x) + fwidth(p.y);
	float disc = length(p) - 0.94;
	float shape = disc;
	if (man) {
		float body = min(length(p - vec2(0.0, 0.66)) - 0.17, line(p, vec2(0.0, 0.3), vec2(0.0, -0.1), 0.17));
		if (lens == 3) shape = min(body, min(line(p, vec2(-0.1, -0.1), vec2(-0.1, -0.78), 0.1), line(p, vec2(0.1, -0.1), vec2(0.1, -0.78), 0.1)));
		else shape = min(min(body, line(p, vec2(0.0, 0.3), vec2(0.42, -0.02), 0.08)), min(min(line(p, vec2(0.0, 0.3), vec2(-0.42, 0.0), 0.08), line(p, vec2(0.0, -0.1), vec2(0.36, -0.78), 0.1)), line(p, vec2(0.0, -0.1), vec2(-0.36, -0.78), 0.1)));
	}
	float inside = 1.0 - smoothstep(-px, px, disc);
	float lit = 1.0 - smoothstep(-px, px, shape);
	// Light diodes, only where they are larger than a pixel.
	float dots = smoothstep(0.55, 0.25, length(fract(p * 7.0) - 0.5));
	dots = mix(0.35 + dots, 0.8, smoothstep(0.04, 0.12, px));
	ALBEDO = mix(vec3(0.012), man ? vec3(0.02) : col * 0.05 + 0.01, inside);
	ROUGHNESS = 0.35;
	EMISSION = col * lit * on * dots * power;
}
