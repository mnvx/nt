class_name Furnish
extends RefCounted
## Furniture of a flat, all from boxes: beds, wardrobes, a wall unit, a sofa, a kitchen, a bath. Things stand along the walls,
## doorways stay free, tall things never stand at windows. A theme gives the woods, the fabrics and the carpets.
## Axes of Flat: X along the house, Z out to the street, the floor at 0.

## Themes: wood, fabric, front of cabinets, carpets on the floor, a carpet on the wall, an old TV.
const THEMES := {
	"soviet": {"wood": Color(0.3, 0.17, 0.09), "fabric": [Color(0.5, 0.22, 0.18), Color(0.3, 0.38, 0.26), Color(0.55, 0.42, 0.25)], "front": Color(0.36, 0.2, 0.1), "rug": true, "wall_rug": true, "crt": true},
	"shabby": {"wood": Color(0.42, 0.32, 0.22), "fabric": [Color(0.42, 0.34, 0.28), Color(0.36, 0.33, 0.3), Color(0.45, 0.3, 0.26)], "front": Color(0.5, 0.42, 0.32), "rug": true, "wall_rug": true, "crt": true},
	"modern": {"wood": Color(0.74, 0.6, 0.43), "fabric": [Color(0.42, 0.44, 0.47), Color(0.25, 0.3, 0.38), Color(0.6, 0.55, 0.48)], "front": Color(0.92, 0.92, 0.9), "rug": true, "wall_rug": false, "crt": false},
	"white": {"wood": Color(0.9, 0.89, 0.86), "fabric": [Color(0.82, 0.78, 0.7), Color(0.7, 0.72, 0.74), Color(0.86, 0.84, 0.8)], "front": Color(0.95, 0.95, 0.94), "rug": false, "wall_rug": false, "crt": false},
	"serbian": {"wood": Color(0.26, 0.16, 0.1), "fabric": [Color(0.45, 0.12, 0.1), Color(0.2, 0.2, 0.22), Color(0.5, 0.36, 0.2)], "front": Color(0.3, 0.19, 0.11), "rug": true, "wall_rug": false, "crt": false},
}
const RUGS := [[Color(0.55, 0.1, 0.08), Color(0.85, 0.7, 0.4)], [Color(0.15, 0.2, 0.35), Color(0.8, 0.75, 0.6)], [Color(0.4, 0.12, 0.1), Color(0.1, 0.1, 0.1)], [Color(0.3, 0.38, 0.22), Color(0.8, 0.7, 0.5)]]

var b: MeshBuilder
var rng: RandomNumberGenerator
var theme := {}
var solids: Array = []                 # [center, size] of the things the player cannot walk through
var rugs: Array = []                   # [material name, ShaderMaterial] for Flat to add
var _placed: Array[Rect2] = []         # taken parts of the floor, X and Z

func _init(builder: MeshBuilder, random: RandomNumberGenerator, name: String) -> void:
	b = builder
	rng = random
	theme = THEMES[name]

## Which theme a flat gets: by how the people live and by the country.
static func theme_of(care: float, russian: bool, r: RandomNumberGenerator) -> String:
	if not russian:
		return ["serbian", "serbian", "modern", "white"][r.randi() % 4]
	if care < 0.3:
		return ["modern", "white"][r.randi() % 2]
	if care < 0.6:
		return ["soviet", "modern", "soviet"][r.randi() % 3]
	return ["soviet", "shabby"][r.randi() % 2]

## Parts of the floor that must stay free: in front of doorways and around the entrance.
func keep_free(rects: Array[Rect2]) -> void:
	_placed.append_array(rects)

