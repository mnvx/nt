class_name Yard
extends Node3D
## The game: the player, the car, light and quality. The city itself is in World and Tile,
## and its shapes come from game/data, which proto/world.py makes from open maps.
## World axes: X east, Y up, Z south. The origin and the start are in game/cities/<city>.json.

const TIMES := ["Утро", "День", "Вечер", "Ночь"]
const QUALITY := ["", "1 Плавно", "2 Красиво", "3 Максимум"]

var game: Game                     # has the menu
var mats := {}
var world := World.new()
var env := Environment.new()
var sky := PanoramaSkyMaterial.new()
var sun := DirectionalLight3D.new()
var cam := Camera3D.new()
var cars: Array[Car] = []
var car: Car                    # the one the player drives, or drove last
var walker: Walker
var hud := Label.new()
var time_of_day := 2
var quality := 2
var in_car := false
var _apart := 0.0               # s, until the walker and the car can touch again
var cam_mode := 0
var cam_slope := 0.0            # the slope of the road under the car, smoothed, minus is downhill
var look := Vector2.ZERO
var look_idle := 9.0
var show_help := true
var sound: Node                    # the sounds of the car, also only in a real game
var music: Node                    # only in a real game, not in tests
var navigator: Node                # the map in the corner and on the full screen
var _watch := 0.0               # s, until the next look for staircases near the player
var frame_times := PackedFloat32Array()
var stats := ""
var shot := false
var rng := RandomNumberGenerator.new()

static func axis(neg: Key, pos: Key) -> float:
	return float(Input.is_physical_key_pressed(pos)) - float(Input.is_physical_key_pressed(neg))

# --- Terrain -------------------------------------------------------------

static func ground_y(x: float, z: float) -> float:
	return World.ground_y(x, z)

## A place in the world from map coordinates: meters east and north of the origin, and above the ground.
static func at(east: float, north: float, up := 0.0) -> Vector3:
	return Vector3(east, ground_y(east, -north) + up, -north)

## The start of a straight part of a street, on the right lane. For the tests.
static func street_start() -> Transform3D:
	var from: Array = World.spec["street"]["at"]
	var to: Array = World.spec["street"]["to"]
	return Transform3D(Basis(Vector3.UP, atan2(to[0] - from[0], from[1] - to[1])), at(from[0], from[1], 0.5))

func _ground_materials() -> void:
	var noise := NoiseTexture2D.new()
	noise.seamless = true
	noise.generate_mipmaps = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.012
	fn.fractal_octaves = 4
	noise.noise = fn
	# Layer: texture, meters per repeat, color, color strength, brightness.
	var looks := {
		"street": ["clean_asphalt", 2.5, Color(0.1, 0.1, 0.102), 0.7, 1.0],
		"yard": ["asphalt_02", 4.0, Color(0.075, 0.075, 0.077), 0.7, 1.0],
		"soil": ["grass_ground", 3.0, Color(0.19, 0.14, 0.09), 0.85, 1.0],
		"hole": ["clean_asphalt", 1.1, Color(0.06, 0.043, 0.028), 0.9, 1.0],
		"gravel": ["clean_asphalt", 0.8, Color(0.27, 0.25, 0.22), 0.85, 1.0],
		"slabs": ["concrete_floor_01", 3.0, Color(0.36, 0.35, 0.33), 0.8, 1.0],
		"seam": ["grass_ground", 1.2, Color(0.1, 0.11, 0.05), 0.7, 1.0],
		"sett": ["sett", 1.3, Color(0.17, 0.165, 0.16), 0.85, 1.0],
		"foot": ["asphalt_02", 3.0, Color(0.115, 0.113, 0.11), 0.7, 1.0],
		"play": ["clean_asphalt", 2.0, Color(0.33, 0.1, 0.06), 0.9, 1.0],
		"pitch": ["clean_asphalt", 2.0, Color(0.06, 0.2, 0.08), 0.9, 1.0],
		"dirt": ["grass_ground", 3.0, Color(0.17, 0.125, 0.08), 0.75, 1.0],
		"grass": ["grass_ground", 2.5, Color(0.085, 0.13, 0.04), 0.6, 1.0],
		"ballast": ["clean_asphalt", 0.9, Color(0.125, 0.112, 0.1), 0.75, 1.0],
		"mud": ["grass_ground", 1.7, Color(0.095, 0.068, 0.043), 0.85, 1.0],
		"rut": ["clean_asphalt", 1.1, Color(0.042, 0.03, 0.02), 0.9, 1.0],
	}
	if World.style == "desert":
		looks["grass"] = ["grass_ground", 3.5, Color(0.42, 0.325, 0.21), 0.93, 1.0]
		looks["dirt"] = ["grass_ground", 3.0, Color(0.36, 0.275, 0.175), 0.93, 1.0]
		looks["soil"] = ["grass_ground", 3.0, Color(0.39, 0.3, 0.195), 0.93, 1.0]
		looks["hole"] = ["clean_asphalt", 1.1, Color(0.27, 0.2, 0.125), 0.9, 1.0]
		looks["foot"] = ["clean_asphalt", 2.0, Color(0.33, 0.29, 0.235), 0.85, 1.0]
	for layer: String in looks:
		var look: Array = looks[layer]
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/ground.gdshader")
		m.set_shader_parameter("albedo_map", load("res://tex/%s_albedo.jpg" % look[0]))
		m.set_shader_parameter("normal_map", load("res://tex/%s_normal.jpg" % look[0]))
		m.set_shader_parameter("noise", noise)
		m.set_shader_parameter("scale", 1.0 / look[1])
		m.set_shader_parameter("tone", Vector3(look[2].r, look[2].g, look[2].b))
		m.set_shader_parameter("tone_mix", look[3])
		m.set_shader_parameter("bright", look[4])
		m.set_shader_parameter("calm", 0.0 if layer in ["grass", "dirt", "mud", "ballast", "soil", "gravel", "slabs", "sett", "seam"] else 0.55)
		m.set_shader_parameter("is_grass", (1.0 if World.style != "desert" else 0.35) if layer == "grass" else 0.0)
		m.set_shader_parameter("wet", {"rut": 1.0, "hole": 0.0 if World.style == "desert" else 1.0, "mud": 0.35}.get(layer, 0.0))
		m.set_shader_parameter("far_mix", 0.0 if layer == "sett" else 0.4)
		m.set_shader_parameter("patched", 1.0 if layer in ["street", "yard", "slabs"] else 0.0)
		mats["ground_" + layer] = m
	mats["ground_water"] = _mat(Color(0.05, 0.09, 0.1), 0.06, 0.2)
	mats["ground_water"].vertex_color_use_as_albedo = false

