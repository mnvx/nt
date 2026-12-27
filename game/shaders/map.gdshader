shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// The scheme of the city in the navigator: the far tiles from above. What a triangle is follows from its color,
// see make_tile in proto/world.py. Navigator.level_of does the same in the script.
// What matters more lies higher, so the slopes of the real ground hide nothing.
uniform vec3 land : source_color = vec3(0.17, 0.19, 0.22);
uniform vec3 wood : source_color = vec3(0.16, 0.26, 0.21);
uniform vec3 water : source_color = vec3(0.13, 0.3, 0.46);
uniform vec3 rail : source_color = vec3(0.42, 0.36, 0.34);
uniform vec3 road : source_color = vec3(0.68, 0.72, 0.77);
uniform vec3 track : source_color = vec3(0.6, 0.5, 0.36);
uniform vec3 gravel : source_color = vec3(0.78, 0.74, 0.62);
uniform vec3 slabs : source_color = vec3(0.95, 0.78, 0.3);
uniform vec3 sett : source_color = vec3(0.7, 0.5, 0.44);
uniform vec3 house : source_color = vec3(0.29, 0.32, 0.37);
uniform vec3 deck : source_color = vec3(0.86, 0.84, 0.76);
varying flat vec3 paint;

bool is(vec3 a, float r, float g, float b) {
	return distance(a, vec3(r, g, b)) < 0.9;
}

void vertex() {
	vec3 c = CUSTOM0.rgb * 255.0;
	float level = 5.0;
	paint = house;
	if (is(c, 84.0, 98.0, 50.0) || is(c, 172.0, 150.0, 116.0)) {
		level = 0.0;
		paint = land;
	} else if (is(c, 58.0, 74.0, 34.0) || is(c, 52.0, 78.0, 28.0)) {
		level = 1.0;
		paint = wood;
	} else if (is(c, 38.0, 58.0, 74.0)) {
		level = 2.0;
		paint = water;
	} else if (is(c, 92.0, 87.0, 82.0)) {
		level = 3.0;
		paint = rail;
	} else if (is(c, 52.0, 52.0, 54.0)) {
		level = 4.0;
		// Roads have round corners at the sides of a tile. A little bigger, they close the gaps between tiles.
		VERTEX.xz = (VERTEX.xz - vec2(100.0, -100.0)) * 1.01 + vec2(100.0, -100.0);
		paint = road;
	} else if (is(c, 104.0, 92.0, 70.0) || is(c, 118.0, 112.0, 100.0) || is(c, 112.0, 112.0, 108.0) || is(c, 88.0, 80.0, 76.0)) {      // soil, gravel, slabs, sett
		level = 3.5;
		paint = is(c, 118.0, 112.0, 100.0) ? gravel : is(c, 112.0, 112.0, 108.0) ? slabs : is(c, 88.0, 80.0, 76.0) ? sett : track;
		VERTEX.xz = (VERTEX.xz - vec2(100.0, -100.0)) * 1.01 + vec2(100.0, -100.0);
	} else if (is(c, 60.0, 60.0, 62.0) || is(c, 120.0, 120.0, 117.0)) {
		level = 6.0;
		paint = deck;
	}
	VERTEX.y = level * 5.0;
}

void fragment() {
	ALBEDO = paint;
}