## room: [x a, x b, z a, z b, ..., kind]. windows: the z of the walls with windows of this room.
func room(r: Array, role: String, windows: Array[float]) -> void:
	var rect := Rect2(r[0], minf(r[2], r[3]), r[1] - r[0], absf(r[3] - r[2]))
	var fabric: Color = theme["fabric"][rng.randi() % theme["fabric"].size()]
	match role:
		"living":
			var sofa := _put(rect, windows, 2.0, 0.9, false)
			if sofa:
				_sofa(sofa, fabric)
				if theme["wall_rug"] and not _at_window(sofa, windows):
					_wall_rug(sofa, 2.0, 1.3)
			var unit := _put(rect, windows, minf(3.0, rect.size.x - 0.4), 0.5, true)
			if unit:
				_wall_unit(unit)
			var tv := _put(rect, windows, 1.2, 0.45, false)
			if tv:
				_tv_stand(tv)
			var chair := _put(rect, windows, 0.8, 0.8, false)
			if chair:
				_armchair(chair, fabric)
			_middle(rect, Vector2(1.0, 0.6), func(c: Vector3) -> void: _table(c, Vector3(1.0, 0.45, 0.6)))
			if theme["rug"]:
				_rug(rect, Vector2(2.0, 3.0))
		"bedroom":
			var wide := 1.6 if rect.size.x > 2.9 and rect.size.y > 2.9 else 0.9
			var bed := _put(rect, windows, wide, 2.0, true)          # the headboard would cover a window
			var low := bed.is_empty()
			if low:
				bed = _put(rect, windows, wide, 2.0, false)
			if bed:
				_bed(bed, wide, fabric, not low)
				if theme["wall_rug"] and rng.randf() < 0.5 and not low:
					_wall_rug(bed, minf(wide + 0.6, 2.0), 1.2)
			var robe := _put(rect, windows, 1.4 if rect.size.x > 3.0 else 1.0, 0.6, true)
			if robe:
				_wardrobe(robe)
			var desk := _put(rect, windows, 1.2, 0.6, false)
			if desk:
				_desk(desk)
			if theme["rug"] and rng.randf() < 0.6:
				_rug(rect, Vector2(1.6, 2.2))
		"kitchen":
			var length := minf(2.6, maxf(rect.size.x, rect.size.y) - 1.2)
			var run := _put(rect, windows, length, 0.6, true, true)
			var upper := not run.is_empty()            # no cabinets on the wall over a window
			if not upper:
				run = _put(rect, windows, length, 0.6, false, true)
			if run:
				_kitchen(run, upper)
			var fridge := _put(rect, windows, 0.6, 0.65, true)
			if fridge:
				_fridge(fridge)
			_middle(rect, Vector2(1.0, 0.7), func(c: Vector3) -> void:
				_table(c, Vector3(1.0, 0.75, 0.7))
				for s: float in [-1.0, 1.0]:
					_chair(c + Vector3(0, 0, s * 0.55), Vector3(0, 0, -s)))
		"bath":
			var tub := _put(rect, windows, minf(1.7, maxf(rect.size.x, rect.size.y) - 0.1), 0.72, false, true)
			if tub:
				_tub(tub)
			var sink := _put(rect, windows, 0.55, 0.45, false)
			if sink:
				_sink(sink)
			var wc := _put(rect, windows, 0.45, 0.7, false)
			if wc:
				_toilet(wc)
		"hall":
			var robe := _put(rect, windows, 1.0, 0.45, true)
			if robe:
				_wardrobe(robe)
			var shoes := _put(rect, windows, 0.8, 0.32, false)
			if shoes:
				_box(shoes, Vector3(0, 0.25, 0.16), Vector3(0.8, 0.5, 0.32), theme["front"])
				_box(shoes, Vector3(0, 1.45, 0.02), Vector3(0.5, 0.8, 0.02), Color(0.6, 0.66, 0.7), "glass")

# --- Placement ---------------------------------------------------------------