# --- Materials -----------------------------------------------------------

func _mat(col: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	return m

func _tex(name: String, col: Color, meters: float, normal := 1.0) -> StandardMaterial3D:
	var tex: Texture2D = load("res://tex/%s_albedo.jpg" % name)
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
	var avg := img.get_pixel(0, 0).srgb_to_linear()
	var want := col.srgb_to_linear()
	var m := _mat(Color(want.r / avg.r, want.g / avg.g, want.b / avg.b).linear_to_srgb(), 1.0)
	m.albedo_texture = tex
	m.normal_enabled = true
	m.normal_texture = load("res://tex/%s_normal.jpg" % name)
	m.normal_scale = normal
	m.roughness_texture = load("res://tex/%s_rough.jpg" % name)
	m.uv1_scale = Vector3.ONE / meters
	return m

func _make_materials() -> void:
	mats["panel"] = _tex("concrete_wall_008", Color(0.6, 0.595, 0.585), 3.1, 0.8)
	mats["panel_light"] = _tex("concrete_wall_008", Color(0.74, 0.735, 0.71), 3.1, 0.7)
	mats["beige"] = _tex("concrete_wall_008", Color(0.66, 0.6, 0.48), 3.1, 0.7)
	mats["brick"] = _tex("concrete_wall_008", Color(0.42, 0.27, 0.21), 2.0)
	mats["old_brick"] = _tex("glazed_brick", Color(0.46, 0.29, 0.22), 1.0, 0.7)
	mats["old_brick"].roughness_texture = null
	mats["rail"] = _mat(Color(0.5, 0.49, 0.47), 0.35, 0.8)
	mats["rust"] = _mat(Color(0.2, 0.125, 0.085), 0.85)
	mats["sleeper"] = _mat(Color(0.12, 0.095, 0.075), 0.95)
	mats["planks"] = _mat(Color(0.25, 0.2, 0.15), 0.9)
	mats["steel"] = _mat(Color(0.42, 0.44, 0.46), 0.42, 0.45)
	for k: String in ["stele", "order"]:
		mats[k] = _mat(Color.WHITE, 0.45, 0.25)
		mats[k].albedo_texture = load("res://tex/%s.png" % k)
		mats[k].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mats["white"] = _tex("concrete_wall_008", Color(0.8, 0.8, 0.79), 3.0, 0.5)
	mats["seam"] = _tex("concrete_wall_008", Color(0.7, 0.7, 0.69), 3.0, 0.4)
	mats["tile"] = _tex("concrete_wall_008", Color(0.8, 0.79, 0.74), 1.4, 0.5)
	mats["accent_green"] = _tex("concrete_wall_008", Color(0.5, 0.62, 0.5), 3.0, 0.6)
	mats["granite"] = _tex("concrete_wall_008", Color.WHITE, 3.0, 0.25)
	mats["granite"].roughness_texture = null
	mats["granite"].roughness = 0.45
	mats["dark"] = _mat(Color(0.09, 0.095, 0.105), 0.5, 0.3)
	mats["rail"] = _mat(Color(0.13, 0.14, 0.16), 0.25, 0.4)
	mats["red_fence"] = _mat(Color(0.28, 0.07, 0.07), 0.6)
	mats["gate"] = _mat(Color(0.24, 0.17, 0.14), 0.6, 0.3)
	mats["signal"] = ShaderMaterial.new()
	mats["signal"].shader = load("res://shaders/signal.gdshader")
	mats["signal_box"] = _mat(Color(0.022, 0.024, 0.024), 0.6)
	mats["marking"] = _mat(Color(0.72, 0.72, 0.7), 0.8)
	mats["accent_blue"] = _tex("concrete_wall_008", Color(0.5, 0.6, 0.68), 3.0, 0.6)
	mats["plinth"] = _tex("concrete_wall_008", Color(0.4, 0.4, 0.39), 2.5)
	mats["curb"] = _tex("concrete_wall_008", Color(0.6, 0.6, 0.58), 1.3)
	mats["wall"] = _tex("concrete_wall_008", Color(0.84, 0.84, 0.82), 3.0)
	mats["accent"] = _tex("concrete_wall_008", Color(0.74, 0.5, 0.27), 3.0, 0.6)
	mats["joint"] = _mat(Color(0.17, 0.165, 0.16), 1.0)
	mats["roof"] = _mat(Color(0.09, 0.09, 0.095), 0.95)
	mats["frame"] = _mat(Color(0.86, 0.87, 0.87), 0.35)
	mats["metal"] = _mat(Color(0.3, 0.31, 0.32), 0.45, 0.8)
	mats["bars"] = _mat(Color(0.12, 0.2, 0.14), 0.5, 0.2)
	mats["post"] = _mat(Color(0.47, 0.48, 0.48), 0.55, 0.3)
	mats["door"] = _mat(Color(0.16, 0.13, 0.11), 0.4, 0.5)
	mats["wood"] = _mat(Color(0.35, 0.2, 0.1), 0.6)
	mats["glass"] = _mat(Color(0.05, 0.065, 0.075), 0.06, 0.35)
	mats["curtain"] = _mat(Color(0.36, 0.36, 0.34), 0.12, 0.1)
	mats["lit"] = _mat(Color(0.3, 0.29, 0.27), 0.12, 0.1)
	mats["lit"].emission_enabled = true
	mats["lit_cold"] = mats["lit"].duplicate()
	mats["lit"].emission = Color(1, 0.72, 0.4)
	mats["lit_cold"].emission = Color(0.95, 0.9, 0.78)
	mats["lamp"] = _mat(Color(0.9, 0.9, 0.85), 0.3)
	mats["lamp"].emission_enabled = true
	mats["lamp"].emission = Color(1, 0.86, 0.62)
	mats["tiled"] = _tex("facade_tile", Color.WHITE, 1.2, 0.5)
	mats["ribbed"] = _tex("facade_rib", Color.WHITE, 1.2, 0.9)
	mats["clinker"] = _tex("glazed_brick", Color.WHITE, 1.0, 0.5)
	mats["glazed_white"] = _tex("glazed_brick", Color(0.67, 0.69, 0.71), 1.0, 0.35)
	mats["glazed_yellow"] = _tex("glazed_brick", Color(0.68, 0.63, 0.34), 1.0, 0.35)
	mats["seam_yellow"] = _mat(Color(0.72, 0.7, 0.56), 0.9)
	for k: String in ["mural_0", "mural_1", "mural_2", "mural_3", "sign_22k1", "sign_5", "stop"]:
		mats[k] = _mat(Color.WHITE, 0.6)
		mats[k].albedo_texture = load("res://tex/%s.png" % k)
	mats["sign_5"].emission_enabled = true          # the sign of the shop glows a little
	mats["sign_5"].emission_texture = mats["sign_5"].albedo_texture
	mats["sign_5"].emission_energy_multiplier = 0.35
	if World.style != "soviet":
		mats["stop"].albedo_texture = load("res://tex/stop_en.png")
	mats["stop"].emission_enabled = true            # signs reflect the light at night
	mats["stop"].emission_texture = mats["stop"].albedo_texture
	mats["stop"].emission_energy_multiplier = 0.12
	mats["stop"].texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["plain"] = _mat(Color.WHITE, 0.55)
	mats["goods"] = _mat(Color.WHITE, 0.4)
	mats["goods"].albedo_texture = load("res://tex/shop.png")
	mats["shop_floor"] = _mat(Color.WHITE, 0.32)
	mats["shop_floor"].albedo_texture = load("res://tex/shop_floor.png")
	mats["shop_floor"].uv1_scale = Vector3.ONE / 1.2
	mats["shop_line"] = _mat(Color.WHITE, 0.5)
	mats["shop_line"].albedo_texture = load("res://tex/shop_line.png")
	mats["shop_line"].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats["shop_line"].texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["shop_floor"].texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["cement"] = _tex("concrete_wall_008", Color(0.43, 0.43, 0.42), 1.7, 0.4)      # floors and steps of staircases
	var bumps := NoiseTexture2D.new()          # plaster under the paint is never flat
	bumps.seamless = true
	bumps.as_normal_map = true
	bumps.bump_strength = 2.0
	bumps.generate_mipmaps = true
	var waves := FastNoiseLite.new()
	waves.frequency = 0.02
	bumps.noise = waves
	for k: Array in [["paint", 0.42], ["whitewash", 0.95]]:
		mats[k[0]] = _mat(Color.WHITE, k[1])
		mats[k[0]].normal_enabled = true
		mats[k[0]].normal_texture = bumps
		mats[k[0]].normal_scale = 0.35
		mats[k[0]].uv1_scale = Vector3.ONE / 1.6
		mats[k[0]].albedo_texture = load("res://tex/old_paint.png")
	mats["marks"] = _mat(Color.WHITE, 0.85)      # scuffs, chips and writings on the walls of staircases
	mats["marks"].albedo_texture = load("res://tex/stair_marks.png")
	mats["marks"].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats["marks"].texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["words"] = mats["marks"].duplicate()
	mats["words"].albedo_texture = load("res://tex/stair_words.png")
	for k: Array in [["terrazzo", 1.0, 0.22], ["stair_tile", 0.8, 0.3]]:
		mats[k[0]] = _mat(Color.WHITE, k[2])
		mats[k[0]].albedo_texture = load("res://tex/%s.png" % k[0])
		mats[k[0]].uv1_scale = Vector3.ONE / k[1]
		mats[k[0]].texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["shine"] = _mat(Color.WHITE, 0.5)          # lamps and signs that are always on
	mats["shine"].albedo_texture = null
	mats["shine"].emission_enabled = true
	mats["shine"].emission = Color(1, 0.97, 0.9)
	mats["shine"].emission_energy_multiplier = 1.6
	mats["clear"] = _mat(Color(0.75, 0.85, 0.85, 0.16), 0.04, 0.2)
	mats["clear"].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats["clear"].cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["facade"] = ShaderMaterial.new()
	mats["facade"].shader = load("res://shaders/facade.gdshader")
	mats["bark"] = _tex("bark_brown_02", Color(0.33, 0.29, 0.25), 1.0)
	mats["bark"].albedo_color = Color(0.75, 0.75, 0.75)
	for p: Array in [["leaves", "leaves", 0.05, Color(1, 1, 1)], ["fronds", "palm", 0.09, Color(1, 1, 1)], ["blades", "grass", 0.05, Color(1, 1, 0.95)]]:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/leaves.gdshader")
		m.set_shader_parameter("tex", load("res://tex/%s.png" % p[1]))
		m.set_shader_parameter("sway", p[2])
		m.set_shader_parameter("tint", p[3])
		mats[p[0]] = m

func _tree(height: float, far := false) -> ArrayMesh:
	var b := MeshBuilder.new()
	var points: Array[Vector3] = []
	var at := Vector3(0, -0.3, 0)
	var steps := 6
	var trunk: Array[Vector3] = [at]
	for i in steps:
		at += Vector3(rng.randf_range(-0.16, 0.16), height * 0.78 / steps, rng.randf_range(-0.16, 0.16))
		trunk.append(at)
	for i in steps:
		b.tube("bark", trunk[i], trunk[i + 1], 0.19 * height / 11 * (1.0 - 0.85 * i / steps), 0.19 * height / 11 * (1.0 - 0.85 * (i + 1) / steps), 4 if far else 8)
	for i in 15:
		var f := rng.randf_range(0.28, 0.98)
		var start := trunk[0].lerp(trunk[steps], f)
		var ang := i * 2.4 + rng.randf_range(-0.4, 0.4)
		var reach := height * lerpf(0.3, 0.12, f) * rng.randf_range(0.8, 1.15)
		var tip := start + Vector3(cos(ang) * reach, reach * rng.randf_range(0.45, 0.95), sin(ang) * reach)
		if not far:
			b.tube("bark", start, tip, 0.06, 0.015, 5)
		for k in 4:
			points.append(start.lerp(tip, 0.45 + 0.19 * k))
	points.append(trunk[steps] + Vector3.UP * 0.5)
	var center := Vector3(0, height * 0.62, 0)
	var mesh := b.build(mats)
	# Leaf cards. Their normals point away from the crown center, so the crown shades as one volume.
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for p in points:
		for c in (2 if far else 6):
			var o := p + Vector3(rng.randfn(0, 0.62), rng.randfn(0, 0.5), rng.randfn(0, 0.62)) * height / 11
			var basis := Basis(Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized(), rng.randf() * TAU)
			var size := rng.randf_range(0.62, 1.0) * height / 11 * (1.75 if far else 1.05)
			var out := ((o - center) * Vector3(1, 0.8, 1)).normalized()
			var depth := clampf((o - center).length() / (height * 0.36), 0.0, 1.0)
			var shade := lerpf(0.5, 1.05, depth) * rng.randf_range(0.88, 1.1)
			var i0 := v.size()
			for q: Array in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				v.append(o + basis * Vector3(q[0], q[1], 0) * size)
				n.append((out + basis.z * 0.15).normalized())
				uv.append(Vector2(q[0] * 0.5 + 0.5, 0.5 - q[1] * 0.5))
				col.append(Color(shade, shade, shade, 1.0))
			idx.append_array([i0, i0 + 2, i0 + 1, i0, i0 + 3, i0 + 2])
	_card_surface(mesh, v, n, uv, col, idx, "leaves")
	return mesh

## A date palm: a trunk that leans a little and leaves that hang in arcs, every leaf is a chain of four quads.
func _palm(height: float, far := false) -> ArrayMesh:
	var b := MeshBuilder.new()
	var lean := Vector3(rng.randf_range(-0.05, 0.05), 0, rng.randf_range(-0.05, 0.05)) * height
	var top := lean + Vector3.UP * height
	var last := Vector3.DOWN * 0.3
	for i in 4:
		var p := Vector3.ZERO.lerp(top, (i + 1) / 4.0) - lean * sin(PI * (i + 1) / 4.0) * 0.3
		b.tube("bark", last, p, 0.24 - i * 0.02, 0.22 - i * 0.02, 5 if far else 9)
		last = p
	if not far:
		b.tube("bark", top - Vector3.UP * 0.7, top + Vector3.UP * 0.1, 0.2, 0.36, 9)
	var mesh := b.build(mats)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var count := 16 if far else 30
	for i in count:
		var f := float(i) / count
		var ang := i * 2.4 + rng.randf_range(-0.2, 0.2)
		var rise := lerpf(-0.35, 1.25, f)                  # the old leaves hang, the young ones stand
		var out := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3.UP.cross(out)
		var long := rng.randf_range(2.7, 3.4)
		var p := top
		var i0 := v.size()
		var shade := lerpf(0.62, 1.1, f) * rng.randf_range(0.9, 1.1)
		for k in 5:
			var dir := out * cos(rise) + Vector3.UP * sin(rise)
			var up := Vector3.UP * cos(rise) - out * sin(rise)
			for s: float in [-1.0, 1.0]:
				v.append(p + side * s * 0.62 - up * 0.12)
				n.append((up + out * 0.3).normalized())
				uv.append(Vector2(k / 4.0, 0.5 + s * 0.5))
				col.append(Color(shade, shade, shade, k / 4.0))
			p += dir * long / 4.0
			rise -= rng.randf_range(0.28, 0.42)
		for k in 4:
			var q := i0 + k * 2
			idx.append_array([q, q + 2, q + 1, q + 1, q + 2, q + 3])
	_card_surface(mesh, v, n, uv, col, idx, "fronds")
	return mesh

func _card_surface(mesh: ArrayMesh, v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, col: PackedColorArray, idx: PackedInt32Array, mat: String) -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mats[mat])

## Meshes that all tiles use.
func _things() -> Dictionary:
	var near := []
	var far := []
	var plant := _palm if World.style == "desert" else _tree
	for h: float in [10.0, 13.0, 8.0] if World.style != "desert" else [7.0, 9.0, 5.5]:
		var keep := rng.state
		near.append(plant.call(h))
		rng.state = keep
		far.append(plant.call(h, true))
	# Grass tufts near the places where the player walks.
	var tuft := ArrayMesh.new()
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for k in 3:
		var u := Vector3(cos(PI * k / 3), 0, sin(PI * k / 3)) * 0.2
		var i0 := v.size()
		for q: Array in [[-1, 0], [1, 0], [1, 1], [-1, 1]]:
			v.append(u * float(q[0]) + Vector3.UP * (float(q[1]) * 0.26 - 0.02))
			n.append(Vector3.UP)
			uv.append(Vector2(q[0] * 0.5 + 0.5, 1.0 - q[1]))
			var s := 0.6 + 0.4 * float(q[1])
			col.append(Color(s, s, s, float(q[1])))
		idx.append_array([i0, i0 + 2, i0 + 1, i0, i0 + 3, i0 + 2])
	_card_surface(tuft, v, n, uv, col, idx, "blades")
	var paints := [Color(0.55, 0.56, 0.58), Color(0.03, 0.03, 0.035), Color(0.7, 0.7, 0.68), Color(0.25, 0.03, 0.03), Color(0.05, 0.1, 0.22), Color(0.3, 0.31, 0.32)]
	var cars := paints.map(_parked_mesh)
	var cover: Mesh = null
	var cover_at := Transform3D.IDENTITY
	var scene: Node3D = load("res://models/covered_car/covered_car_1k.gltf").instantiate()
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if cover == null or mi.mesh.get_aabb().size.length() > cover.get_aabb().size.length():
			cover = mi.mesh           # the file also has loose wheels, the cover is the biggest part
			cover_at = mi.transform
	cars.append(cover)               # it is always the last one
	scene.free()
	return {"trees": near, "trees_far": far, "tuft": tuft, "cars": cars, "cover_at": cover_at, "night": true}