## A place along a wall for a thing `wide` along it and `deep` into the room: [middle of its back at the wall, along, into], or [].
## Tall things keep away from the walls with windows. `long` prefers the longer walls.
func _put(rect: Rect2, windows: Array[float], wide: float, deep: float, tall: bool, long := false) -> Array:
	var sides := [
		[Vector3(rect.position.x, 0, rect.position.y), Vector3.RIGHT, Vector3.BACK, rect.size.x, rect.position.y],
		[Vector3(rect.end.x, 0, rect.end.y), Vector3.LEFT, Vector3.FORWARD, rect.size.x, rect.end.y],
		[Vector3(rect.position.x, 0, rect.end.y), Vector3.FORWARD, Vector3.RIGHT, rect.size.y, INF],
		[Vector3(rect.end.x, 0, rect.position.y), Vector3.BACK, Vector3.LEFT, rect.size.y, INF],
	]
	var order := [0, 1, 2, 3]
	order.shuffle()
	if long:
		order.sort_custom(func(a: int, c: int) -> bool: return sides[a][3] > sides[c][3])
	for k: int in order:
		var s: Array = sides[k]
		if tall and windows.any(func(z: float) -> bool: return absf(z - s[4]) < 0.05):
			continue
		var length: float = s[3]
		if wide > length - 0.1 or deep > (rect.size.y if k < 2 else rect.size.x) - 0.9:
			continue
		var steps := int((length - wide - 0.1) / 0.1)
		var start := rng.randi() % (steps + 1)
		for t in steps + 1:
			var x := 0.05 + float((start + t) % (steps + 1)) * 0.1 + wide / 2
			var at: Vector3 = s[0] + s[1] * x
			var foot := _rect(at, s[1], s[2], wide, deep)
			if _placed.all(func(q: Rect2) -> bool: return not q.intersects(foot.grow(-0.01))):
				_placed.append(foot)
				return [at, s[1], s[2]]
	return []

## Does a place that _put found stand at a wall with windows?
func _at_window(p: Array, windows: Array[float]) -> bool:
	var along: Vector3 = p[1]
	return absf(along.x) > 0.5 and windows.any(func(z: float) -> bool: return absf(z - (p[0] as Vector3).z) < 0.05)

func _rect(at: Vector3, along: Vector3, into: Vector3, wide: float, deep: float) -> Rect2:
	var a := at - along * wide / 2
	var c := at + along * wide / 2 + into * deep
	return Rect2(minf(a.x, c.x), minf(a.z, c.z), absf(c.x - a.x), absf(c.z - a.z))

## A thing in the middle of the room, if the floor there is free.
func _middle(rect: Rect2, size: Vector2, draw: Callable) -> void:
	var c := rect.get_center()
	var foot := Rect2(c - size / 2 - Vector2(0.6, 0.6), size + Vector2(1.2, 1.2))
	if rect.size.x < size.x + 1.6 or rect.size.y < size.y + 1.6 or not _placed.all(func(q: Rect2) -> bool: return not q.intersects(foot)):
		return
	_placed.append(foot)
	draw.call(Vector3(c.x, 0, c.y))

# --- Things --------------------------------------------------------------------

## A box in the axes of a thing: x along the wall, y up, z into the room from the wall.
func _box(p: Array, center: Vector3, size: Vector3, col: Color, mat := "plain", solid := false) -> void:
	var along: Vector3 = p[1]
	var into: Vector3 = p[2]
	var c: Vector3 = p[0] + along * center.x + Vector3.UP * center.y + into * center.z
	b.box(mat, c, size, col, Basis(along, Vector3.UP, into))
	if solid:
		solids.append([c, (along * size.x + Vector3.UP * size.y + into * size.z).abs()])

func _sofa(p: Array, col: Color) -> void:
	_box(p, Vector3(0, 0.22, 0.45), Vector3(2.0, 0.44, 0.9), col, "plain", true)
	_box(p, Vector3(0, 0.62, 0.12), Vector3(2.0, 0.5, 0.24), col * 0.92)
	for s: float in [-1.0, 1.0]:
		_box(p, Vector3(s * 0.92, 0.55, 0.45), Vector3(0.16, 0.3, 0.9), col * 0.88)
	for s: float in [-0.5, 0.5]:
		_box(p, Vector3(s, 0.47, 0.5), Vector3(0.94, 0.08, 0.66), col * 1.06)

func _armchair(p: Array, col: Color) -> void:
	_box(p, Vector3(0, 0.22, 0.4), Vector3(0.8, 0.44, 0.8), col, "plain", true)
	_box(p, Vector3(0, 0.62, 0.1), Vector3(0.8, 0.5, 0.2), col * 0.92)
	for s: float in [-1.0, 1.0]:
		_box(p, Vector3(s * 0.34, 0.55, 0.4), Vector3(0.12, 0.25, 0.8), col * 0.88)