## A simple sedan for the parking lot. Only the player's car is a detailed model.
func _parked_mesh(paint: Color) -> ArrayMesh:
	var m := mats.duplicate()
	var p := _mat(paint, 0.38, 0.1)
	p.vertex_color_use_as_albedo = false
	p.clearcoat_enabled = true
	p.clearcoat_roughness = 0.05
	m["paint"] = p
	m["rubber"] = _mat(Color(0.025, 0.025, 0.025), 0.9)
	m["red"] = _mat(Color(0.45, 0.02, 0.02), 0.15)
	m["white"] = _mat(Color(0.8, 0.82, 0.85), 0.1, 0.3)
	var b := MeshBuilder.new()
	# Rings of the body: z, half width, bottom, belt. Then the cabin: z, half width, top.
	var body := [[-2.2, 0.72, 0.42, 0.78], [-2.12, 0.82, 0.3, 0.92], [-1.4, 0.87, 0.24, 0.98], [0, 0.88, 0.22, 0.95], [0.95, 0.87, 0.23, 0.93], [1.7, 0.84, 0.25, 0.82], [2.1, 0.76, 0.3, 0.7], [2.2, 0.64, 0.4, 0.6]]
	var cabin := [[-1.75, 0.76, 0.97], [-1.05, 0.62, 1.4], [0.15, 0.62, 1.44], [1.0, 0.76, 0.93]]
	for i in 3:
		var a: Array = cabin[i]
		var c: Array = cabin[i + 1]
		b.quad("paint" if i == 1 else "glass", Vector3(-a[1], a[2], a[0]), Vector3(-c[1], c[2], c[0]), Vector3(c[1], c[2], c[0]), Vector3(a[1], a[2], a[0]))
	for s: float in [-1.0, 1.0]:
		var lo0 := Vector3(s * 0.8, 0.95, -1.7)
		var lo1 := Vector3(s * 0.8, 0.94, 0.95)
		var hi1 := Vector3(s * 0.625, 1.42, 0.14)
		var hi0 := Vector3(s * 0.625, 1.38, -1.04)
		if s > 0:
			b.quad("glass", lo1, lo0, hi0, hi1)
		else:
			b.quad("glass", lo0, lo1, hi1, hi0)
		b.box("paint", Vector3(s * 0.72, 1.17, -0.35), Vector3(0.05, 0.52, 0.09), Color.WHITE, Basis(Vector3.BACK, s * 0.35))
		b.box("paint", Vector3(s * 0.96, 1.0, 0.72), Vector3(0.2, 0.13, 0.09))
		b.box("joint", Vector3(s * 0.877, 0.62, -0.35), Vector3(0.012, 0.55, 0.012))
		b.box("joint", Vector3(s * 0.872, 0.62, 0.72), Vector3(0.012, 0.55, 0.012))
		b.box("white", Vector3(s * 0.58, 0.66, 2.13), Vector3(0.32, 0.13, 0.12), Color.WHITE, Basis(Vector3.UP, s * 0.35))
		b.box("red", Vector3(s * 0.62, 0.8, -2.14), Vector3(0.3, 0.14, 0.1), Color.WHITE, Basis(Vector3.UP, s * -0.35))
		for z: float in [-1.35, 1.35]:
			_wheel(b, Vector3(s * 0.81, 0.31, z), s)
	b.box("joint", Vector3(0, 0.46, 2.17), Vector3(1.0, 0.16, 0.08))
	b.box("white", Vector3(0, 0.55, -2.2), Vector3(0.52, 0.11, 0.03))
	var mesh := b.build(m)
	_loft(mesh, body, p)
	return mesh