func _bed(p: Array, wide: float, col: Color, headboard := true) -> void:
	var wood: Color = theme["wood"]
	_box(p, Vector3(0, 0.2, 1.0), Vector3(wide, 0.4, 2.0), wood, "plain", true)
	_box(p, Vector3(0, 0.47, 1.02), Vector3(wide - 0.06, 0.14, 1.94), Color(0.9, 0.9, 0.88))
	_box(p, Vector3(0, 0.56, 1.25), Vector3(wide - 0.02, 0.06, 1.4), col)
	for k in (2 if wide > 1.2 else 1):
		_box(p, Vector3((k - 0.5) * 0.7 if wide > 1.2 else 0.0, 0.6, 0.3), Vector3(0.6, 0.14, 0.4), Color(0.94, 0.94, 0.92))
	_box(p, Vector3(0, 0.55 if headboard else 0.35, 0.03), Vector3(wide + 0.04, 1.1 if headboard else 0.7, 0.06), wood)
	for s: float in [-1.0, 1.0]:
		if rng.randf() < 0.7:
			_box(p, Vector3(s * (wide / 2 + 0.28), 0.25, 0.22), Vector3(0.45, 0.5, 0.4), wood * 1.05, "plain", true)

func _wardrobe(p: Array) -> void:
	var front: Color = theme["front"]
	var w: float = _width(p)
	_box(p, Vector3(0, 1.05, 0.3), Vector3(w, 2.1, 0.6), front, "plain", true)
	var doors := maxi(2, roundi(w / 0.5))
	for k in doors:
		var x := -w / 2 + w / doors * (k + 0.5)
		_box(p, Vector3(x, 1.05, 0.605), Vector3(w / doors - 0.02, 2.0, 0.01), front * 0.96)
		_box(p, Vector3(x + (0.18 if k % 2 == 0 else -0.18) * w / doors * 2, 1.1, 0.62), Vector3(0.02, 0.22, 0.02), Color(1.4, 1.35, 1.2), "metal")
	if rng.randf() < 0.5:
		_box(p, Vector3(0, 2.2, 0.3), Vector3(w * 0.8, 0.2, 0.45), Color(0.6, 0.5, 0.36))       # boxes on top

## The width of the place that _put found, from the floor that it took.
func _width(p: Array) -> float:
	var foot := _placed[-1]
	var along: Vector3 = p[1]
	return foot.size.x if absf(along.x) > 0.5 else foot.size.y

func _wall_unit(p: Array) -> void:
	var w := _width(p)
	var wood: Color = theme["wood"]
	_box(p, Vector3(0, 1.1, 0.25), Vector3(w, 2.2, 0.5), wood, "plain", true)
	var parts := maxi(3, roundi(w / 0.8))
	for k in parts:
		var x := -w / 2 + w / parts * (k + 0.5)
		var glass := k == parts / 2
		_box(p, Vector3(x, 0.4, 0.505), Vector3(w / parts - 0.03, 0.7, 0.01), wood * 1.1)
		_box(p, Vector3(x, 1.4, 0.505), Vector3(w / parts - 0.03, 1.2, 0.01), Color(0.3, 0.33, 0.36) if glass else wood * 1.1, "glass" if glass else "plain")
		if glass:
			for y: float in [1.05, 1.45, 1.85]:
				for q in 3:
					_box(p, Vector3(x - 0.2 + q * 0.2, y, 0.3), Vector3(0.08, 0.16, 0.08), Color(0.85, 0.88, 0.9))       # crystal and cups

func _tv_stand(p: Array) -> void:
	var wood: Color = theme["wood"]
	_box(p, Vector3(0, 0.25, 0.22), Vector3(1.2, 0.5, 0.45), wood, "plain", true)
	if theme["crt"]:
		_box(p, Vector3(0, 0.78, 0.25), Vector3(0.62, 0.52, 0.45), Color(0.15, 0.15, 0.16))
		_box(p, Vector3(0, 0.79, 0.476), Vector3(0.48, 0.38, 0.01), Color(0.08, 0.1, 0.1), "glass")
	else:
		_box(p, Vector3(0, 0.95, 0.1), Vector3(1.1, 0.64, 0.04), Color(0.05, 0.05, 0.06))
		_box(p, Vector3(0, 0.95, 0.121), Vector3(1.06, 0.6, 0.004), Color(0.03, 0.04, 0.05), "glass")

func _desk(p: Array) -> void:
	var wood: Color = theme["wood"]
	_box(p, Vector3(0, 0.73, 0.3), Vector3(1.2, 0.04, 0.6), wood, "plain", true)
	for s: float in [-1.0, 1.0]:
		_box(p, Vector3(s * 0.57, 0.36, 0.3), Vector3(0.04, 0.72, 0.58), wood)
	_chair(p[0] + (p[2] as Vector3) * 0.85, -(p[2] as Vector3))
	if rng.randf() < 0.5:
		_box(p, Vector3(-0.35, 0.95, 0.25), Vector3(0.35, 0.4, 0.03), Color(0.06, 0.06, 0.07))       # a monitor

## A chair that looks to `face`.
func _chair(c: Vector3, face: Vector3) -> void:
	var wood: Color = theme["wood"]
	var q := [c, Vector3.UP.cross(face), face]
	_box(q, Vector3(0, 0.45, 0), Vector3(0.42, 0.04, 0.42), wood)
	_box(q, Vector3(0, 0.7, -0.19), Vector3(0.42, 0.45, 0.03), wood)
	for x: float in [-0.18, 0.18]:
		for z: float in [-0.18, 0.18]:
			_box(q, Vector3(x, 0.22, z), Vector3(0.03, 0.44, 0.03), wood * 0.9)

func _table(c: Vector3, size: Vector3) -> void:
	var wood: Color = theme["wood"]
	var q := [c, Vector3.RIGHT, Vector3.BACK]
	_box(q, Vector3(0, size.y - 0.02, 0), Vector3(size.x, 0.04, size.z), wood)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			_box(q, Vector3(x * (size.x / 2 - 0.05), size.y / 2, z * (size.z / 2 - 0.05)), Vector3(0.04, size.y, 0.04), wood * 0.9)
	solids.append([c + Vector3.UP * size.y / 2, size])

func _kitchen(p: Array, upper := true) -> void:
	var w := _width(p)
	var front: Color = theme["front"]
	var top := Color(0.3, 0.3, 0.3) if theme["front"].get_luminance() > 0.6 else Color(0.82, 0.8, 0.74)
	_box(p, Vector3(0, 0.43, 0.3), Vector3(w, 0.86, 0.58), front, "plain", true)
	_box(p, Vector3(0, 0.88, 0.3), Vector3(w + 0.02, 0.04, 0.62), top)
	# The stove at the left end with four rings and an oven, the sink at the right end, doors of cabinets between and above.
	var stove := -w / 2 + 0.3
	var n := maxi(1, roundi((w - 0.6) / 0.6))
	for k in n:
		var x := -w / 2 + 0.6 + (w - 0.6) / n * (k + 0.5)
		_box(p, Vector3(x, 0.43, 0.595), Vector3((w - 0.6) / n - 0.02, 0.8, 0.01), front * 0.95)
	n = maxi(2, roundi(w / 0.6))
	for k in n if upper else 0:
		_box(p, Vector3(-w / 2 + w / n * (k + 0.5), 1.8, 0.18), Vector3(w / n - 0.02, 0.7, 0.35), front * 0.97)       # cabinets on the wall
	_box(p, Vector3(stove, 0.465, 0.31), Vector3(0.58, 0.93, 0.62), Color(0.9, 0.9, 0.88))      # higher and deeper than the rest, else they flicker
	_box(p, Vector3(stove, 0.42, 0.625), Vector3(0.48, 0.42, 0.012), Color(0.12, 0.12, 0.13), "glass")
	_box(p, Vector3(stove, 0.7, 0.64), Vector3(0.4, 0.025, 0.03), Color(1.4, 1.4, 1.4), "metal")
	for q: Vector2 in [Vector2(-0.13, 0.17), Vector2(0.13, 0.17), Vector2(-0.13, 0.43), Vector2(0.13, 0.43)]:
		_box(p, Vector3(stove + q.x, 0.937, q.y), Vector3(0.16, 0.012, 0.16), Color(0.1, 0.1, 0.1))
	var sink := w / 2 - 0.45
	_box(p, Vector3(sink, 0.906, 0.3), Vector3(0.5, 0.01, 0.4), Color(1.3, 1.3, 1.3), "metal")
	_box(p, Vector3(sink, 1.02, 0.08), Vector3(0.03, 0.25, 0.03), Color(1.5, 1.5, 1.5), "metal")