## A smooth closed shell through the rings [z, half width, bottom, top].
func _loft(mesh: ArrayMesh, rings: Array, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := [[0.8, 0.0], [0.95, 0.12], [1.0, 0.45], [0.99, 0.72], [0.95, 0.9], [0.85, 1.0], [0.45, 1.03]]
	var points := side.size() * 2
	var rows := 0
	for i in rings.size() - 1:
		for k in (5 if i < rings.size() - 2 else 6):
			var v := []
			for c in 4:
				v.append(cubic_interpolate(rings[i][c], rings[i + 1][c], rings[maxi(i - 1, 0)][c], rings[mini(i + 2, rings.size() - 1)][c], k / 5.0))
			for q in points:
				var e: Array = side[q] if q < side.size() else side[points - 1 - q]
				var sx := -1.0 if q < side.size() else 1.0
				st.set_smooth_group(0)
				st.add_vertex(Vector3(sx * v[1] * e[0], lerpf(v[2], v[3], e[1]), v[0]))
			rows += 1
	for j in rows - 1:
		for q in points - 1:
			var a := j * points + q
			for t: int in [a, a + points + 1, a + points, a, a + 1, a + points + 1]:
				st.add_index(t)
	for q in range(1, points - 1):
		for t: int in [0, q + 1, q]:
			st.add_index(t)
		var o := (rows - 1) * points
		for t: int in [o, o + q, o + q + 1]:
			st.add_index(t)
	st.generate_normals()
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

func _wheel(b: MeshBuilder, c: Vector3, s: float) -> void:
	b.tube("rubber", c - Vector3(0.1, 0, 0), c + Vector3(0.1, 0, 0), 0.31, 0.31, 14)
	# Flat discs from the outside in: the dark arch, the tire, the rim, the hub.
	for ring: Array in [["joint", 0.37, 0.09], ["rubber", 0.31, 0.1], ["metal", 0.21, 0.106], ["joint", 0.06, 0.112]]:
		var o := c + Vector3(s * ring[2], 0, 0)
		for i in 9:
			var p0: Vector3 = Vector3(0, cos(TAU * i / 18.0), sin(TAU * i / 18.0)) * ring[1]
			var p1: Vector3 = Vector3(0, cos(TAU * (i + 1) / 18.0), sin(TAU * (i + 1) / 18.0)) * ring[1]
			if s > 0:
				b.quad(ring[0], o - p1, o + p0, o + p1, o - p0)
			else:
				b.quad(ring[0], o - p0, o + p1, o + p0, o - p1)

# --- Light and quality ---------------------------------------------------

func _make_sky() -> void:
	var s := Sky.new()
	s.sky_material = sky
	s.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = s
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.03
	env.fog_enabled = true
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.12
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun.directional_shadow_blend_splits = true
	sun.light_angular_distance = 0.5
	add_child(sun)

## Direction to the sun on each sky picture: horizontal angle and height, in degrees.
const SKIES := [["morning", 216.0, 20.2], ["day", 214.1, 48.0], ["evening", 217.6, 2.1], ["night", 0.0, 40.0]]

func set_time(i: int) -> void:
	time_of_day = i
	World.time = i
	# Sun azimuth in the yard (0 is +Z), sun height, sun energy, color, sky energy, exposure, fog density, lamps.
	var p: Array = [
		[75.0, 20.2, 2.0, Color(1, 0.84, 0.68), 1.0, 1.0, 0.0012, false],
		[-25.0, 48.0, 2.3, Color(1, 0.96, 0.9), 1.0, 0.95, 0.0006, false],
		[-128.0, 5.0, 0.9, Color(1, 0.6, 0.36), 0.36, 1.15, 0.0012, true],
		[-120.0, 40.0, 0.05, Color(0.6, 0.72, 1), 0.03, 1.5, 0.0008, true],
	][i]
	sky.panorama = load("res://sky/%s.hdr" % SKIES[i][0])
	# The panorama turns so that its sun stands where the light comes from.
	var a := deg_to_rad(SKIES[i][1])
	env.sky_rotation.y = deg_to_rad(p[0]) - atan2(sin(a), -cos(a))
	var az := deg_to_rad(p[0])
	var el := deg_to_rad(p[1])
	var to_sun := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el))
	sun.basis = Basis.looking_at(-to_sun)
	sun.light_energy = p[2]
	sun.light_color = p[3]
	env.background_energy_multiplier = p[4]
	env.tonemap_exposure = p[5]
	# Half of the ambient light is a flat color: the sky alone leaves shadows almost black.
	env.ambient_light_sky_contribution = 0.5
	env.ambient_light_color = [Color(0.72, 0.78, 0.9), Color(0.7, 0.79, 0.92), Color(0.75, 0.68, 0.74), Color(0.45, 0.55, 0.8)][i]
	env.ambient_light_energy = [1.2, 1.6, 0.6, 0.05][i]
	env.fog_density = p[6]
	env.fog_light_color = [Color(0.72, 0.74, 0.78), Color(0.6, 0.7, 0.82), Color(0.42, 0.36, 0.38), Color(0.012, 0.016, 0.028)][i]
	world.set_night(p[7], [0.0, 0.0, 0.8, 0.65][i])
	mats["lit"].emission_energy_multiplier = [0.0, 0.0, 0.85, 0.7][i]
	mats["lit_cold"].emission_energy_multiplier = [0.0, 0.0, 0.6, 0.45][i]
	mats["lamp"].emission_energy_multiplier = 7.0 if p[7] else 0.0
	car.set_lights(p[7])

func set_quality(q: int) -> void:
	quality = q
	_fit_picture()
	var vp := get_viewport()
	if shot:
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	env.ssao_enabled = q >= 2
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.2
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM if q >= 3 else RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 200.0)
	env.ssil_enabled = q >= 3
	env.ssr_enabled = q >= 3
	env.sdfgi_enabled = q >= 3
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.4
	env.sdfgi_use_occlusion = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == 1 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = [0.0, 80.0, 130.0, 220.0][q]
	sun.light_angular_distance = 0.5 if q >= 3 else 0.0
	RenderingServer.directional_shadow_atlas_set_size([0, 2048, 3072, 4096][q], true)
	if shot:
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	# A steady 30 is calmer and cooler than a jumping 40. Quality 1 goes for 60.
	Engine.max_fps = 0 if shot else [0, 60, 30, 30][q]
	frame_times.clear()

const PICTURE := [0, 1920, 2560, 3200]       # width of the picture before it is stretched to the window
const PIXELS := [0.0, 1.1e6, 1.6e6, 2.6e6]   # pixels that are really drawn, MetalFX restores the rest

func _fit_picture() -> void:
	var vp := get_viewport()
	if shot:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 1.0
		return
	var w := get_window()
	if w.size.x < 100:
		return
	var width := mini(w.size.x, PICTURE[quality])
	var size := Vector2i(width, roundi(float(width) * w.size.y / w.size.x))
	w.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	w.content_scale_size = size
	var metal := RenderingServer.get_current_rendering_driver_name() == "metal"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL if metal else Viewport.SCALING_3D_MODE_FSR2
	vp.scaling_3d_scale = clampf(sqrt(PIXELS[quality] / (size.x * size.y)), 0.4, 1.0)

# --- Player --------------------------------------------------------------