func _fridge(p: Array) -> void:
	var col := Color(0.92, 0.92, 0.9) if rng.randf() < 0.8 else Color(0.5, 0.52, 0.54)
	_box(p, Vector3(0, 0.9, 0.32), Vector3(0.6, 1.8, 0.64), col, "plain", true)
	_box(p, Vector3(0, 1.32, 0.645), Vector3(0.58, 0.004, 0.01), col * 0.7)
	_box(p, Vector3(0.24, 1.0, 0.66), Vector3(0.025, 0.4, 0.03), Color(0.7, 0.7, 0.7))

func _tub(p: Array) -> void:
	var w := _width(p)
	_box(p, Vector3(0, 0.28, 0.36), Vector3(w, 0.56, 0.72), Color(0.95, 0.95, 0.94), "plain", true)
	_box(p, Vector3(0, 0.561, 0.36), Vector3(w - 0.12, 0.004, 0.6), Color(0.78, 0.82, 0.84))
	_box(p, Vector3(w / 2 - 0.15, 1.0, 0.05), Vector3(0.05, 0.3, 0.05), Color(1.5, 1.5, 1.5), "metal")

func _sink(p: Array) -> void:
	_box(p, Vector3(0, 0.82, 0.22), Vector3(0.55, 0.14, 0.45), Color(0.96, 0.96, 0.95), "plain", true)
	_box(p, Vector3(0, 0.45, 0.12), Vector3(0.12, 0.7, 0.12), Color(0.94, 0.94, 0.92))
	_box(p, Vector3(0, 1.45, 0.02), Vector3(0.5, 0.6, 0.02), Color(0.6, 0.66, 0.7), "glass")

func _toilet(p: Array) -> void:
	_box(p, Vector3(0, 0.2, 0.42), Vector3(0.38, 0.4, 0.5), Color(0.96, 0.96, 0.95), "plain", true)
	_box(p, Vector3(0, 0.6, 0.1), Vector3(0.4, 0.36, 0.18), Color(0.96, 0.96, 0.95))

# --- Carpets ---------------------------------------------------------------------

func _carpet_material() -> String:
	var m := ShaderMaterial.new()
	m.shader = Flat.WALLS
	var c: Array = RUGS[rng.randi() % RUGS.size()]
	m.set_shader_parameter("base", c[0])
	m.set_shader_parameter("ink", c[1])
	m.set_shader_parameter("pattern", [3, 4, 2][rng.randi() % 3])
	m.set_shader_parameter("scale", 0.7)
	m.set_shader_parameter("age", 0.0)
	m.set_shader_parameter("seed", rng.randf() * 50.0)
	var name := "carpet_%d" % rugs.size()
	rugs.append([name, m])
	return name

func _rug(rect: Rect2, size: Vector2) -> void:
	var s := Vector2(minf(size.x, rect.size.x - 0.6), minf(size.y, rect.size.y - 0.6))
	if s.x < 1.0 or s.y < 1.0:
		return
	var c := rect.get_center()
	var mat := _carpet_material()
	var y := Flat.FLOOR + 0.012
	b.quad(mat, Vector3(c.x - s.x / 2, y, c.y + s.y / 2), Vector3(c.x + s.x / 2, y, c.y + s.y / 2), Vector3(c.x + s.x / 2, y, c.y - s.y / 2), Vector3(c.x - s.x / 2, y, c.y - s.y / 2))

## The old carpet on the wall above a sofa or a bed.
func _wall_rug(p: Array, wide: float, high: float) -> void:
	var mat := _carpet_material()
	var along: Vector3 = p[1]
	var o: Vector3 = p[0] + (p[2] as Vector3) * 0.015 + Vector3.UP * 0.9
	b.quad(mat, o - along * wide / 2, o + along * wide / 2, o + along * wide / 2 + Vector3.UP * high, o - along * wide / 2 + Vector3.UP * high)