func _ready() -> void:
	shot = OS.get_cmdline_user_args().has("--shot")
	rng.seed = 33
	World.choose_city()
	_make_materials()
	_ground_materials()
	_make_sky()
	world.setup(mats, _things())
	add_child(world)
	var start: Dictionary = World.spec["walker"]
	world.load_now(Vector3(start["at"][0], 0, -start["at"][1]))
	# free_spots in the corrections of the city keep these places empty.
	for p: Dictionary in World.spec["cars"]:
		var c := Car.make(p["kind"], p.get("paint", ""))
		c.position = at(p["at"][0], p["at"][1], 0.5)
		c.rotation.y = p["turn"]
		add_child(c)
		cars.append(c)
	car = cars[0]
	walker = Walker.new()
	walker.position = at(start["at"][0], start["at"][1], 0.5)
	walker.rotation.y = start["turn"]
	add_child(walker)
	cam.fov = 68.0
	cam.near = 0.08
	cam.far = 1500.0 if World.style == "soviet" else 4500.0     # towers are seen from far away
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	cam.make_current()
	var layer := CanvasLayer.new()
	hud.position = Vector2(24, 18)
	hud.add_theme_font_size_override("font_size", 22)
	hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(hud)
	add_child(layer)
	set_time(2)
	set_quality(2)
	get_window().size_changed.connect(_fit_picture)
	if not shot:
		add_navigator()
	if shot:
		hud.visible = false
		add_child(load("res://scripts/selftest.gd").new())
	elif OS.get_cmdline_user_args().has("--bench"):
		add_child(load("res://scripts/bench.gd").new())
	else:
		music = load("res://scripts/music.gd").new()
		add_child(music)
		add_sound()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func add_navigator() -> void:
	navigator = load("res://scripts/navigator.gd").new()
	add_child(navigator)

func add_sound() -> void:
	sound = load("res://scripts/car_sound.gd").new()
	add_child(sound)

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn(-ev.screen_relative * 0.0022)
	elif ev is InputEventMouseButton and ev.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.physical_keycode:
			KEY_ESCAPE:
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				elif game:
					game.menu.open()
				else:
					get_tree().quit()
			KEY_1: set_quality(1)
			KEY_2: set_quality(2)
			KEY_3: set_quality(3)
			KEY_T: set_time((time_of_day + 1) % 4)
			KEY_L: car.set_lights(not car.head_lights[0].visible)
			KEY_C: cam_mode = (cam_mode + 1) % 2
			KEY_R: car.put_back()
			KEY_M: if music: music.toggle()
			KEY_H: show_help = not show_help
			KEY_E: use()
			KEY_N: if navigator: navigator.open()

## Nobody leaves the map and nobody drives into a tile that is not ready yet.
func _physics_process(delta: float) -> void:
	if _apart > 0.0 and not in_car:
		_apart -= delta
		if _apart <= 0.0:
			for c in cars:
				walker.remove_collision_exception_with(c)
				c.remove_collision_exception_with(walker)
	var body: Node3D = car if in_car else walker
	var v: Vector3 = car.linear_velocity if in_car else walker.velocity
	var p := body.global_position
	var flat := Vector2(p.x, p.z)
	if flat.length() > world.radius - 60.0:
		flat = flat.normalized() * (world.radius - 60.0)
		body.global_position = Vector3(flat.x, p.y, flat.y)
		car.linear_velocity *= 0.5
	if in_car and not world.ready_at(p + v * 0.9):
		car.linear_velocity *= 0.95
	if in_car and not world.ready_at(p + v * 0.15):
		car.linear_velocity = Vector3.ZERO
	var ground := ground_y(p.x, p.z)
	if ground > -1000.0 and p.y < ground - 12.0:
		body.global_position.y = ground + 1.0
		car.linear_velocity = Vector3.ZERO
		walker.velocity = Vector3.ZERO

func _turn(d: Vector2) -> void:
	look_idle = 0.0
	if in_car:
		look.x = wrapf(look.x + d.x, -PI, PI)
		look.y = clampf(look.y + d.y, -0.5, 0.35)
	else:
		walker.rotate_y(d.x)
		walker.reset_physics_interpolation()
		walker.pitch = clampf(walker.pitch + d.y, -1.45, 1.45)

## A free place by the car: the driver's side, the other side, behind, in front.
func _way_out() -> Vector3:
	var size: AABB = car.spec.body
	var ask := PhysicsShapeQueryParameters3D.new()
	var man := CapsuleShape3D.new()
	man.radius = 0.28
	man.height = 1.5
	ask.shape = man
	ask.exclude = [car.get_rid(), walker.get_rid()]
	var first := Vector3.INF
	for d: Vector3 in [Vector3(size.end.x + 0.45, 0, 0), Vector3(-size.end.x - 0.45, 0, 0), Vector3(0, 0, size.position.z - 0.6), Vector3(0, 0, size.end.z + 0.6)]:
		var p := car.global_position + car.global_basis * d
		p.y = maxf(ground_y(p.x, p.z), car.global_position.y - 0.4) + 0.3
		if first == Vector3.INF:
			first = p
		ask.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 1.0)
		if get_world_3d().direct_space_state.intersect_shape(ask, 1).is_empty():
			return p
	return first

## The key E: a door of a house if it is closer than the cars, or a car.
func use() -> void:
	if not in_car:
		var lift := Lift.near(walker.global_position)
		if lift:
			lift.press(walker.global_position)
			return
		var inner := Flat.door_near(walker.global_position, -walker.global_basis.z)
		if not inner.is_empty():
			inner[0].use(inner[1])
			return
		var home := Home.near(walker.global_position)
		if home:
			home.use()
			return
		if Stairs.ring_near(walker.global_position):
			return
		var flat := Stairs.flat_door_near(walker.global_position)
		if not flat.is_empty():
			flat[0].use_flat(flat[1])
			return
		var bell := Bell.near(walker.global_position)
		if bell:
			bell.press()
			return
		var door := Stairs.door_near(walker.global_position)
		if door:
			var far := door.global_position.distance_to(walker.global_position)
			if cars.all(func(c: Car) -> bool: return c.global_position.distance_to(walker.global_position) > far):
				door.use()
				return
	toggle_car()

func toggle_car() -> void:
	if in_car:
		if absf(car.speed) > 1.5:
			return
		in_car = false
		if sound:
			sound.leave()
		walker.global_position = _way_out()
		walker.rotation.y = car.global_rotation.y + PI
		walker.velocity = Vector3.ZERO
		walker.reset_physics_interpolation()
	else:
		var near := cars[0]
		for c in cars:
			if walker.global_position.distance_to(c.global_position) < walker.global_position.distance_to(near.global_position):
				near = c
		if walker.global_position.distance_to(near.global_position) > 3.6:
			return
		if near != car:            # only one car has its lights on, they are costly
			var lit := car.head_lights[0].visible
			car.set_lights(false)
			car = near
			car.set_lights(lit)
		in_car = true
		if sound:
			sound.enter(car)
		look = Vector2.ZERO
		# The walker jumps to a far place and back. For the physics that is a hit at a huge speed,
		# it could throw the car away when the player gets out.
		_apart = 0.2
		for c in cars:
			walker.add_collision_exception_with(c)
			c.add_collision_exception_with(walker)
		walker.global_position = Vector3(0, -40, 0)
	car.driven = in_car
	walker.active = not in_car

func _process(delta: float) -> void:
	_measure(delta)
	_watch -= delta
	if _watch < 0.0 and not in_car:
		_watch = 0.25
		Stairs.watch(walker.global_position)
	if not shot:
		world.update(car.global_position if in_car else walker.global_position)
	if shot:
		return
	var arrows := Vector2(axis(KEY_RIGHT, KEY_LEFT), axis(KEY_DOWN, KEY_UP))
	if arrows != Vector2.ZERO:
		_turn(arrows * delta * 1.9)
	look_idle += delta
	update_camera(delta)

func update_camera(delta: float) -> void:
	if not in_car:
		cam.global_transform = walker.eye()
		cam.fov = lerpf(cam.fov, 68.0, minf(1, delta * 6))
		return
	var t := car.get_global_transform_interpolated()
	if look_idle > 2.0 and absf(car.speed) > 1.0:
		look = look.lerp(Vector2.ZERO, minf(1, delta * 2.5))
	if cam_mode == 1:
		cam.global_transform = t * Transform3D(Basis(Vector3.UP, PI + look.x) * Basis(Vector3.RIGHT, look.y), car.spec.eye)
		_shake(0.012)
		cam.fov = 72.0
		return
	var yaw := atan2(t.basis.z.x, t.basis.z.z) + look.x
	var back := Vector3(-sin(yaw), 0, -cos(yaw))
	# Over the roof of any car, and higher on the way down: the road ahead has to be seen.
	var roof: float = car.spec.cabin.end.y
	var nose := t.basis.z
	var along := -(nose.x * back.x + nose.z * back.z)      # the camera may look at the car from the side
	cam_slope = lerpf(cam_slope, clampf(nose.y / maxf(Vector2(nose.x, nose.z).length(), 0.3), -0.35, 0.35) * along, minf(1, delta * 4))
	var far := 5.6 + (roof - 1.41) * 2.0 + absf(car.speed) * 0.035
	var target := t.origin + Vector3.UP * roof
	var want := target + back * far + Vector3.UP * (1.4 - look.y * 5.0 + maxf(-cam_slope, 0.0) * far)
	want.y = maxf(want.y, ground_y(want.x, want.z) + 0.4) if car.global_position.y < ground_y(target.x, target.z) + 3.0 else want.y
	var follow := 1.0 - exp(-delta * 9.0)
	if cam.global_position.distance_to(want) > 25.0:
		follow = 1.0
	cam.global_position = cam.global_position.lerp(want, follow)
	cam.look_at(target - back * 4.0 + Vector3.UP * cam_slope * 4.0)
	_shake(0.028)
	cam.fov = lerpf(cam.fov, 66.0 + minf(absf(car.speed), 35.0) * 0.4, minf(1, delta * 4))

## The road shakes the camera a little: `size` in meters at the worst.
func _shake(size: float) -> void:
	if car.shake > 0.01:
		var t := Time.get_ticks_msec() / 1000.0
		cam.translate_object_local(Vector3(sin(t * 71.0) * 0.5, sin(t * 97.0) + 0.6 * sin(t * 163.0), 0) * size * car.shake)

## Shows frame rate and appends one line to perf.log every 10 s.
func _measure(delta: float) -> void:
	frame_times.append(delta)
	var total := 0.0
	for f in frame_times:
		total += f
	if total >= 10.0:
		var sorted := frame_times.duplicate()
		sorted.sort()
		var fps := frame_times.size() / total
		var slow := sorted[int(sorted.size() * 0.99)] * 1000.0
		stats = "среднее за 10 с: %d, худшие кадры: %.0f мс" % [roundi(fps), slow]
		if not shot:
			var path := "res://perf.log"
			var file := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
			if file:
				file.seek_end()
				file.store_line("%s t=%ds quality=%d time=%s car=%s fps=%.1f p99=%.1fms max=%.1fms load=%.1fms at=%d,%d window=%s gpu=%s driver=%s draws=%d" % [
					Time.get_datetime_string_from_system(), Time.get_ticks_msec() / 1000, quality, TIMES[time_of_day], in_car, fps, slow,
					sorted[-1] * 1000.0, world.slowest, roundi(walker.global_position.x if not in_car else car.global_position.x), roundi(-(walker.global_position.z if not in_car else car.global_position.z)), get_window().size, RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name(),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		frame_times.clear()
		world.slowest = 0.0
	var text := "%d кадров/с   %s\nКачество: %s   Время: %s" % [Engine.get_frames_per_second(), stats, QUALITY[quality], TIMES[time_of_day]]
	if in_car:
		text += "\n%d км/ч" % roundi(absf(car.speed) * 3.6)
	if show_help:
		text += "\n\nWASD — идти или ехать, мышь или стрелки — смотреть\nE — сесть в машину или выйти, открыть дверь подъезда\nShift — бежать, пробел — прыжок или ручник\nG — сигнал, C — камера, L — фары, R — поставить машину на колёса\nT — время суток, 1 2 3 — качество\nN — карта города: клик переносит туда\nM — выключить или включить музыку\nH — спрятать подсказки, Esc дважды — меню"
	hud.text = text
