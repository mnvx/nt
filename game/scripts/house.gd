class_name House
extends RefCounted
## Makes the meshes of buildings. Long panel houses follow a list of bays per section.
## Every other building takes its real outline from the map and gets one of a few styles.
## Local axes of a long house: the entrances look at +Z, the ground is at y = 0.

const PLINTH := 1.1
const SECTION_W := 22.8
## w2, w3: a window with two or three panes, l: loggia, st: the staircase above an entrance.
const KITS := {
	"1605": {
		"front": [["w2", 3.2], ["w2", 3.2], ["w3", 3.2], ["st", 3.6], ["w3", 3.2], ["w2", 3.2], ["w2", 3.2]],
		"back": [["w2", 3.2], ["l", 3.4], ["w2", 3.2], ["w3", 3.2], ["w2", 3.2], ["l", 3.4], ["w2", 3.2]],
		"wall": "panel", "accent": "accent",
	},
	"p47": {
		"front": [["w2", 3.2], ["w3", 3.2], ["l", 3.4], ["st", 3.2], ["l", 3.4], ["w3", 3.2], ["w2", 3.2]],
		"back": [["w3", 3.2], ["l", 3.4], ["w2", 3.2], ["w2", 3.2], ["w2", 3.2], ["l", 3.4], ["w3", 3.2]],
		"wall": "panel_light", "accent": "accent_blue",
	},
	"p9": {
		"front": [["w2", 3.2], ["l", 3.4], ["w3", 3.2], ["st", 3.2], ["w3", 3.2], ["l", 3.4], ["w2", 3.2]],
		"back": [["l", 3.4], ["w2", 3.2], ["w3", 3.2], ["w2", 3.2], ["w3", 3.2], ["w2", 3.2], ["l", 3.4]],
		"wall": "tile", "accent": "accent_green",
	},
	"p47_tile": {
		"front": [["yl", 2.9], ["w3", 4.4], ["s", 4.1], ["s", 4.1], ["w3", 4.4], ["yr", 2.9]],
		"back": [["yl", 2.9], ["w3", 4.4], ["w2", 4.1], ["w2", 4.1], ["w3", 4.4], ["yr", 2.9]],
		"wall": "glazed_white", "accent": "glazed_yellow", "seam": "seam_yellow", "niches": true,
	},
	"k5": {
		"front": [["w2", 3.2], ["w3", 3.2], ["w2", 3.4], ["st", 3.2], ["w2", 3.4], ["w3", 3.2], ["w2", 3.2]],
		"back": [["w2", 3.2], ["l", 3.4], ["w2", 3.2], ["w3", 3.2], ["w2", 3.2], ["l", 3.4], ["w2", 3.2]],
		"wall": "beige", "accent": "white",
	},
	# The series 1-335 with 5 floors, by old pictures of Venyukovo on pastvu.com: white panels, painted balconies, two windows on every floor of an end wall.
	"k335": {
		"front": [["w3", 3.1], ["b", 3.1], ["w2", 2.0], ["sw", 2.2], ["w2", 2.0], ["b", 3.1], ["w3", 3.1]],
		"back": [["w3", 3.1], ["b", 3.1], ["w2", 3.1], ["w2", 3.1], ["b", 3.1], ["w3", 3.1]],
		"ends": [["x", 2.6], ["w2", 3.0], ["w2", 3.0], ["x", 2.6]],
		"wall": "white", "accent": "white", "section": 18.6, "roof": "vents",
	},
	# Houses of the fifties and sixties with 3 or 4 floors, brick, with a hipped roof.
	"k4": {
		"front": [["w2", 3.0], ["b", 3.2], ["w2", 2.6], ["sw", 2.8], ["w2", 2.6], ["b", 3.2], ["w2", 3.0]],
		"back": [["w2", 3.0], ["w2", 3.0], ["b", 3.2], ["w2", 2.0], ["b", 3.2], ["w2", 3.0], ["w2", 3.0]],
		"ends": [["x", 2.0], ["w2", 3.0], ["w2", 3.0], ["x", 2.0]],
		"wall": "old_brick", "accent": "white", "section": 20.4, "roof": "hip", "smooth": true,
	},
}
## Balconies of Venyukovo: slabs in the colors of the old pictures.
const SLABS := [Color(0.42, 0.56, 0.7), Color(0.75, 0.62, 0.4), Color(0.86, 0.86, 0.84), Color(0.5, 0.64, 0.5), Color(0.86, 0.86, 0.84), Color(0.66, 0.42, 0.34)]
const TINPLATE := [Color(0.36, 0.16, 0.13), Color(0.2, 0.32, 0.24), Color(0.42, 0.42, 0.42), Color(0.5, 0.5, 0.49), Color(0.3, 0.2, 0.15), Color(0.2, 0.27, 0.38)]

var _b := MeshBuilder.new()
var _rng := RandomNumberGenerator.new()
var _h := 2.8                     # height of one level
var _wall := "panel"
var _accent := "accent"
var _seam := "seam"
var _frame := "frame"
var _k := 1.0                     # width scale of the bays
var _smooth := false              # no joints between panels
var _paint := Color.WHITE         # of the walls
var _holes: Array[Array] = []     # doors: the middle of the threshold and the direction out. Walls leave a hole there
var _closed: Array[Array] = []    # doors without a staircase behind them: the wall has no window there, but no hole

## How many entrances a long house has.
static func sections_of(kit_name: String, length: float) -> int:
	return maxi(1, roundi(length / KITS[kit_name].get("section", SECTION_W)))

static func entrance_x(section: int, length: float, sections: int) -> float:
	return -length / 2 + length / sections * (section + 0.5)

## What the flats of one entrance of a long house need, in the axes of its door: the depth of the house,
## the ends of the section and the bays of both facades as [kind, x0, x1]. See Flat.
static func flat_plan(kit_name: String, length: float, depth: float, sections: int, s: int) -> Dictionary:
	var kit: Dictionary = KITS[kit_name]
	var k: float = length / (kit.get("section", SECTION_W) * sections)
	var step := length / sections
	var x0 := -length / 2
	var shift := entrance_x(s, length, sections) - 0.7
	var front := []
	var x := x0 + s * step
	for bay: Array in kit["front"]:
		front.append([bay[0], x - shift, x + bay[1] * k - shift])
		x += bay[1] * k
	var back := []
	x = x0 + (s + 1) * step
	for bay: Array in kit["back"]:
		back.append([bay[0], x - bay[1] * k - shift, x - shift])
		x -= bay[1] * k
	return {"depth": depth, "x0": x0 + s * step - shift, "x1": x0 + (s + 1) * step - shift, "front": front, "back": back}

# --- Private houses that open ------------------------------------------------

static var _homes := {}
static var _homes_lock := Mutex.new()

## What is behind the door of a private house: {"frame": the axes of its rooms in the tile, "spec": for Flat.setup without the seed},
## or {} if it is not a private house or too small. A big house gets a hall from the door, a small one a hall, a bathroom and a room.
static func home_plan(d: Dictionary) -> Dictionary:
	if d["style"] != "cottage" or d.get("porch_doors", []).is_empty() or d["rings"].size() > 1:
		return {}
	var id := int(d["id"])
	_homes_lock.lock()
	var known: Variant = _homes.get(id)
	_homes_lock.unlock()
	if known != null:
		return known
	var q: Array = d["porch_doors"][0]
	var n := Vector3(q[2], 0, -q[3])
	var door := Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), Vector3(q[0], float(d["y"]) + 0.4, -q[1]))
	var high := (2.7 if d.has("pitch") else 2.8) - 0.2
	var out := {}
	# A big house: the axes turn so that the wall with the door is at x = 0 and looks to +X.
	var big := door * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3.ZERO)
	var walls := _home_walls(d, big)
	var inner := _inner_of(walls[0], 0.2)
	var r := _grow(inner, Rect2(-4.2, -1.7, 4.0, 3.4), [0, 2, 3])
	if r.size.y >= 6.8 and r.size.x >= 5.0:
		out = {"frame": big, "spec": {"x0": r.position.x, "x1": -0.2, "front": r.end.y, "back": r.position.y, "door_z": 0.0, "door_at_x1": true,
			"front_bays": Flat.bays_on(walls[1], true, r.end.y + 0.2, r.position.x, -0.2, 0), "back_bays": Flat.bays_on(walls[1], true, r.position.y - 0.2, r.position.x, -0.2, 0),
			"end_bays": Flat.bays_on(walls[1], false, r.position.x - 0.2, r.position.y, r.end.y, 0), "level": 0, "high": high, "mirrored": false}}
	else:
		# A small house in the axes of the door: the door wall at z = 0, the house behind it.
		walls = _home_walls(d, door)
		inner = _inner_of(walls[0], 0.2)
		r = _grow(inner, Rect2(-0.8, -4.7, 1.6, 4.5), [0, 1, 2])
		if r.size.x >= 2.4 and r.size.y >= 4.5 and r.position.x <= -0.7 and r.end.x >= 0.7:
			out = {"frame": door, "spec": {"small": true, "x0": r.position.x, "x1": r.end.x, "front": -0.2, "back": r.position.y, "door_x": 0.0,
				"back_bays": Flat.bays_on(walls[1], true, r.position.y - 0.2, r.position.x, r.end.x, 0), "level": 0, "high": high, "mirrored": false}}
	_homes_lock.lock()
	_homes[id] = out
	_homes_lock.unlock()
	return out

## The outline of a house in the given axes, and its walls for Flat.bays_on.
static func _home_walls(d: Dictionary, axes: Transform3D) -> Array:
	var back := axes.affine_inverse()
	var pts := PackedVector2Array()
	for c: Array in d["rings"][0]:
		var p := back * Vector3(c[0], axes.origin.y, -c[1])
		pts.append(Vector2(p.x, p.z))
	var walls := []
	for i in pts.size():
		walls.append([pts[i], pts[(i + 1) % pts.size()], "cottage", 3.2, false])
	return [pts, walls]

## The outline moved inside by `by`, the inner faces of the walls.
static func _inner_of(pts: PackedVector2Array, by: float) -> PackedVector2Array:
	var inner := PackedVector2Array()
	for g: PackedVector2Array in Geometry2D.offset_polygon(pts, -by, Geometry2D.JOIN_MITER):
		if absf(_area(g)) > absf(_area(inner)) and absf(_area(g)) < absf(_area(pts)):
			inner = g
	return inner

static func _inside(inner: PackedVector2Array, r: Rect2) -> bool:
	var out := 0.0
	for g: PackedVector2Array in Geometry2D.clip_polygons(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), inner):
		out += absf(_area(g))
	return out < 0.05

## The rectangle grows by 0.25 m to the sides that are given (0 -X, 1 +X, 2 -Z, 3 +Z) while it stays in the outline.
static func _grow(inner: PackedVector2Array, r: Rect2, sides: Array) -> Rect2:
	if inner.is_empty() or not _inside(inner, r):
		return Rect2()
	var moved := true
	while moved:
		moved = false
		for k: int in sides:
			var g := r.grow_individual(0.25 if k == 0 else 0.0, 0.25 if k == 2 else 0.0, 0.25 if k == 1 else 0.0, 0.25 if k == 3 else 0.0)
			if g.size.x <= 14.0 and g.size.y <= 14.0 and _inside(inner, g):
				r = g
				moved = true
	return r

## What the flats behind a door of a house by its outline need, in the axes of the door (mirrored like its staircase):
## the outline, the same 0.35 m inside (the inner faces of the walls), and its walls [from, to, style, bay width, blind].
static func outline_plan(d: Dictionary, t: Transform3D, mirrored: bool) -> Dictionary:
	var back := t.affine_inverse()
	var pts := PackedVector2Array()
	for c: Array in d["rings"][0]:
		var q := back * Vector3(c[0], t.origin.y, -c[1])
		pts.append(Vector2(-q.x if mirrored else q.x, q.z))
	var style: String = d["style"]
	var bay: float = {"public": 3.0, "classic": 3.3}.get(style, 3.2)
	var blind: Array = d.get("blind", [[]])[0]
	var walls := []
	for i in pts.size():
		walls.append([pts[i], pts[(i + 1) % pts.size()], style, bay, i < blind.size() and blind[i] == 1])
	var inner := PackedVector2Array()
	for g: PackedVector2Array in Geometry2D.offset_polygon(pts, -0.35, Geometry2D.JOIN_MITER):
		if absf(_area(g)) > absf(_area(inner)) and absf(_area(g)) < absf(_area(pts)):
			inner = g
	return {"outline": pts, "inner": inner, "edges": walls}

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a / 2

## The doors of a long house in its own axes. See the axes of a door in stairs.gd.
static func long_door(section: int, length: float, depth: float, sections: int) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(entrance_x(section, length, sections) - 0.7, 0.49, depth / 2))

## Door number `i` of a house with an outline: [place, floor of the flats above the door, how far the door stands from the wall, floors, painting].
static func outline_door(d: Dictionary, i: int) -> Array:
	var q: Array = d["doors"][i]
	var n := Vector3(q[2], 0, -q[3])
	var turn := Basis(Vector3.UP.cross(n), Vector3.UP, n)
	var o := Vector3(q[0], d["y"], -q[1])
	match d["style"]:
		"series":
			return [Transform3D(turn, o + turn.x * 3.5 + Vector3.UP * 0.22), PLINTH - 0.22, 0.175, int(d["levels"]), "mural_%d" % (_mural_of(d, o) % 4)]
		"custom":
			# The parts of the house have different heights.
			var levels := int(d["levels"])
			var least := INF
			for part: Dictionary in d["parts"]:
				for w: Dictionary in part["walls"]:
					var a := Vector2(w["a"][0], w["a"][1])
					var b := Vector2(w["b"][0], w["b"][1])
					var at := Vector2(q[0], q[1])
					var far := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))
					if far < least:
						least = far
						levels = int(part["levels"])
			return [Transform3D(turn, o + Vector3.UP * 0.3), d["ground"] - 0.3, 0.2, levels, ""]
		"look":
			return [Transform3D(turn, o + Vector3.UP * 0.3), d["ground"] - 0.3, 0.2, int(d["levels"]), ""]
		"classic":
			return [Transform3D(turn, o + Vector3.UP * 0.3), d["ground"] - 0.3, 0.2, int(d["levels"]) - 1, ""]
		"public":
			return [Transform3D(turn, o + Vector3.UP * 0.3), 0.3, 0.2, int(d["levels"]), ""]
		"shop":
			return [Transform3D(turn, o + Vector3.UP * 0.3), 3.7, 0.2, int(d["levels"]) - 1, ""]
	return [Transform3D(turn, o + Vector3.UP * 0.3), PLINTH - 0.3, 0.2, int(d["levels"]), ""]

## The entrances of 22 k1 have paintings in the order of the walls.
static func _mural_of(d: Dictionary, at: Vector3) -> int:
	var best := 0
	var least := INF
	var count := 0
	for wall: Dictionary in d["walls"]:
		var a := Vector3(wall["a"][0], at.y, -wall["a"][1])
		var u := (Vector3(wall["b"][0], at.y, -wall["b"][1]) - a).normalized()
		var x := 0.0
		for bay: Array in wall["bays"]:
			if bay[0] == "st":
				var far := at.distance_to(a + u * (x + bay[1] / 2))
				if far < least:
					least = far
					best = count
				count += 1
			x += bay[1]
	return best

static func build_long(materials: Dictionary, kit_name: String, length: float, depth: float, levels: int, sections: int, rng_seed: int) -> ArrayMesh:
	var h := House.new()
	h._rng.seed = rng_seed
	h._long(KITS[kit_name], length, depth, levels, sections)
	return h._b.build(materials)

func _long(kit: Dictionary, length: float, depth: float, levels: int, sections: int) -> void:
	_wall = kit["wall"]
	_accent = kit["accent"]
	_seam = kit.get("seam", "seam")
	var niches: bool = kit.has("niches")
	_smooth = kit.has("smooth")
	_k = length / (kit.get("section", SECTION_W) * sections)
	var x0 := -length / 2
	var step := length / sections
	var top := PLINTH + levels * _h
	for s in sections:
		_holes.append([long_door(s, length, depth, sections).origin, Vector3.BACK])
	for level in levels:
		var y := PLINTH + level * _h
		for s in sections:
			_facade(Vector3(x0 + s * step, y, depth / 2), Vector3.BACK, _ends(kit["front"], s == 0, s == sections - 1) if niches else kit["front"], level)
			_facade(Vector3(x0 + (s + 1) * step, y, -depth / 2), Vector3.FORWARD, _ends(kit["back"], s == sections - 1, s == 0) if niches else kit["back"], level)
		for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT]:
			var o := Vector3(side.x * length / 2, y, side.x * depth / 2)
			if kit.has("ends"):
				var sum := 0.0
				for bay: Array in kit["ends"]:
					sum += bay[1]
				var was := _k
				_k = depth / sum
				_facade(o, side, kit["ends"], level)
				_k = was
				continue
			for i in 4:
				var p := o + Vector3.UP.cross(side) * depth / 4 * i
				_face(_wall, p, side, 0, 0, depth / 4, _h, 0, _tint())
				_joints(p, side, depth / 4)
	for q: Array in [[Vector3.BACK, length, depth], [Vector3.FORWARD, length, depth], [Vector3.RIGHT, depth, length], [Vector3.LEFT, depth, length]]:
		var n: Vector3 = q[0]
		_face("plinth", n * q[2] / 2 - Vector3.UP.cross(n) * (q[1] / 2 + 0.05) - Vector3.UP * 5.0, n, 0, 0, q[1] + 0.1, PLINTH + 5.0, 0.05)
	# The top of the plinth is the floor of the niches. There is none above the entrances.
	for z: float in [depth / 2 - 0.65, -depth / 2 + 0.65]:
		var x := x0 - 0.05
		for s in sections + 1:
			var to := entrance_x(s, length, sections) - 1.7 if s < sections else length / 2 + 0.05
			_b.quad("plinth", Vector3(x, PLINTH, z + 0.7), Vector3(to, PLINTH, z + 0.7), Vector3(to, PLINTH, z - 0.7), Vector3(x, PLINTH, z - 0.7))
			x = to + 3.4
	if kit.get("roof", "") == "hip":
		var ring: Array[Vector3] = [Vector3(-length / 2, top, depth / 2), Vector3(length / 2, top, depth / 2), Vector3(length / 2, top, -depth / 2), Vector3(-length / 2, top, -depth / 2)]
		var end := Vector3((length - depth) / 2, top + depth * 0.32, 0)
		_pitched(ring, end * Vector3(-1, 1, 1), end, false, TINPLATE[_rng.randi() % 5])
		for s in sections:
			for x: float in [-4.0, 4.0]:
				_b.box("brick", Vector3(entrance_x(s, length, sections) + x, top + 2.6, -depth / 4), Vector3(0.9, 3.4, 0.6))
			_entrance(entrance_x(s, length, sections), depth / 2)
		return
	_b.box("roof", Vector3(0, top + 0.05, 0), Vector3(length, 0.1, depth))
	for z: float in [-depth / 2, depth / 2]:
		_b.box(_wall, Vector3(0, top + 0.3, z), Vector3(length + 0.2, 0.7, 0.25), Color(0.9, 0.9, 0.9))
	for x: float in [-length / 2, length / 2]:
		_b.box(_wall, Vector3(x, top + 0.3, 0), Vector3(0.25, 0.7, depth), Color(0.9, 0.9, 0.9))
	if niches:
		# The middle of every white part is a bit higher than the rest.
		for s in sections:
			for z: float in [-depth / 2, depth / 2]:
				_b.box(_wall, Vector3(entrance_x(s, length, sections), top + 0.9, z), Vector3(8.2 * _k, 0.6, 0.27))
	for s in sections:
		var ex := entrance_x(s, length, sections)
		if kit.get("roof", "") == "vents":
			# Chimneys of the ventilation, a hatch and an aerial. There is no lift.
			for q: Array in [[-5.4, -1.5], [-1.8, 1.6], [5.0, -1.2]]:
				_b.box("brick", Vector3(ex + q[0], top + 0.7, q[1]), Vector3(1.5, 1.3, 0.6))
				_b.box("plinth", Vector3(ex + q[0], top + 1.4, q[1]), Vector3(1.8, 0.1, 0.9))
			_b.box("roof", Vector3(ex + 2.0, top + 0.5, 2.0), Vector3(1.0, 0.8, 1.0))
			_b.box("metal", Vector3(ex + 0.6, top + 2.4, -0.5), Vector3(0.05, 4.6, 0.05))
			for y: float in [4.2, 4.5]:
				_b.box("metal", Vector3(ex + 0.6, top + y, -0.5), Vector3(1.4, 0.03, 0.03))
			_entrance(ex, depth / 2)
			continue
		# The lift room stands on the roof above each staircase, close to the front.
		_b.box(_wall, Vector3(ex, top + 1.5, depth / 2 - 3.6), Vector3(6.5, 2.9, 5.5), Color(0.86, 0.86, 0.86))
		_b.box("roof", Vector3(ex, top + 3.0, depth / 2 - 3.6), Vector3(6.8, 0.15, 5.8))
		_b.box("metal", Vector3(ex + 1.5, top + 5.0, depth / 2 - 3.6), Vector3(0.05, 4.0, 0.05))
		_entrance(ex, depth / 2)

## A niche at the end of the house has no second half, so there is a blank wall.
func _ends(bays: Array, first: bool, last: bool) -> Array:
	var out := bays.duplicate()
	if first:
		out[0] = ["x", bays[0][1]]
	if last:
		out[-1] = ["x", bays[-1][1]]
	return out

## Half of a yellow niche. Balconies are on every second level, a concrete rib holds each from below.
func _niche(p: Vector3, n: Vector3, w: float, level: int, left: bool) -> void:
	var u := Vector3.UP.cross(n)
	var up := Vector3.UP * _h
	var deep := -n * 1.25
	var white := _wall
	_wall = _accent
	if left:
		_b.quad(_wall, p + u * w + deep, p + u * w, p + u * w + up, p + u * w + deep + up)
	else:
		_b.quad(_wall, p, p + deep, p + deep + up, p + up)
	_window(p + deep, n, w, 1.35, 1.45, _tint())
	_joints(p + deep, n, w)
	_wall = white
	if level % 2 == 0 and level > 0:
		_slab("white", p + u * w / 2 + deep / 2 + Vector3.UP * 0.02, n, Vector3(w, 0.18, 1.25), Color(0.92, 0.92, 0.9))
		_slab(_wall, p + u * w / 2 - n * 0.05 + Vector3.UP * 0.55, n, Vector3(w - 0.03, 1.05, 0.1))
		if _rng.randf() < 0.65:
			_glazing(p, n, 0.03, 1.08, w - 0.03, _h - 0.25, -0.05, 3)
			_face("white", p, n, 0, _h - 0.25, w, _h, -0.05, Color(0.9, 0.9, 0.9))
	elif left:
		var t := 0.1
		var a := p + up + Vector3.DOWN * 0.08
		var b := p + Vector3.UP * 0.9 + deep
		var c := Color(0.93, 0.93, 0.92)
		for s: float in [-t, t]:
			var o := u * s
			if s > 0:
				_b.quad("white", a + o, b - deep * 0.25 + o, b + o, a + deep + o, c)
			else:
				_b.quad("white", a + o, a + deep + o, b + o, b - deep * 0.25 + o, c)
		_b.quad("white", b - deep * 0.25 - u * t, b - deep * 0.25 + u * t, a + u * t, a - u * t, c)

## rings: the outline and its holes in [east, north] meters, y: ground floor, low: lowest ground at the walls.
## Village houses are small and there are many of them, so all houses of a tile go into one mesh.
static func add_village(b: MeshBuilder, d: Dictionary) -> void:
	var h := House.new()
	h._b = b
	h._rng.seed = int(d["id"]) % 100000
	h._outline(d)

static func build_outline(materials: Dictionary, d: Dictionary) -> ArrayMesh:
	var h := House.new()
	h._rng.seed = int(d["id"]) % 100000
	h._outline(d)
	return h._b.build(materials)

## A house from data/corrections, made by its photos.
func _custom(d: Dictionary) -> void:
	var y0: float = d["y"]
	var ground: float = d["ground"]
	_h = d["level"]
	_wall = "granite"
	var school: bool = d.get("look", "") == "school"
	_smooth = not school
	_find_doors(d)
	for q: Array in d.get("doors", []):
		_look_door("custom", Vector3(q[0], y0, -q[1]), Vector3(q[2], 0, -q[3]))
	_frame = "frame" if school else "dark"
	for q: Array in d.get("porches", []):
		_school_porch(Vector3(q[0], y0, -q[1]), Vector3(q[2], y0, -q[3]), q[4])
	for ring: Array in d["rings"]:
		for i in ring.size():
			var c: Array = ring[(i + 1) % ring.size()]
			var a := Vector3(ring[i][0], 0, -ring[i][1])
			var u := Vector3(c[0], 0, -c[1]) - a
			var n := u.normalized().cross(Vector3.UP)
			_face("plinth", a + Vector3.UP * (d["low"] - 1.0), n, 0, 0, u.length(), y0 - d["low"] + 1.4, 0.03)
	for part: Dictionary in d["parts"]:
		var levels := int(part["levels"])
		var col := Color(part["color"][0], part["color"][1], part["color"][2])
		var top := y0 + ground + levels * _h
		for w: Dictionary in part["walls"]:
			var a := Vector3(w["a"][0], y0, -w["a"][1])
			var u := Vector3(w["b"][0], y0, -w["b"][1]) - a
			var length := u.length()
			u /= length
			var n := u.cross(Vector3.UP)
			var sum := 0.0
			for bay: Array in w["bays"]:
				sum += bay[1]
			var x := 0.0
			for bay: Array in w["bays"]:
				var bw: float = bay[1] * length / sum
				if school:
					_face("plinth", a + u * x, n, 0, 0, bw, ground, 0.02)
				else:
					_shop(a + u * x, n, bw, ground)
				var tint := Color(bay[2][0], bay[2][1], bay[2][2]) if bay.size() > 2 else col
				for level in levels + (2 if bay[0] == "lg" else 0):
					_custom_bay(bay[0], a + u * x + Vector3.UP * (ground + level * _h), n, bw, level, levels, col, tint)
				if bay[0] == "lg":
					# The loggias go two levels above the roof, like a small tower.
					var tall := _h * 2 + 0.6
					var o := a + u * x + Vector3.UP * (ground + levels * _h)
					for e: Array in [[o, -u], [o + u * bw - n * 5.0, u]]:
						_face(_wall, e[0] - (n * 5.0 if e[1] == -u else Vector3.ZERO), e[1], 0, 0, 5.0, tall, 0, col)
					_face(_wall, o + u * bw - n * 5.0, -n, 0, 0, bw, tall, 0, col)
					_face(_wall, o + Vector3.UP * _h * 2, n, 0, 0, bw, 0.6, 0, col)
					var y := Vector3.UP * (tall - 0.02)
					_b.quad("roof", o + y, o + u * bw + y, o + u * bw - n * 5.0 + y, o - n * 5.0 + y)
				elif bay[0] == "bay":
					var y := Vector3.UP * (ground + levels * _h)
					_slab(_wall, a + u * (x + bw / 2) + y + Vector3.UP * 0.3 + n * 0.45, n, Vector3(bw, 0.6, 1.5), col)
				x += bw
			_face(_wall, a + Vector3.UP * (top - y0), n, 0, 0, length, 0.6, 0.04, col)
			_face(_wall, a + u * length + Vector3.UP * (top - y0) - n * 0.25, -n, 0, 0, length, 0.6, 0, col * 0.8)
			_b.quad("dark", a + Vector3.UP * (top - y0 + 0.6) + n * 0.06, a + u * length + Vector3.UP * (top - y0 + 0.6) + n * 0.06, a + u * length + Vector3.UP * (top - y0 + 0.6) - n * 0.25, a + Vector3.UP * (top - y0 + 0.6) - n * 0.25)
		var roof: Array = part["roof"]
		for i in range(0, roof.size(), 3):
			_b.tri("roof", Vector3(roof[i][0], top + 0.1, -roof[i][1]), Vector3(roof[i + 1][0], top + 0.1, -roof[i + 1][1]), Vector3(roof[i + 2][0], top + 0.1, -roof[i + 2][1]))

## The main door of a school: glass under a long concrete canopy, on the wall a..e. It does not open.
func _school_porch(a: Vector3, e: Vector3, share: float) -> void:
	var u := (e - a).normalized()
	var n := u.cross(Vector3.UP)
	var o := a.lerp(e, share)
	_slab("plinth", o + n * 2.0 + Vector3.UP * 0.1, n, Vector3(9.0, 1.4, 4.0))
	_slab("plinth", o + n * 4.2 - Vector3.UP * 0.05, n, Vector3(9.0, 1.1, 0.4))
	_slab("plinth", o + n * 4.6 - Vector3.UP * 0.2, n, Vector3(9.0, 1.1, 0.4))
	_slab("white", o + n * 2.1 + Vector3.UP * 3.7, n, Vector3(10.0, 0.35, 4.6))
	for x: float in [-4.4, 4.4]:
		_slab("white", o + n * 3.9 + u * x + Vector3.UP * 2.1, n, Vector3(0.35, 3.0, 0.35))
	_glazing(o - u * 3.0, n, 0, 0.82, 6.0, 3.3, 0.12, 6)
	_face("frame", o - u * 3.0, n, 2.0, 1.75, 4.0, 1.9, 0.16)

## Ground floor: dark red panels, and glass with a door in the wider bays.
func _shop(p: Vector3, n: Vector3, w: float, h: float) -> void:
	var red := Color(0.42, 0.13, 0.1)
	if w < 3.0:
		_face(_wall, p, n, 0, 0, w, h, 0, red)
		return
	_face(_wall, p, n, 0, 0, 0.5, h, 0, red)
	_face(_wall, p, n, w - 0.5, 0, w, h, 0, red)
	_face(_wall, p, n, 0.5, 2.9, w - 0.5, h, 0, red)
	var u := Vector3.UP.cross(n)
	for x: float in [0.5, w - 0.5]:            # the sides of the opening
		var o := p + u * x + Vector3.UP * 0.15
		var back := -n * 0.1
		var up := Vector3.UP * 2.75
		if x < 1.0:
			_b.quad(_wall, o + back, o, o + up, o + back + up, red)
			_b.quad(_wall, o, o + back, o + back + up, o + up, red)
		else:
			_b.quad(_wall, o, o + back, o + back + up, o + up, red)
	_glazing(p, n, 0.5, 0.15, w - 0.5, 2.9, -0.1, maxi(2, roundi(w / 1.3)))

## Granite plates: thin dark lines every 0.6 m up and about every 0.9 m along the wall.
func _plates(p: Vector3, n: Vector3, w: float, col: Color) -> void:
	var line := Color(col.r * 0.72, col.g * 0.72, col.b * 0.72)
	for i in 3:
		_face(_wall, p, n, 0, i * _h / 3, w, i * _h / 3 + 0.03, 0.006, line)
	var count := maxi(1, roundi(w / 1.2))
	for i in count:
		_face(_wall, p, n, w * i / count, 0, w * i / count + 0.025, _h, 0.006, line)

func _custom_bay(kind: String, p: Vector3, n: Vector3, w: float, level: int, levels: int, col: Color, tint: Color) -> void:
	var u := Vector3.UP.cross(n)
	var k := _rng.randf_range(0.95, 1.0)
	var c := Color(col.r * k, col.g * k, col.b * k)
	if kind in ["rb", "sw"] or (kind == "x" and _frame == "frame"):
		# A school: strips of windows, or a blank wall. Every bay can have its own color.
		c = Color(tint.r * k, tint.g * k, tint.b * k)
		if kind == "rb":
			_window(p, n, w, w - 0.35, 1.9, c, 0.8)
			_glazing(p, n, w / 2, 0.8, w - 0.18, 2.7, -0.1, 3)
		elif kind == "sw" and level > 0:
			_window(p, n, w, 0.9, 1.6, c)
		else:
			_face(_wall, p, n, 0, 0, w, _h, 0, c)
		_joints(p, n, w)
		return
	match kind:
		"w1":
			_window(p, n, w, 0.95, 1.5, c)
			_plates(p, n, (w - 0.95) / 2, c)
			_plates(p + u * (w + 0.95) / 2, n, (w - 0.95) / 2, c)
		"w2":
			_window(p, n, w, 1.7, 1.5, c)
			_plates(p, n, (w - 1.7) / 2, c)
			_plates(p + u * (w + 1.7) / 2, n, (w - 1.7) / 2, c)
		"lg":
			var deep := -n * 1.6
			var up := Vector3.UP * _h
			var dim := Color(0.62, 0.61, 0.57)
			_b.quad(_wall, p, p + deep, p + deep + up, p + up, dim)
			_b.quad(_wall, p + u * w + deep, p + u * w, p + u * w + up, p + u * w + deep + up, dim)
			_b.quad(_wall, p, p + u * w, p + u * w + deep, p + deep, dim)
			_b.quad(_wall, p + deep + up, p + u * w + deep + up, p + u * w + up, p + up, dim)
			_face(_wall, p, n, 0, 0, w, _h, -1.6, dim)
			_glazing(p, n, w * 0.12, 0.2, w * 0.38, 2.3, -1.56, 2)
			_glazing(p, n, w * 0.6, 0.8, w * 0.85, 2.3, -1.56, 2)
			var open := (level >= 3 and level < levels - 4) or level >= levels
			if open:
				_face("dark", p, n, 0, 0, w, 0.22, 0.02)
				_face("dark", p, n, 0, 1.12, w, 1.2, 0.02)
				_slab("rail", p + u * w / 2 + Vector3.UP * 0.66, n, Vector3(w, 0.92, 0.03))
				for i in 4:
					_slab("dark", p + u * w * i / 3.0 + up / 2, n, Vector3(0.12, _h, 0.12))
			else:
				_face(_wall, p, n, 0, 0, w, 1.45, 0.02, c)
				_plates(p, n, w, c)
				_b.quad(_wall, p + Vector3.UP * 1.45 + n * 0.02, p + u * w + Vector3.UP * 1.45 + n * 0.02, p + u * w + Vector3.UP * 1.45 - n * 0.15, p + Vector3.UP * 1.45 - n * 0.15, c)
				_face(_wall, p, n, 0, _h - 0.35, w, _h, 0.0, c)
		"bay":
			# A glazed column 1.2 m in front of the wall.
			var out := 1.2
			for s: Array in [[p + n * out, n, w], [p, -u, out], [p + u * w + n * out, u, out]]:
				var o: Vector3 = s[0]
				var m: Vector3 = s[1]
				var len: float = s[2]
				if m == -u:
					o = p
				_face(_wall, o, m, 0, 0, len, 0.95, 0, Color(tint.r * k, tint.g * k, tint.b * k))
				_glazing(o, m, 0, 0.95, len, _h - 0.12, -0.02, maxi(1, roundi(len / 1.1)))
				_face("dark", o, m, 0, _h - 0.14, len, _h, 0.015)
			if level == 0:
				_b.quad(_wall, p, p + u * w, p + u * w + n * out, p + n * out, col)
		_:
			_face(_wall, p, n, 0, 0, w, _h, 0, c)
			_plates(p, n, w, c)

func _outline(d: Dictionary) -> void:
	if d["style"] == "custom":
		_custom(d)
		return
	if d["style"] == "tall":
		_tall(d)
		return
	if d["style"] == "look":
		_look(d)
		return
	if d["style"] == "series":
		_series(d)
		return
	if d["style"] == "classic":
		_classic(d)
		return
	var style: String = d["style"]
	var levels := int(d["levels"])
	var y0: float = d["y"]
	var plinth := 0.0
	match style:
		"tower":
			plinth = 1.1
			_wall = ["panel_light", "tile", "beige", "panel"][int(d["id"]) % 4]
			_accent = ["accent_blue", "accent_green", "accent"][int(d["id"]) % 3]
		"public":
			plinth = 0.6
			_h = 3.3
			_wall = ["panel_light", "beige", "tile"][int(d["id"]) % 3]
		"shop":
			_h = 4.0
			_wall = "panel_light"
		"cottage":
			plinth = 0.4
			_wall = ["brick", "beige", "white"][int(d["id"]) % 3]
			if d.has("pitch"):
				# Village houses: brick, plaster, siding and painted boards.
				var look: Array = [["old_brick", Color.WHITE], ["ribbed", Color(0.8, 0.76, 0.62)], ["ribbed", Color(0.42, 0.55, 0.42)], ["white", Color.WHITE], ["ribbed", Color(0.45, 0.58, 0.68)], ["ribbed", Color(0.5, 0.36, 0.24)], ["beige", Color.WHITE], ["old_brick", Color(0.85, 0.8, 0.75)]][int(d["id"]) / 3 % 8]
				_wall = look[0]
				_paint = look[1]
				_h = 2.7
		"hall":
			_h = 3.5
			_wall = "beige"
		_:
			_h = 3.1
			_wall = "brick" if style == "garage" else "panel_light"
	if World.style != "soviet" and not d.has("pitch"):
		# Plaster of light colors in hot places, plaster and brick in the others.
		var walls: Array = [["white", Color.WHITE], ["beige", Color(1.1, 1.06, 1.0)], ["white", Color(0.92, 0.84, 0.7)], ["beige", Color.WHITE], ["white", Color(0.85, 0.78, 0.68)]] if World.style == "desert" else [["white", Color.WHITE], ["old_brick", Color.WHITE], ["beige", Color.WHITE], ["panel_light", Color.WHITE], ["white", Color(0.85, 0.8, 0.66)], ["old_brick", Color(0.8, 0.72, 0.68)]]
		var look: Array = walls[int(d["id"]) / 3 % walls.size()]
		if style != "garage":
			_wall = look[0]
			_paint = look[1]
	var top := y0 + plinth + levels * _h
	_find_doors(d)
	for q: Array in d.get("doors", []):
		if World.style == "soviet":
			_look_door("tower", Vector3(q[0], y0, -q[1]), Vector3(q[2], 0, -q[3]))
		else:
			_modern_door(Vector3(q[0], y0, -q[1]), Vector3(q[2], 0, -q[3]))
	var opens := not home_plan(d).is_empty()     # a private house that one can go into: a real opening for its door
	for q: Array in d.get("porch_doors", []):
		var at := Vector3(q[0], y0 + plinth, -q[1])
		if opens:
			_holes.append([at, Vector3(q[2], 0, -q[3])])
		else:
			_closed.append([at, Vector3(q[2], 0, -q[3])])
		_porch_door(at, Vector3(q[2], 0, -q[3]), plinth, style == "cottage" or style == "small", int(d["id"]), opens)
	for ring: Array in d["rings"]:
		for i in ring.size():
			var a := Vector3(ring[i][0], 0, -ring[i][1])
			var c: Array = ring[(i + 1) % ring.size()]
			var e := Vector3(c[0], 0, -c[1])
			var length := a.distance_to(e)
			if length < 0.05:
				continue
			var u := (e - a) / length
			var n := u.cross(Vector3.UP)
			var at := func(y: float) -> Vector3: return a + Vector3.UP * y
			var low: float = d["low"] - 1.0
			if y0 + plinth > low:
				_face("plinth", at.call(low), n, 0, 0, length, y0 + plinth - low, 0.04 if plinth > 0 else 0.0)
			var count := maxi(1, roundi(length / (3.2 if style != "public" else 3.0)))
			var w := length / count
			for level in levels:
				for k in count:
					_outline_bay(style, at.call(y0 + plinth + level * _h) + u * w * k, n, w, level, k, count)
			if d.has("pitch"):
				continue
			_face(_wall, at.call(top), n, 0, 0, length, 0.6, 0.06, Color(0.85, 0.85, 0.85))
			_face(_wall, at.call(top) + u * length - n * 0.25, -n, 0, 0, length, 0.6, 0.0, Color(0.7, 0.7, 0.7))
			_b.quad(_wall, at.call(top + 0.6) + n * 0.06, at.call(top + 0.6) + u * length + n * 0.06, at.call(top + 0.6) + u * length - n * 0.25, at.call(top + 0.6) - n * 0.25)
	if d.has("pitch"):
		var q: Array = d["pitch"]
		var corners: Array[Vector3] = []
		for c: Array in d["rings"][0]:
			corners.append(Vector3(c[0], top, -c[1]))
		_pitched(corners, Vector3(q[0], top + q[4], -q[1]), Vector3(q[2], top + q[4], -q[3]), q[5] > 0, TINPLATE[int(d["id"]) / 5 % TINPLATE.size()])
		return
	var roof: Array = d["roof"]
	for i in range(0, roof.size(), 3):
		_b.tri("roof", Vector3(roof[i][0], top + 0.1, -roof[i][1]), Vector3(roof[i + 1][0], top + 0.1, -roof[i + 1][1]), Vector3(roof[i + 2][0], top + 0.1, -roof[i + 2][1]))

## A tower of a modern city, or one part of it. Every wall is one quad, facade.gdshader draws the floors.
func _tall(d: Dictionary) -> void:
	var look := int(d["wall"])
	var col := Color(d["color"][0], d["color"][1], d["color"][2], [1.0, 0.6, 0.3][look])
	var stone := Color(0.75, 0.74, 0.72) if look < 2 else Color(col.r, col.g, col.b)
	var top: float = d["top"]
	var hangs: bool = d["base"] > 2.0
	var low: float = d["y"] + d["base"] if hangs else d["low"] - 1.0
	var lobby: float = low if hangs else minf(d["y"] + 4.6, top)
	for ring: Array in d["rings"]:
		var along := 0.0
		for i in ring.size():
			var c: Array = ring[(i + 1) % ring.size()]
			var a := Vector3(ring[i][0], 0, -ring[i][1])
			var e := Vector3(c[0], 0, -c[1])
			var length := a.distance_to(e)
			if length < 0.02:
				continue
			var n := ((e - a) / length).cross(Vector3.UP)
			if top - lobby > 0.05:
				_b.quad("facade", a + Vector3.UP * lobby, e + Vector3.UP * lobby, e + Vector3.UP * top, a + Vector3.UP * top, col, Rect2(along, 0.001, length, top - lobby))
			if not hangs:
				# The ground floor: high dark glass under a stone edge.
				_b.quad("glass" if length > 2.0 else "plain", a + Vector3.UP * low, e + Vector3.UP * low, e + Vector3.UP * (lobby - 0.7), a + Vector3.UP * (lobby - 0.7), Color.WHITE if length > 2.0 else stone * 0.6)
				_b.quad("plain", a + Vector3.UP * (lobby - 0.7), e + Vector3.UP * (lobby - 0.7), e + Vector3.UP * lobby, a + Vector3.UP * lobby, stone)
				var posts := int(length / 6.0)
				for k in posts:
					_slab("plain", a.lerp(e, (k + 0.5) / posts) + Vector3.UP * (low + lobby) / 2 + n * 0.06, n, Vector3(0.45, lobby - low, 0.3), stone)
			along += length
	var roof: Array = d["roof"]
	for i in range(0, roof.size(), 3):
		var p: Array[Vector3] = []
		for k in 3:
			p.append(Vector3(roof[i + k][0], 0, -roof[i + k][1]))
		_b.tri("roof", p[0] + Vector3.UP * top, p[1] + Vector3.UP * top, p[2] + Vector3.UP * top)
		if hangs:
			_b.tri("plain", p[0] + Vector3.UP * low, p[2] + Vector3.UP * low, p[1] + Vector3.UP * low, stone)

func _find_doors(d: Dictionary) -> void:
	for i in d.get("doors", []).size():
		var t: Transform3D = outline_door(d, i)[0]
		_holes.append([t.origin, t.basis.z])

## Is there a door in this piece of the wall?
func _door_in(p: Vector3, n: Vector3, w: float) -> bool:
	for q: Array in _holes + _closed:
		var x: float = (q[0] - p).dot(Vector3.UP.cross(n))
		if n.dot(q[1]) > 0.99 and absf((q[0] - p).dot(n)) < 0.6 and x > -1.5 and x < w + 1.5:
			return true
	return false

func _outline_bay(style: String, p: Vector3, n: Vector3, w: float, level: int, k: int, count: int) -> void:
	var tint := _tint()
	if w < 2.2 or (level == 0 and _door_in(p, n, w)):
		_face(_wall, p, n, 0, 0, w, _h, 0, tint)
		return
	match style:
		"tower":
			if count >= 3 and k % 4 == 1:
				_loggia(p, n, w)
			else:
				_window(p, n, w, 1.9 if k % 3 == 0 else 1.4, 1.45, tint)
				_joints(p, n, w)
		"public":
			_window(p, n, w, 2.1, 1.8, tint)
		"garage":
			_gate(p, n, w)
		"cottage":
			_window(p, n, w, 1.2, 1.3, tint)
		"shop":
			if level == 0:
				_face("glass", p, n, 0, 0.3, w, 3.0, 0.0, tint)
				_face("frame", p, n, 0, 0.2, w, 0.3, 0.02)
				_face("frame", p, n, 0, 0.3, 0.06, 3.0, 0.02)
				_face(_wall, p, n, 0, 0, w, 0.2, 0, tint)
				_face(_wall, p, n, 0, 3.0, w, _h, 0.05, tint)
			else:
				_face(_wall, p, n, 0, 0, w, _h, 0, tint)
				_joints(p, n, w)
		"hall":
			# Gates at the bottom, a band of windows above them, then a blank wall.
			if level == 0:
				_gate(p, n, w)
			elif level == 1:
				_window(p, n, w, w - 0.35, 1.3, tint)
				_slab("roof", p + Vector3.UP.cross(n) * w / 2 + n * 0.35, n, Vector3(w, 0.14, 0.7))
			else:
				_face(_wall, p, n, 0, 0, w, _h, 0, tint)
				_joints(p, n, w)
		_:
			if k == count / 2:
				_window(p, n, w, 1.3, 1.2, tint)
			else:
				_face(_wall, p, n, 0, 0, w, _h, 0, tint)

func _gate(p: Vector3, n: Vector3, w: float) -> void:
	_face("brick", p, n, 0, 0, 0.3, _h, 0)
	_face("brick", p, n, w - 0.3, 0, w, _h, 0)
	_face("brick", p, n, 0.3, 2.5, w - 0.3, _h, 0)
	var c := _rng.randf_range(0.7, 1.15)
	_face("gate", p, n, 0.3, 0, w - 0.3, 2.5, -0.12, Color(c, c, c))
	_face("joint", p, n, w / 2 - 0.02, 0, w / 2 + 0.02, 2.5, -0.11)
	_face("joint", p, n, 0.3, 2.44, w - 0.3, 2.5, -0.10)

## A box on a wall: center, length along the wall, height, thickness.
func _slab(mat: String, at: Vector3, n: Vector3, size: Vector3, col := Color.WHITE) -> void:
	_b.box(mat, at, size, col, Basis(Vector3.UP.cross(n), Vector3.UP, n))

func _tint() -> Color:
	var k := _rng.randf_range(0.9, 1.0)
	return Color(k, k, k) * _paint

func _facade(p: Vector3, n: Vector3, bays: Array, level: int) -> void:
	var u := Vector3.UP.cross(n)
	for bay: Array in bays:
		var w: float = bay[1] * _k
		match bay[0]:
			"w2":
				_window(p, n, w, 1.4, 1.45, _tint())
				_joints(p, n, w)
			"w3":
				_window(p, n, w, 2.05, 1.45, _tint())
				_joints(p, n, w)
			"mural":
				if level > 0:
					_window(p, n, w, 1.4, 1.45, _tint())
				else:
					_face(_wall, p, n, 0, 0, w, _h, 0)
				_joints(p, n, w)
			"s":
				if level > 0:
					_window(p, n, w, 0.8, 0.75, _tint(), 1.4)
				else:
					_face(_wall, p, n, 0, 0, w, _h, 0)
				_joints(p, n, w)
			"x":
				_face(_wall, p, n, 0, 0, w, _h, 0, _tint())
				_joints(p, n, w)
			"yl", "yr":
				_niche(p, n, w, level, bay[0] == "yl")
			"arch":
				if level > 1:
					_facade(p, n, [["w2", bay[1] / 2], ["w2", bay[1] / 2]], level)
			"l":
				_loggia(p, n, w)
			"b":
				_balcony(p, n, w, level)
			"sw":
				# The window of the staircase is between two floors.
				if level > 0:
					_window(p, n, w, 1.3, 1.25, _tint(), 0.1)
				else:
					_face(_wall, p, n, 0, 0, w, _h, 0, _tint())
				_joints(p, n, w)
			"st":
				_stair(p, n, w, level)
		p += u * w

## The staircase: white pilasters, orange stripes and two narrow strips of windows, as on the photo of 33 k1.
func _stair(p: Vector3, n: Vector3, w: float, level: int) -> void:
	var s := w / 3.6
	var u := Vector3.UP.cross(n)
	for e: Array in [[0.0, 0.4, "white", 0.1], [0.4, 0.95, "accent", 0.0], [1.7, 1.9, "white", 0.14], [2.65, 3.2, "accent", 0.0], [3.2, 3.6, "white", 0.1]]:
		var mat: String = "white" if e[2] == "white" else _accent
		_face(mat, p, n, e[0] * s, 0, e[1] * s, _h, e[3])
		if e[3] > 0:
			for x: float in [e[0] * s, e[1] * s]:
				var o := p + u * x
				var c := Color(0.8, 0.8, 0.8)
				_b.quad(mat, o, o + n * e[3], o + n * e[3] + Vector3.UP * _h, o + Vector3.UP * _h, c)
				_b.quad(mat, o + n * e[3], o, o + Vector3.UP * _h, o + n * e[3] + Vector3.UP * _h, c)
	for e: Array in [[0.95, 1.7], [1.9, 2.65]]:
		var a: float = e[0] * s
		var b: float = e[1] * s
		if level == 0:
			_face(_wall, p, n, a, 0, b, _h, 0.0, Color(0.9, 0.9, 0.9))
			continue
		_face(_accent, p, n, a, 0, b, 0.55, 0.0)
		_face("white", p, n, a, 0.55, b, 0.66, 0.02)
		_glazing(p, n, a, 0.66, b, _h, -0.08, 1)

func _face(mat: String, p: Vector3, n: Vector3, u0: float, v0: float, u1: float, v1: float, d: float, col := Color.WHITE) -> void:
	var u := Vector3.UP.cross(n)
	for q: Array in _holes:
		if n.dot(q[1]) < 0.99 or absf((q[0] - p).dot(n)) > 0.6:
			continue
		var x: float = (q[0] - p).dot(u)
		var y: float = q[0].y - p.y
		var x0 := maxf(u0, x - Stairs.DOOR.x / 2)
		var x1 := minf(u1, x + Stairs.DOOR.x / 2)
		var y0 := maxf(v0, y)
		var y1 := minf(v1, y + Stairs.DOOR.y)
		if x1 - x0 < 0.001 or y1 - y0 < 0.001:
			continue
		# Up to four pieces around the hole.
		for e: Array in [[u0, v0, x0, v1], [x1, v0, u1, v1], [x0, v0, x1, y0], [x0, y1, x1, v1]]:
			if e[2] - e[0] > 0.001 and e[3] - e[1] > 0.001:
				_face(mat, p, n, e[0], e[1], e[2], e[3], d, col)
		return
	var o := p + n * d
	_b.quad(mat, o + u * u0 + Vector3.UP * v0, o + u * u1 + Vector3.UP * v0,
		o + u * u1 + Vector3.UP * v1, o + u * u0 + Vector3.UP * v1, col)

## A balcony on its own slab. Every family did something with it: glass, boards or nothing.
func _balcony(p: Vector3, n: Vector3, w: float, level: int) -> void:
	_window(p, n, w, 2.05, 1.45, _tint())
	_joints(p, n, w)
	if level == 0:
		return
	var u := Vector3.UP.cross(n)
	var wide := minf(w - 0.2, 2.9)
	var deep := 0.85
	var o := p + u * w / 2 + n * deep / 2
	_face("frame", p, n, w / 2 - 0.95, 0.1, w / 2 - 0.25, 0.9, 0.02)            # the door
	_slab("plinth", o + Vector3.UP * 0.04, n, Vector3(wide, 0.14, deep), Color(1.5, 1.5, 1.48))
	var kind := _rng.randf()
	var col: Color = SLABS[_rng.randi() % SLABS.size()] if kind < 0.75 else Color(0.86, 0.86, 0.84)
	for e: Array in [[o + n * (deep / 2 - 0.03), Vector3(wide, 0.92, 0.05)], [o - u * (wide / 2 - 0.03), Vector3(0.05, 0.92, deep)], [o + u * (wide / 2 - 0.03), Vector3(0.05, 0.92, deep)]]:
		_slab("granite", e[0] + Vector3.UP * 0.6, n, e[1], col)
	if kind < 0.45:
		return
	# Glazing and a small roof.
	var front := p + u * (w - wide) / 2 + n * (deep - 0.03)
	_glazing(front, n, 0, 1.06, wide, 2.45, 0.0, 4)
	_glazing(p + u * (w - wide) / 2, -u, 0, 1.06, deep, 2.45, 0.0, 1)
	_glazing(front + u * wide, u, 0, 1.06, deep, 2.45, 0.0, 1)
	_slab("ribbed", o + Vector3.UP * 2.5 + n * 0.06, n, Vector3(wide + 0.15, 0.06, deep + 0.15), Color(0.6, 0.6, 0.58))

## A roof with slopes from the walls to the ridge `a`..`z`. The ring goes from left to right for a person outside.
## With gables the ridge reaches the end walls and the slopes at the ends stand upright, like walls.
func _pitched(ring: Array[Vector3], a: Vector3, z: Vector3, gable: bool, col: Color) -> void:
	var along := (z - a) * Vector3(1, 0, 1)
	var long := along.length()
	along = along / long if long > 0.01 else Vector3.RIGHT
	var on := func(p: Vector3) -> Vector3: return a + along * clampf((p - a).dot(along), 0.0, long)
	for i in ring.size():
		var p := ring[i]
		var q := ring[(i + 1) % ring.size()]
		var u := (q - p).normalized()
		var n := u.cross(Vector3.UP)
		var ends := gable and absf(n.dot(along)) > 0.8
		var rp: Vector3 = on.call(p)
		var rq: Vector3 = on.call(q)
		if ends:
			# The wall goes up to the ridge.
			var mid: Vector3 = (rp + rq) / 2
			_b.tri(_wall, p, q, Vector3(mid.x, a.y, mid.z) + n * maxf(0.0, (p - mid).dot(n)), _paint * 0.95)
			continue
		var hang := 0.4 if p.distance_to(q) > 1.2 else 0.0      # a cut corner
		var fall := (a.y - p.y) / maxf(0.5, absf((rp - p).dot(n)))
		var po := p + n * hang - Vector3.UP * hang * fall
		var qo := q + n * hang - Vector3.UP * hang * fall
		po -= u * hang                           # so that two slopes meet over the corner
		qo += u * hang
		if gable:
			rp += along * signf((rp - (a + z) / 2).dot(along)) * hang
			rq += along * signf((rq - (a + z) / 2).dot(along)) * hang
		var k := _rng.randf_range(0.92, 1.0)
		if rp.distance_to(rq) < 0.05:
			_b.tri("ribbed", po, qo, rq, col * k)
			_b.tri("ribbed", qo, po, rq, col * 0.4)
		else:
			_b.quad("ribbed", po, qo, rq, rp, col * k)
			_b.quad("ribbed", qo - Vector3.UP * 0.05, po - Vector3.UP * 0.05, rp - Vector3.UP * 0.05, rq - Vector3.UP * 0.05, col * 0.4)

func _joints(p: Vector3, n: Vector3, w: float) -> void:
	if _smooth:
		return
	_face(_seam, p, n, 0, 0, w, 0.07, 0.012)
	_face(_seam, p, n, 0, 0, 0.07, _h, 0.012)

## A wall panel with a real recess, a white frame and glass.
func _window(p: Vector3, n: Vector3, w: float, ww: float, wh: float, col: Color, lo := 0.85) -> void:
	var u := Vector3.UP.cross(n)
	ww = minf(ww, w - 0.3)
	var a := (w - ww) / 2
	var b := a + ww
	var hi := lo + wh
	_face(_wall, p, n, 0, 0, w, lo, 0, col)
	_face(_wall, p, n, 0, hi, w, _h, 0, col)
	_face(_wall, p, n, 0, lo, a, hi, 0, col)
	_face(_wall, p, n, b, lo, w, hi, 0, col)
	var r := 0.15
	var bl := p + u * a + Vector3.UP * lo
	var br := p + u * b + Vector3.UP * lo
	var tl := p + u * a + Vector3.UP * hi
	var tr := p + u * b + Vector3.UP * hi
	var back := -n * r
	var dark := col * 0.8
	_b.quad(_wall, bl, br, br + back, bl + back, dark)
	_b.quad(_wall, tl + back, tr + back, tr, tl, dark)
	_b.quad(_wall, bl, bl + back, tl + back, tl, dark)
	_b.quad(_wall, br + back, br, tr, tr + back, dark)
	_glazing(p, n, a, lo, b, hi, -r, 1 if ww < 1.0 else 2 if ww < 1.7 else 3)
	_slab(_frame, (bl + br) / 2 + n * 0.04, n, Vector3(ww + 0.1, 0.03, 0.14))
	if ww > 1.0 and ww < 1.7 and _rng.randf() < 0.08:
		var ac := br + u * 0.5 + n * 0.2 + Vector3.UP * 0.1
		_slab("frame", ac, n, Vector3(0.8, 0.55, 0.3), Color(0.8, 0.8, 0.78))
		_face("joint", ac, n, -0.25, -0.2, 0.15, 0.2, 0.155)

func _glazing(p: Vector3, n: Vector3, a: float, lo: float, b: float, hi: float, d: float, panes: int) -> void:
	var kind := _rng.randf()
	var glass := "glass"
	if kind < 0.3:
		glass = "lit" if kind < 0.19 else "lit_cold"
	elif kind < 0.5:
		glass = "curtain"
	var dim := _rng.randf_range(0.7, 1.0)
	_face(glass, p, n, a, lo, b, hi, d, Color(dim, dim, dim))
	var t := 0.065
	var f := d + 0.03
	_face(_frame, p, n, a, lo, b, lo + t, f)
	_face(_frame, p, n, a, hi - t, b, hi, f)
	_face(_frame, p, n, a, lo, a + t, hi, f)
	_face(_frame, p, n, b - t, lo, b, hi, f)
	for k in range(1, panes):
		var m := lerpf(a, b, float(k) / panes)
		_face(_frame, p, n, m - 0.04, lo, m + 0.04, hi, f)

func _loggia(p: Vector3, n: Vector3, w: float) -> void:
	var u := Vector3.UP.cross(n)
	var deep := 1.25
	var back := -n * deep
	var up := Vector3.UP * _h
	var inner := Color(0.85, 0.85, 0.85)
	for e: float in [0.0, w - 0.28]:
		_face("white", p, n, e, 0, e + 0.28, _h, 0.02)
	_b.quad(_wall, p, p + back, p + back + up, p + up, inner)
	_b.quad(_wall, p + u * w + back, p + u * w, p + u * w + up, p + u * w + back + up, inner)
	_b.quad(_wall, p, p + u * w, p + u * w + back, p + back, inner * 0.8)
	_b.quad(_wall, p + back + up, p + u * w + back + up, p + u * w + up, p + up, inner)
	_face(_wall, p, n, 0, 0, w, _h, -deep, inner)
	_face(_seam, p, n, 0, 0, w, 0.16, 0.015)
	_slab(_accent if _rng.randf() < 0.8 else "white", p + u * w / 2 + Vector3.UP * 0.6 - n * 0.04, n, Vector3(w - 0.56, 0.95, 0.1))
	if _rng.randf() < 0.72:
		_glazing(p, n, 0.28, 1.07, w - 0.28, _h - 0.12, -0.06, 4)
	else:
		_glazing(p, n, 0.9, 0.2, minf(2.5, w - 0.4), 2.2, -deep + 0.03, 2)

func _entrance(x: float, z: float) -> void:
	# Porch, two steps, canopy, metal door and a lamp above it.
	_b.box("plinth", Vector3(x, 0.24, z + 1.2), Vector3(3.6, 0.5, 2.4))
	_b.box("plinth", Vector3(x, 0.08, z + 2.6), Vector3(3.0, 0.32, 0.5))
	_b.box("white", Vector3(x, 3.15, z + 1.2), Vector3(3.8, 0.22, 2.6), Color(0.9, 0.9, 0.9))
	for s: float in [-1.0, 1.0]:
		_b.box(_accent, Vector3(x + s * 1.75, 1.8, z + 0.9), Vector3(0.14, 2.65, 1.8))
	_b.box("metal", Vector3(x + 0.2, 1.75, z + 0.17), Vector3(0.22, 0.32, 0.05))
	_b.box("lamp", Vector3(x, 3.0, z + 1.2), Vector3(0.5, 0.06, 0.2))
	_b.box("wood", Vector3(x + 3.2, 0.5, z + 1.4), Vector3(1.6, 0.06, 0.42))
	for s: float in [-0.65, 0.65]:
		_b.box("metal", Vector3(x + 3.2 + s, 0.24, z + 1.4), Vector3(0.06, 0.5, 0.36))
	_b.box("metal", Vector3(x + 4.4, 0.35, z + 1.4), Vector3(0.36, 0.6, 0.36))

## A bent panel house: walls with their own lists of bays, passages for cars and painted entrances.
func _series(d: Dictionary) -> void:
	var y0: float = d["y"]
	var levels := int(d["levels"])
	var top := y0 + PLINTH + levels * _h
	var low: float = d["low"] - 1.0
	_accent = "accent"
	_seam = "joint"
	_find_doors(d)
	var door := 0
	for wall: Dictionary in d["walls"]:
		var a := Vector3(wall["a"][0], 0, -wall["a"][1])
		var u := Vector3(wall["b"][0], 0, -wall["b"][1]) - a
		var length := u.length()
		u /= length
		var n := u.cross(Vector3.UP)
		for level in levels:
			# The ground floor is painted white, the rest is bare concrete.
			_wall = "white" if level == 0 else "panel_light"
			_facade(a + Vector3.UP * (y0 + PLINTH + level * _h), n, wall["bays"], level)
		_wall = "panel_light"
		var x := 0.0
		for bay: Array in wall["bays"]:
			var o := a + u * x
			var w: float = bay[1]
			if bay[0] == "arch":
				_arch(o + Vector3.UP * y0, n, w, d["arch"][0], d["arch"][1], low - y0)
				if wall["front"]:
					var s := o - u * 2.75 + Vector3.UP * (y0 + 3.62) + n * 0.05
					_b.picture("sign_22k1", s, s + u * 2.4, s + u * 2.4 + Vector3.UP * 0.45, s + Vector3.UP * 0.45)
			else:
				_face("dark", o + Vector3.UP * low, n, 0, 0, w, y0 + PLINTH - low, 0.04)
			if bay[0] == "st":
				_painted_entrance(o + u * w / 2 + Vector3.UP * y0, n, door)
				door += 1
				var turn := Basis(u, Vector3.UP, n)
				var r := o + u * w / 2 - n * 3.6
				_b.box(_wall, r + Vector3.UP * (top + 1.5), Vector3(6.5, 2.9, 5.5), Color(0.86, 0.86, 0.86), turn)
				_b.box("roof", r + Vector3.UP * (top + 3.0), Vector3(6.8, 0.15, 5.8), Color.WHITE, turn)
			x += w
		var t := a + Vector3.UP * top
		_face(_wall, t, n, 0, 0, length, 0.6, 0.06, Color(0.85, 0.85, 0.85))
		_face(_wall, t + u * length - n * 0.25, -n, 0, 0, length, 0.6, 0.0, Color(0.7, 0.7, 0.7))
		t += Vector3.UP * 0.6
		_b.quad(_wall, t + n * 0.06, t + u * length + n * 0.06, t + u * length - n * 0.25, t - n * 0.25)
	var roof: Array = d["roof"]
	for i in range(0, roof.size(), 3):
		_b.tri("roof", Vector3(roof[i][0], top + 0.1, -roof[i][1]), Vector3(roof[i + 1][0], top + 0.1, -roof[i + 1][1]), Vector3(roof[i + 2][0], top + 0.1, -roof[i + 2][1]))
	# Inside the passages: a dark base, white paint, turquoise above it.
	for q: Array in d["passages"]:
		var p: Array[Vector3] = []
		for c: Array in q:
			p.append(Vector3(c[0], y0, -c[1]))
		var h: float = d["arch"][1]
		for e: Array in [[p[0], p[3]], [p[2], p[1]]]:
			for band: Array in [[low - y0, 0.6, "dark", Color.WHITE], [0.6, 1.9, "white", Color.WHITE], [1.9, h, "granite", Color(0.62, 0.8, 0.79)]]:
				var lo: Vector3 = Vector3.UP * band[0]
				var hi: Vector3 = Vector3.UP * band[1]
				_b.quad(band[2], e[0] + lo, e[1] + lo, e[1] + hi, e[0] + hi, band[3])
		var up := Vector3.UP * h
		_b.quad("granite", p[0] + up, p[3] + up, p[2] + up, p[1] + up, Color(0.62, 0.8, 0.79))
		_b.box("lamp", (p[0] + p[2]) / 2 + up - Vector3.UP * 0.05, Vector3(0.5, 0.1, 0.5))

## The mouth of a passage: rough stones around it and a yellow band above.
func _arch(p: Vector3, n: Vector3, w: float, gap: float, h: float, low: float) -> void:
	var u := Vector3.UP.cross(n)
	var side := (w - gap) / 2
	var top := PLINTH + _h * 2
	_face(_wall, p, n, 0, low, side, top, 0)
	_face(_wall, p, n, w - side, low, w, top, 0)
	_face(_wall, p, n, side, h, w - side, top, 0)
	var y := 0.0
	while y < h + 0.4:
		var sh := minf(0.36, h + 0.45 - y)
		var over := y + sh > h
		if over:
			sh = h + 0.45 - y
		for part: Array in [[0.0, w]] if over else [[0.0, side], [w - side, w]]:
			var x: float = part[0]
			while x < part[1] - 0.01:
				var sw := _rng.randf_range(0.34, 0.58)
				if part[1] - x - sw < 0.25:
					sw = part[1] - x
				var c := Color(0.5, 0.4, 0.37).lerp([Color(0.68, 0.6, 0.55), Color(0.36, 0.27, 0.26), Color(0.7, 0.56, 0.36)][_rng.randi() % 3], _rng.randf_range(0.1, 0.8))
				_slab("granite", p + u * (x + sw / 2) + Vector3.UP * (y + sh / 2) + n * 0.03, n, Vector3(sw - 0.025, sh - 0.025, _rng.randf_range(0.1, 0.17)), c)
				x += sw
		_face("joint", p, n, 0, y, side, y + sh, 0.04)
		_face("joint", p, n, w - side, y, w, y + sh, 0.04)
		if over:
			_face("joint", p, n, 0, y, w, y + sh, 0.04)
		y += sh
	_slab("granite", p + u * w / 2 + Vector3.UP * (h + 1.05), n, Vector3(w, 1.2, 0.1), Color(0.84, 0.62, 0.25))

## An entrance of 22 k1: a blue lobby behind a red lattice, a door inside a big painting, a long grey canopy.
func _painted_entrance(p: Vector3, n: Vector3, index: int) -> void:
	var u := Vector3.UP.cross(n)
	var put := func(mat: String, x: float, y: float, z: float, size: Vector3, col := Color.WHITE) -> void:
		_slab(mat, p + u * x + Vector3.UP * y + n * z, n, size, col)
	var blue := Color(0.1, 0.24, 0.55)
	var red := Color(0.6, 0.17, 0.1)
	put.call("plinth", 1.75, -0.2, 1.25, Vector3(7.5, 0.84, 2.5))
	put.call("panel", 1.75, 3.02, 1.35, Vector3(7.7, 0.44, 2.7), Color(0.72, 0.74, 0.75))
	for y: float in [2.86, 3.0, 3.14]:
		put.call("joint", 1.75, y, 2.7, Vector3(7.7, 0.015, 0.02))
	# The lobby.
	put.call("granite", -0.1, 1.5, 0.06, Vector3(3.4, 2.6, 0.12), blue)
	put.call("granite", -1.8, 1.5, 0.8, Vector3(0.16, 2.6, 1.6), blue)
	put.call("granite", 1.72, 1.5, 0.85, Vector3(0.34, 2.6, 1.7), blue)
	put.call("door", 0.75, 1.25, 0.14, Vector3(1.0, 2.05, 0.06))
	for x: float in [-1.68, -1.05, -0.3, 0.3, 0.75]:
		put.call("granite", x, 1.5, 1.55, Vector3(0.055, 2.6, 0.055), red)
	for e: Array in [[-0.47, 0.35, 2.45], [-0.47, 2.35, 2.45], [-1.36, 1.35, 0.65], [0.52, 0.95, 0.45], [0.52, 1.9, 0.45]]:
		put.call("granite", e[0], e[1], 1.55, Vector3(e[2], 0.055, 0.055), red)
	put.call("wood", -0.65, 1.5, 1.6, Vector3(1.15, 1.25, 0.05))
	put.call("frame", -0.65, 1.5, 1.63, Vector3(1.03, 1.13, 0.02))
	for i in 7:
		var c := Color.from_hsv(_rng.randf(), _rng.randf_range(0.2, 0.7), _rng.randf_range(0.5, 0.95))
		put.call("frame", -1.0 + (i % 3) * 0.34, 1.84 - (i / 3) * 0.36, 1.645, Vector3(0.28, 0.3, 0.01), c)
	# The painting with the door in it.
	var o := p + u * 1.9 + Vector3.UP * 0.22 + n * 0.17
	for e: Array in [[0.0, 0.0, 1.1, 2.56], [2.1, 0.0, 3.2, 2.56], [1.1, Stairs.DOOR.y, 2.1, 2.56]]:
		var from: Vector3 = o + u * e[0] + Vector3.UP * e[1]
		var right: Vector3 = u * (e[2] - e[0])
		var up: Vector3 = Vector3.UP * (e[3] - e[1])
		put.call("white", 1.9 + (e[0] + e[2]) / 2, 0.22 + (e[1] + e[3]) / 2, 0.08, Vector3(e[2] - e[0], e[3] - e[1], 0.16))
		_b.quad("mural_%d" % (index % 4), from, from + right, from + right + up, from + up, Color.WHITE, Rect2(e[0] / 3.2, 1.0 - e[3] / 2.56, (e[2] - e[0]) / 3.2, (e[3] - e[1]) / 2.56))
	for e: Array in [[2.99, 1.27, 0.02, 2.1], [4.01, 1.27, 0.02, 2.1], [3.5, 2.33, 1.04, 0.02]]:
		put.call("joint", e[0], e[1], 0.175, Vector3(e[2], e[3], 0.02))
	put.call("metal", 2.8, 1.6, 0.19, Vector3(0.16, 0.26, 0.05))
	put.call("granite", 5.3, 1.5, 2.35, Vector3(0.12, 2.6, 0.12), blue)
	put.call("lamp", 2.6, 2.77, 1.3, Vector3(0.5, 0.06, 0.2))
	# A bench and a bin.
	put.call("wood", 2.25, 0.65, 1.1, Vector3(0.45, 0.06, 1.5))
	put.call("wood", 2.02, 1.0, 1.1, Vector3(0.05, 0.35, 1.5))
	for z: float in [0.5, 1.7]:
		put.call("metal", 2.2, 0.42, z, Vector3(0.4, 0.42, 0.06))
	put.call("metal", -1.2, 0.5, 2.2, Vector3(0.38, 0.6, 0.38))
	# A flower bed behind a low green fence.
	var green := Color(0.1, 0.42, 0.3)
	for k in 14:
		for x: float in [5.95, 7.75]:
			put.call("granite", x, 0.38, 0.35 + k * 0.19, Vector3(0.03, 0.55, 0.12), green)
	for k in 10:
		put.call("granite", 5.98 + k * 0.193, 0.38, 2.95, Vector3(0.12, 0.55, 0.03), green)
	for x: float in [5.98, 7.72]:
		put.call("granite", x, 0.45, 1.6, Vector3(0.03, 0.06, 2.6), green)
	put.call("granite", 6.85, 0.45, 2.92, Vector3(1.8, 0.06, 0.03), green)

# --- Houses made by photos: towers P-43, KOPE, the green houses of 2021, a brick garage ---

const MINT := Color(0.66, 0.79, 0.69)
const LILAC := Color(0.72, 0.77, 0.86)
const ASH := Color(0.66, 0.68, 0.63)
const UMBER := Color(0.25, 0.22, 0.23)
const SAGE := Color(0.6, 0.68, 0.62)
const PAINT_WHITE := Color(0.9, 0.91, 0.91)
const LEAF := [Color(0.62, 0.79, 0.44), Color(0.7, 0.84, 0.53), Color(0.56, 0.71, 0.4), Color(0.6, 0.66, 0.42), Color(0.66, 0.82, 0.5)]
const CLAD := Color(0.72, 0.74, 0.76)
const PORCH := Vector2(12.0, 17.0)       # the landing of the shop along its front wall
const CLAY := Color(0.33, 0.19, 0.155)

func _look(d: Dictionary) -> void:
	var look: String = d["look"]
	var levels := int(d["levels"])
	var ground: float = d["ground"]
	var y0: float = d["y"]
	var low: float = d["low"] - 1.0
	_h = d["level"]
	_wall = {"p43": "tiled", "kope": "ribbed", "green": "granite", "brick": "clinker", "shop": "granite"}[look]
	_seam = "granite"
	if look == "green":
		_frame = "dark"
	if look not in ["brick", "shop"]:
		_find_doors(d)
	var top := y0 + ground + levels * _h
	var crown := {"p43": 0.9, "kope": 1.0, "green": 1.5, "brick": 0.0, "shop": 0.0}[look] as float
	for w: Dictionary in d["walls"]:
		var a := Vector3(w["a"][0], 0, -w["a"][1])
		var u := Vector3(w["b"][0], 0, -w["b"][1]) - a
		var length := u.length()
		if length < 0.05:
			continue
		u /= length
		var n := u.cross(Vector3.UP)
		var col: Color = {"p43": MINT, "kope": ASH, "green": PAINT_WHITE, "brick": CLAY, "shop": CLAD}[look]
		match w["color"]:
			"end": col = LILAC
			"sage": col = SAGE
			"green": col = LEAF[0]
		var sum := 0.0
		for bay: Array in w["bays"]:
			sum += bay[1]
		if look == "shop":
			_shop_wall(a + Vector3.UP * y0, n, length, w["bays"][0][0], low - y0)
			continue
		if look == "brick":
			_brick_wall(a, n, length, w["bays"], sum, y0, top, low)
			continue
		var base := y0 + ground
		if look == "green":
			_street_floor(a + Vector3.UP * y0, n, length, ground, low - y0)
		else:
			_face("plinth", a + Vector3.UP * low, n, 0, 0, length, base - low, 0.04)
		for level in levels:
			var x := 0.0
			var p := a + Vector3.UP * (base + level * _h)
			for bay: Array in w["bays"]:
				var bw: float = bay[1] * length / sum
				_look_bay(look, w["color"], bay[0], p + u * x, n, bw, level, levels, col)
				x += bw
			if look != "green":
				_face(_seam, p, n, 0, 0, length, 0.09, 0.02, col.lerp(Color(0.86, 0.87, 0.85), 0.6 if look == "p43" else 0.25))
		if look == "p43":
			# White strips on the corners of the house.
			for x: float in [0.0, length - 0.22]:
				_face("granite", a, n, x, base, x + 0.22, top, 0.03, Color(0.84, 0.86, 0.9))
		var t := a + Vector3.UP * top
		_face(_wall, t, n, 0, 0, length, crown, 0.05, col)
		_face(_wall, t + u * length - n * 0.25, -n, 0, 0, length, crown, 0.0, col * 0.8)
		t += Vector3.UP * crown
		_b.quad("dark" if look != "green" else "granite", t + n * 0.07, t + u * length + n * 0.07, t + u * length - n * 0.25, t - n * 0.25, Color(0.5, 0.5, 0.5))
	var roof: Array = d["roof"]
	var middle := Vector3.ZERO
	for i in range(0, roof.size(), 3):
		var q: Array[Vector3] = []
		for k in 3:
			q.append(Vector3(roof[i + k][0], top + (0.02 if look == "brick" else 0.1), -roof[i + k][1]))
			middle += q[k] / roof.size()
		_b.tri("roof", q[0], q[1], q[2])
	if look in ["brick", "shop"]:
		return
	var first: Dictionary = d["walls"][0]
	var turn := Basis(Vector3.UP, atan2(first["b"][1] - first["a"][1], first["b"][0] - first["a"][0]))
	var lift := Vector3(middle.x, top + 1.6, middle.z)
	_b.box("granite", lift, Vector3(6.0, 3.0, 6.0), Color(0.75, 0.76, 0.74), turn)
	_b.box("roof", lift + Vector3.UP * 1.55, Vector3(6.4, 0.15, 6.4), Color.WHITE, turn)
	_b.box("metal", lift + Vector3(1.0, 3.5, 1.0), Vector3(0.05, 4.0, 0.05))
	for q: Array in d["doors"]:
		_look_door(look, Vector3(q[0], y0, -q[1]), Vector3(q[2], 0, -q[3]))

func _look_bay(look: String, paint: String, kind: String, p: Vector3, n: Vector3, w: float, level: int, levels: int, col: Color) -> void:
	var u := Vector3.UP.cross(n)
	var k := _rng.randf_range(0.95, 1.0)
	var c := Color(col.r * k, col.g * k, col.b * k)
	if level == 0 and look != "green" and _door_in(p, n, w):
		kind = "x"
	match kind:
		"w1":
			_window(p, n, w, 1.15, 1.6, c)
		"w2":
			_window(p, n, w, 1.4, 1.5, c)
		"w3":
			_window(p, n, w, 2.05, 1.5, c)
		"wa":
			# One to three windows, each with a basket for an air conditioner.
			var count := maxi(1, roundi(w / 4.4)) if paint != "green" or w < 4.0 else maxi(1, roundi(w / 4.5))
			var part := w / count
			for i in count:
				var o := p + u * part * i
				_window(o, n, part, 1.35, 1.65, c)
				var basket: Color = LEAF[3] if paint == "green" else Color(0.72, 0.73, 0.73)
				_slab("granite", o + u * (part / 2 + 1.15) + Vector3.UP * 0.62 + n * 0.2, n, Vector3(0.85, 0.5, 0.4), basket)
		"sm":
			# Two small windows of the bathrooms, one above the other.
			_window(p, n, w, 1.2, 0.5, c, 0.45)
			_glazing(p, n, w / 2 - 0.6, 1.5, w / 2 + 0.6, 2.0, 0.03, 1)
		"st":
			if level > 0:
				_window(p, n, w, 0.75, 1.5, c, 0.7)
			else:
				_face(_wall, p, n, 0, 0, w, _h, 0, c)
		"sl":
			_face(_wall, p, n, 0, 0, w, _h, 0, c)
			_face("granite", p, n, w * 0.2, 0, w * 0.8, _h, 0.02, UMBER)
			_glazing(p, n, w * 0.28, 0.5, w * 0.72, 2.3, 0.03, 1)
		"l2":
			_twin_loggia(p, n, w)
		"ds":
			# A dark strip between two blank panels: two windows in a light grid.
			var deep := -n * 0.35
			var up := Vector3.UP * _h
			_b.quad("granite", p, p + deep, p + deep + up, p + up, UMBER)
			_b.quad("granite", p + u * w + deep, p + u * w, p + u * w + up, p + u * w + deep + up, UMBER)
			var was := _wall
			_wall = "granite"
			_window(p + deep, n, w * 0.46, 1.25, 1.5, UMBER)
			_window(p + deep + u * w * 0.46, n, w * 0.54, 1.75, 1.5, UMBER)
			_wall = was
			for x: float in [0.0, w * 0.46 - 0.09, w - 0.18]:
				_slab("granite", p + deep + u * (x + 0.09) + up / 2, n, Vector3(0.18, _h, 0.12), ASH)
			_slab("granite", p + deep + u * w / 2 + Vector3.UP * 0.09, n, Vector3(w, 0.18, 0.13), ASH)
		"bk":
			_round_balcony(p, n, w, c)
		"dg":
			# A loggia behind dark glass from floor to ceiling.
			_face("granite", p, n, 0, 0, w, 0.22, 0.02, col)
			_glazing(p, n, 0.1, 0.22, w - 0.1, 1.15, -0.04, maxi(2, roundi(w / 1.1)))
			_glazing(p, n, 0.1, 1.15, w - 0.1, _h, -0.04, maxi(2, roundi(w / 1.1)))
			for x: float in [0.0, w - 0.1]:
				_face("granite", p, n, x, 0, x + 0.1, _h, 0.02, col)
		"op":
			_open_loggia(p, n, w, col)
		_:
			_face(_wall, p, n, 0, 0, w, _h, 0, c)
			if look == "kope" and w > 3.0:
				# A lighter smooth band down the panel.
				_face("granite", p, n, w * 0.42, 0, w * 0.58, _h, 0.015, Color(0.74, 0.76, 0.72))
	if paint == "green" and kind in ["wa", "x", "w1"]:
		# Long plates of different greens around the windows.
		var y := 0.0
		for band: float in [0.42, 0.42, 1.65, 0.46]:
			if band < 1.0:
				var x := 0.0
				while x < w - 0.05:
					var plate := minf(_rng.randf_range(1.2, 3.0), w - x)
					_face("granite", p, n, x, y, x + plate, y + band - 0.02, 0.006, LEAF[_rng.randi() % LEAF.size()])
					x += plate
			y += band

## Two loggias side by side behind one white parapet of ribbed metal, a wall between them.
func _twin_loggia(p: Vector3, n: Vector3, w: float) -> void:
	var u := Vector3.UP.cross(n)
	var up := Vector3.UP * _h
	var back := -n * 1.2
	var white := Color(0.86, 0.88, 0.92)
	var shade := Color(0.7, 0.72, 0.74)
	_b.quad("granite", p, p + back, p + back + up, p + up, shade)
	_b.quad("granite", p + u * w + back, p + u * w, p + u * w + up, p + u * w + back + up, shade)
	_b.quad("granite", p, p + u * w, p + u * w + back, p + back, shade)
	_b.quad("granite", p + back + up, p + u * w + back + up, p + u * w + up, p + up, shade)
	_face("tiled", p, n, 0, 0, w, _h, -1.2, shade)
	for x: float in [0.0, w - 0.25]:
		_face("granite", p, n, x, 0, x + 0.25, _h, 0.04, white)
	_slab("granite", p + u * w / 2 + up / 2 + back / 2, n, Vector3(0.12, _h, 1.2), white)
	_slab("ribbed", p + u * w / 2 + Vector3.UP * 0.56 + n * 0.03, n, Vector3(w - 0.4, 1.12, 0.1), white)
	_face("granite", p, n, 0.25, _h - 0.2, w - 0.25, _h, 0.0, white)
	for i in 2:
		var a := 0.27 + i * (w / 2 - 0.2)
		var b := a + w / 2 - 0.34
		var kind := _rng.randf()
		if kind < 0.8:
			var was := _frame
			_frame = "frame" if kind < 0.52 else "wood"
			_glazing(p, n, a, 1.12, b, _h - 0.2, -0.03, 4)
			_frame = was
		else:
			_glazing(p, n, a + 0.3, 0.8, a + 1.5, 2.2, -1.17, 2)

## A balcony with cut corners in front of a door and a window.
func _round_balcony(p: Vector3, n: Vector3, w: float, c: Color) -> void:
	var u := Vector3.UP.cross(n)
	_face(_wall, p, n, 0, 0, w, _h, 0, c)
	_glazing(p, n, w * 0.24, 0.15, w * 0.76, 2.25, 0.03, 3)
	var out := 1.25
	var white := Color(0.82, 0.83, 0.79)
	var line: Array[Vector3] = [p + u * 0.1, p + u * 0.55 + n * out, p + u * (w - 0.55) + n * out, p + u * (w - 0.1)]
	var closed := _rng.randf() < 0.35
	for i in 3:
		var e := line[i + 1] - line[i]
		var m := e.normalized().cross(Vector3.UP)
		_face("granite", line[i], m, 0, -0.12, e.length(), 1.05, 0, white)
		_face("granite", line[i + 1], -m, 0, 0, e.length(), 1.05, 0.02, white * 0.8)
		if closed:
			_glazing(line[i], m, 0, 1.05, e.length(), _h - 0.12, -0.02, maxi(1, roundi(e.length() / 0.9)))
	for y: float in [0.0, -0.12]:
		if y == 0.0:
			_b.quad("granite", line[0], line[1], line[2], line[3], white * 0.8)
		else:
			var o := Vector3.UP * y
			_b.quad("granite", line[3] + o, line[2] + o, line[1] + o, line[0] + o, white * 0.7)

## A deep open gallery with a grey metal rail.
func _open_loggia(p: Vector3, n: Vector3, w: float, col: Color) -> void:
	var u := Vector3.UP.cross(n)
	var up := Vector3.UP * _h
	var back := -n * 1.5
	var shade := Color(0.42, 0.43, 0.43)
	_b.quad("granite", p, p + back, p + back + up, p + up, shade)
	_b.quad("granite", p + u * w + back, p + u * w, p + u * w + up, p + u * w + back + up, shade)
	_b.quad("granite", p, p + u * w, p + u * w + back, p + back, shade)
	_b.quad("granite", p + back + up, p + u * w + back + up, p + u * w + up, p + up, shade)
	_face("granite", p, n, 0, 0, w, _h, -1.5, shade)
	_glazing(p, n, w * 0.3, 0.1, w * 0.7, 2.2, -1.46, 2)
	_face("granite", p, n, 0, -0.1, w, 0.16, 0.02, col * 0.75)
	_slab("granite", p + u * w / 2 + Vector3.UP * 0.7, n, Vector3(w, 0.62, 0.04), Color(0.52, 0.54, 0.55))
	_slab("metal", p + u * w / 2 + Vector3.UP * 1.12, n, Vector3(w, 0.05, 0.06))

## The dark ground floor of a new house: stone, shop windows, a ledge above.
func _street_floor(p: Vector3, n: Vector3, length: float, h: float, low: float) -> void:
	var u := Vector3.UP.cross(n)
	var stone := Color(0.3, 0.31, 0.33)
	_face("granite", p, n, 0, low, length, 0.4, 0, stone)
	var count := maxi(1, roundi(length / 3.4))
	var w := length / count
	for i in count:
		var o := p + u * w * i
		if w < 2.2 or i % 3 == 2:
			_face("granite", o, n, 0, 0.4, w, h, 0, stone)
			continue
		_face("granite", o, n, 0, 0.4, 0.5, h, 0, stone)
		_face("granite", o, n, w - 0.5, 0.4, w, h, 0, stone)
		_face("granite", o, n, 0.5, 3.0, w - 0.5, h, 0, stone)
		_glazing(o, n, 0.5, 0.4, w - 0.5, 3.0, -0.08, 2)
	_slab("granite", p + u * length / 2 + Vector3.UP * (h - 0.12) + n * 0.1, n, Vector3(length + 0.1, 0.24, 0.3), stone * 0.8)

func _look_door(look: String, p: Vector3, n: Vector3) -> void:
	var u := Vector3.UP.cross(n)
	var shell: Color = {"p43": LILAC, "kope": ASH, "green": Color(0.24, 0.25, 0.27), "tower": Color(0.6, 0.61, 0.6), "custom": Color(0.42, 0.13, 0.1)}[look]
	_slab("plinth", p + Vector3.UP * 0.05 + n * 1.1, n, Vector3(3.0, 0.5, 2.2))
	_slab("granite", p + Vector3.UP * 2.9 + n * 1.2, n, Vector3(3.3, 0.22, 2.4), shell)
	for x: float in [-1.5, 1.5]:
		_slab("granite", p + u * x + Vector3.UP * 1.55 + n * 0.9, n, Vector3(0.14, 2.6, 1.8), shell)
	for q: Array in [[-1.45, 0.28, -0.5, 2.85], [0.5, 0.28, 1.45, 2.85], [-0.5, 0.3 + Stairs.DOOR.y, 0.5, 2.85]]:
		_slab("granite", p + u * (q[0] + q[2]) / 2 + Vector3.UP * (q[1] + q[3]) / 2 + n * 0.08, n, Vector3(q[2] - q[0], q[3] - q[1], 0.16), shell * 0.9)
	_slab("metal", p + u * 0.8 + Vector3.UP * 1.6 + n * 0.18, n, Vector3(0.2, 0.3, 0.05))
	_slab("lamp", p + Vector3.UP * 2.76 + n * 1.2, n, Vector3(0.5, 0.06, 0.2))

## The garage: blank red brick, on the street side two rows of narrow windows and gates.
func _brick_wall(a: Vector3, n: Vector3, length: float, bays: Array, sum: float, y0: float, top: float, low: float) -> void:
	var u := Vector3.UP.cross(n)
	var tall := top - y0
	var x := 0.0
	for i in bays.size():
		var w: float = bays[i][1] * length / sum
		var o := a + u * x + Vector3.UP * y0
		x += w
		_face(_wall, o, n, 0, low - y0, w, 0, 0, CLAY)
		if bays[i][0] == "x" or tall < 4.0:
			_face(_wall, o, n, 0, 0, w, tall, 0, CLAY)
			if i == 0 and bays.size() > 1:
				_face("dark", o, n, 0.5, 0, w - 0.3, 2.4, 0.02)
			continue
		_face(_wall, o, n, 0, 0, w, tall, 0, CLAY)
		for y: float in [tall * 0.36, tall * 0.76]:
			for k in 2:
				_glazing(o, n, w * (0.2 + 0.4 * k), y, w * (0.2 + 0.4 * k) + 0.55, y + 0.8, 0.02, 1)
				_slab("granite", o + u * (w * (0.2 + 0.4 * k) + 0.275) + Vector3.UP * (y - 0.04) + n * 0.05, n, Vector3(0.7, 0.07, 0.12), Color(0.5, 0.36, 0.3))
	_face("granite", a + Vector3.UP * (top - 0.75), n, 0, 0, length, 0.06, 0.012, Color(0.55, 0.45, 0.4))
	_slab("granite", a + u * length / 2 + Vector3.UP * (top + 0.04) + n * 0.04, n, Vector3(length + 0.1, 0.14, 0.45), Color(0.28, 0.14, 0.11))

## The shop: grey panels, a band of windows, a coloured stripe on top, on the street side the entrance in the corner.
func _shop_wall(p: Vector3, n: Vector3, length: float, kind: String, low: float) -> void:
	var u := Vector3.UP.cross(n)
	var top := 7.0
	var seam := CLAD * 0.72
	var glass := Vector2(0.8, 11.6) if kind == "front" else Vector2(2.5, 16.0) if kind == "side" else Vector2.ZERO
	var hole := Vector2(12.2, 16.9) if kind == "front" else Vector2(length, length)
	_face("granite", p, n, 0, low, length, 1.0, 0.03, Color(0.4, 0.41, 0.43))
	# Panels below, above and beside the windows and the entrance.
	_face("granite", p, n, 0, 1.0, length, 1.5, 0, CLAD)
	_face("granite", p, n, 0, 1.5, hole.x, 2.2, 0, CLAD)
	_face("granite", p, n, 0, 4.4, length, top, 0, CLAD)
	var x := 0.0
	for q: Vector2 in ([glass, hole] if glass.y > 0.0 else [hole]):
		_face("granite", p, n, x, 2.2, q.x, 4.4, 0, CLAD)
		x = q.y
	if kind == "front":
		_face("granite", p, n, hole.y, 1.5, length, 4.4, 0, CLAD)
	for y: float in [1.6, 5.0, 5.6]:
		_face("granite", p, n, 0, y, hole.x if y < 2.0 else length, y + 0.02, 0.006, seam)
	var count := roundi(length / 1.35)
	for i in range(1, count):
		x = length * i / count
		_face("granite", p, n, x, 4.4, x + 0.02, 6.0, 0.006, seam)
		if x < hole.x:
			_face("granite", p, n, x, 1.0, x + 0.02, 2.2 if x > glass.x and x < glass.y else 4.4, 0.006, seam)
	if glass.y > 0.0:
		# The glass is in shop.gd: the hall is seen through it.
		var panes := roundi((glass.y - glass.x) / 1.8)
		for i in panes + 1:
			_slab("frame", p + u * lerpf(glass.x, glass.y, float(i) / panes) + Vector3.UP * 3.3, n, Vector3(0.08, 2.2, 0.08))
		for y: float in [2.2, 4.4]:
			_slab("frame", p + u * (glass.x + glass.y) / 2 + Vector3.UP * y, n, Vector3(glass.y - glass.x + 0.08, 0.08, 0.08))
	var stripe: Color = {"front": Color(0.36, 0.68, 0.16), "side": Color(0.52, 0.66, 0.78)}.get(kind, CLAD * 0.85)
	_slab("granite", p + u * length / 2 + Vector3.UP * 6.5 + n * 0.02, n, Vector3(length + 0.1, 1.0, 0.16), stripe)
	if kind != "front":
		return
	# The recess with the doors.
	var up := Vector3.UP * 2.9
	var a := p + u * hole.x + Vector3.UP * 1.5
	var b := p + u * hole.y + Vector3.UP * 1.5
	var back := -n * 1.6
	var shade := CLAD * 0.8
	_b.quad("granite", a, a + back, a + back + up, a + up, shade)
	_b.quad("granite", b + back, b, b + up, b + back + up, shade)
	_b.quad("granite", a, b, b + back, a + back, shade * 0.7)
	_b.quad("granite", a + back + up, b + back + up, b + up, a + up, shade)
	# The doors themselves and everything behind them are in shop.gd.
	var tan := Color(0.6, 0.55, 0.48)
	_face("granite", p, n, hole.x, 1.5, Shop.DOOR.x, 4.4, -1.6, tan)
	_face("granite", p, n, Shop.DOOR.y, 1.5, hole.y, 4.4, -1.6, tan)
	_face("granite", p, n, Shop.DOOR.x, 4.0, Shop.DOOR.y, 4.4, -1.6, tan)
	_slab("lamp", p + u * 14.6 + Vector3.UP * 4.36 - n * 0.8, n, Vector3(1.4, 0.05, 0.3))
	# The green canopy and the sign above it.
	_slab("granite", p + u * 14.85 + Vector3.UP * 5.05 + n * 0.25, n, Vector3(6.1, 1.2, 0.7), Color(0.36, 0.68, 0.16))
	_slab("granite", p + u * 14.1 + Vector3.UP * 6.6 + n * 0.12, n, Vector3(7.3, 1.85, 0.4), Color(0.69, 0.64, 0.55))
	var s := p + u * 10.5 + Vector3.UP * 5.7 + n * 0.33
	_b.picture("sign_5", s, s + u * 7.2, s + u * 7.2 + Vector3.UP * 1.8, s + Vector3.UP * 1.8)
	# The landing, ten steps down on each side, steel rails.
	var stone := Color(0.55, 0.56, 0.57)
	_slab("granite", p + u * (PORCH.x + PORCH.y) / 2 + Vector3.UP * (1.5 + low) / 2 + n * 1.1, n, Vector3(PORCH.y - PORCH.x, 1.5 - low, 2.2), stone)
	for side: float in [-1.0, 1.0]:
		var edge := PORCH.x if side < 0.0 else PORCH.y
		for i in 9:
			var h := 1.5 - 0.15 * (i + 1)
			_slab("granite", p + u * (edge + side * (i + 0.5) * 0.33) + Vector3.UP * (h + low) / 2 + n * 1.1, n, Vector3(0.33, h - low, 2.2), stone * (0.92 if i % 2 == 0 else 1.0))
		var from := p + u * edge + n * 2.12 + Vector3.UP * 1.5
		var to := from + u * side * 3.0 - Vector3.UP * 1.36
		for y: float in [0.45, 0.7, 0.95]:
			_b.tube("post", from + Vector3.UP * y, to + Vector3.UP * y, 0.025, 0.025, 6)
		for k in 4:
			var foot := from.lerp(to, k / 3.0)
			_b.tube("post", foot, foot + Vector3.UP * 0.95, 0.025, 0.025, 6)
	for y: float in [0.45, 0.7, 0.95]:
		_b.tube("post", p + u * PORCH.x + n * 2.12 + Vector3.UP * (1.5 + y), p + u * PORCH.y + n * 2.12 + Vector3.UP * (1.5 + y), 0.025, 0.025, 6)

# --- Old European houses: Belgrade, Vienna, Budapest -----------------------

const CLASSIC := [Color(0.86, 0.8, 0.66), Color(0.84, 0.7, 0.5), Color(0.76, 0.75, 0.72), Color(0.9, 0.84, 0.64), Color(0.84, 0.68, 0.6), Color(0.74, 0.77, 0.7), Color(0.9, 0.88, 0.84), Color(0.8, 0.72, 0.68)]
const CLASSIC_ROOF := [Color(0.42, 0.24, 0.18), Color(0.36, 0.37, 0.38), Color(0.48, 0.28, 0.2), Color(0.28, 0.3, 0.31)]

## A house of a hundred years: a plinth, shops or rusticated walls below, a cornice over them, windows in frames,
## hoods and pediments on the first floor with a balcony in the middle, a big cornice and a mansard roof.
## The walls against the neighbours are blind, the walls to the yard are plain.
func _classic(d: Dictionary) -> void:
	var id := int(d["id"])
	var y0: float = d["y"]
	var low: float = d["low"] - 1.0
	var ground: float = d["ground"]
	var level: float = d["level"]
	var upper := int(d["levels"]) - 1
	var top := y0 + ground + upper * level
	var shops := id % 5 < 3
	var hood := id / 3 % 3                   # 0: flat hoods, 1: pediments, 2: both in turn
	var blind: Array = d.get("blind", [])
	_wall = "granite"
	_paint = CLASSIC[id % CLASSIC.size()]
	var trim := _paint.lerp(Color(0.95, 0.94, 0.9), 0.55)
	_find_doors(d)
	for q: Array in d.get("doors", []):
		_classic_door(Vector3(q[0], y0, -q[1]), Vector3(q[2], 0, -q[3]), trim)
	for r in d["rings"].size():
		var ring: Array = d["rings"][r]
		for i in ring.size():
			var a := Vector3(ring[i][0], 0, -ring[i][1])
			var c: Array = ring[(i + 1) % ring.size()]
			var length := a.distance_to(Vector3(c[0], 0, -c[1]))
			if length < 0.05:
				continue
			var u := (Vector3(c[0], 0, -c[1]) - a) / length
			var n := u.cross(Vector3.UP)
			var at := func(y: float) -> Vector3: return a + Vector3.UP * y
			if r < blind.size() and i < blind[r].size() and blind[r][i] == 1:
				_face(_wall, at.call(low), n, 0, 0, length, top + 0.9 - low, 0, _paint * 0.88)
				continue
			var street: bool = r == 0
			_face("plinth", at.call(low), n, 0, 0, length, y0 + 0.4 - low, 0.04)
			var count := maxi(1, roundi(length / 3.3))
			var w := length / count
			_h = ground - 0.4
			for k in count:
				var p: Vector3 = at.call(y0 + 0.4) + u * w * k
				if w < 2.0 or _door_in(p, n, w):
					_rusticated(p, n, w)
				elif street and shops:
					_classic_shop(p, n, w)
				else:
					_window(p, n, w, 1.2, 2.0, _tint(), 1.1)
			_slab("granite", at.call(y0 + ground - 0.15) + u * length / 2 + n * 0.12, n, Vector3(length, 0.3, 0.24), trim)
			_h = level
			for f in upper:
				var y := y0 + ground + f * level
				for k in count:
					var p: Vector3 = at.call(y) + u * w * k
					if w < 1.9:
						_face(_wall, p, n, 0, 0, w, _h, 0, _tint())
					else:
						_classic_window(p, n, w, f, upper, k, count, street, hood, trim)
				if street and f > 0:
					_slab("granite", at.call(y + 0.8) + u * length / 2 + n * 0.04, n, Vector3(length, 0.12, 0.08), trim)
			if street and length > 6.0 and upper > 0:
				for x: float in [0.35, length - 0.35]:
					_slab("granite", at.call(y0 + ground + upper * level / 2) + u * x + n * 0.05, n, Vector3(0.6, upper * level, 0.1), trim)
			# The frieze and the cornice.
			_face(_wall, at.call(top), n, 0, 0, length, 0.9, 0, _paint)
			_slab("granite", at.call(top + 0.45) + u * length / 2 + n * 0.1, n, Vector3(length, 0.14, 0.2), trim)
			_slab("granite", at.call(top + 0.75) + u * length / 2 + n * 0.28, n, Vector3(length + 0.6, 0.3, 0.56), trim)
	var crown := top + 0.9
	var col: Color = CLASSIC_ROOF[id / 7 % CLASSIC_ROOF.size()]
	if not d.has("skirt"):
		var roof: Array = d["roof"]
		for i in range(0, roof.size(), 3):
			_b.tri("roof", Vector3(roof[i][0], crown, -roof[i][1]), Vector3(roof[i + 1][0], crown, -roof[i + 1][1]), Vector3(roof[i + 2][0], crown, -roof[i + 2][1]))
		return
	# The mansard: slopes from the open walls, the blind ones go straight up.
	var outer: Array = d["rings"][0]
	var inner: Array = d["skirt"]
	var hi: float = crown + d["skirt_h"]
	for i in outer.size():
		var j := (i + 1) % outer.size()
		var a := Vector3(outer[i][0], crown, -outer[i][1])
		var e := Vector3(outer[j][0], crown, -outer[j][1])
		var ia := Vector3(inner[i][0], hi, -inner[i][1])
		var ie := Vector3(inner[j][0], hi, -inner[j][1])
		var dead: bool = blind.size() > 0 and blind[0][i] == 1
		_b.quad(_wall if dead else "ribbed", a, e, ie, ia, _paint * 0.88 if dead else col * _rng.randf_range(0.9, 1.0))
		_b.quad(_wall if dead else "ribbed", e, a, ia, ie, col * 0.4)
		if not dead and i % 2 == 0 and a.distance_to(e) > 4.0 and upper > 1:
			_dormer((a + e) / 2, (ia + ie) / 2, col, trim)
	var flat: Array = d["skirt_roof"]
	for i in range(0, flat.size(), 3):
		_b.tri("ribbed", Vector3(flat[i][0], hi, -flat[i][1]), Vector3(flat[i + 1][0], hi, -flat[i + 1][1]), Vector3(flat[i + 2][0], hi, -flat[i + 2][1]), col * 0.85)

## A window of an upper floor. On the street it has a frame and a sill, on the first floor a hood or a pediment.
func _classic_window(p: Vector3, n: Vector3, w: float, f: int, upper: int, k: int, count: int, street: bool, hood: int, trim: Color) -> void:
	var balcony := street and f == 0 and count >= 3 and (k == count / 2 or count >= 7 and (k == 1 or k == count - 2))
	var ww := 1.25
	var lo := 0.1 if balcony else 0.95
	var wh := 2.75 if balcony else 2.0 if f < 2 else 1.75
	_window(p, n, w, ww, wh, _tint(), lo)
	if not street:
		return
	var u := Vector3.UP.cross(n)
	var c := p + u * w / 2
	var t := 0.14
	if not balcony:
		_slab("granite", c + Vector3.UP * (lo - 0.06) + n * 0.1, n, Vector3(ww + 0.4, 0.12, 0.2), trim)
	for x: float in [-1.0, 1.0]:
		_slab("granite", c + u * x * (ww + t) / 2 + Vector3.UP * (lo + wh / 2) + n * 0.04, n, Vector3(t, wh, 0.08), trim)
	_slab("granite", c + Vector3.UP * (lo + wh + t / 2) + n * 0.04, n, Vector3(ww + 2 * t, t, 0.08), trim)
	if balcony:
		_classic_balcony(c, n, ww, trim)
	if f == 0 and (hood == 1 or hood == 2 and k % 2 == 1):
		_pediment(c + Vector3.UP * (lo + wh + 0.22), n, ww + 0.5, trim)
	elif f == 0 or f < upper - 1:
		_slab("granite", c + Vector3.UP * (lo + wh + 0.3) + n * 0.12, n, Vector3(ww + 0.5, 0.12, 0.24), trim)

## A triangle over a window: the bottom middle, the direction out, the width.
func _pediment(o: Vector3, n: Vector3, w: float, trim: Color) -> void:
	var u := Vector3.UP.cross(n)
	var rise := 0.42
	_slab("granite", o + n * 0.12, n, Vector3(w, 0.1, 0.24), trim)
	_b.tri("granite", o - u * w / 2 + n * 0.2, o + u * w / 2 + n * 0.2, o + Vector3.UP * rise + n * 0.2, trim * 0.95)
	var tilt := atan2(rise, w / 2)
	var turn := Basis(u, Vector3.UP, n)
	for s: float in [-1.0, 1.0]:
		var mid := o + u * s * w / 4 + Vector3.UP * rise / 2 + n * 0.12
		_b.box("granite", mid + Vector3.UP * 0.05, Vector3(w / 2 / cos(tilt) + 0.12, 0.1, 0.24), trim, Basis(n, -s * tilt) * turn)

## A stone balcony with balusters on two brackets: the middle of the window, the direction out, the width of the window.
func _classic_balcony(c: Vector3, n: Vector3, ww: float, trim: Color) -> void:
	var u := Vector3.UP.cross(n)
	var wide := ww + 1.2
	var deep := 0.85
	var o := c + n * deep / 2
	_slab("granite", o + Vector3.UP * 0.02, n, Vector3(wide, 0.18, deep), trim)
	for x: float in [-1.0, 1.0]:
		_slab("granite", c + u * x * wide * 0.36 + n * 0.3 - Vector3.UP * 0.3, n, Vector3(0.18, 0.45, 0.5), trim)
	_slab("granite", o + n * (deep / 2 - 0.08) + Vector3.UP * 1.0, n, Vector3(wide, 0.1, 0.16), trim)
	for x: float in [-1.0, 1.0]:
		_slab("granite", o + u * x * (wide / 2 - 0.08) + Vector3.UP * 1.0, n, Vector3(0.16, 0.1, deep), trim)
	var posts := int(wide / 0.22)
	for q in posts + 1:
		_slab("granite", o + n * (deep / 2 - 0.08) + u * (q * wide / posts - wide / 2) + Vector3.UP * 0.55, n, Vector3(0.07, 0.8, 0.07), trim)
	for q in 3:
		for x: float in [-1.0, 1.0]:
			_slab("granite", o + u * x * (wide / 2 - 0.08) + n * (q / 2.0 - 0.5) * (deep - 0.2) + Vector3.UP * 0.55, n, Vector3(0.07, 0.8, 0.07), trim)

## The ground floor of a street: a shop window with a sign band between two rusticated piers.
func _classic_shop(p: Vector3, n: Vector3, w: float) -> void:
	var a := 0.4
	var b := w - 0.4
	var hi := minf(3.3, _h - 0.5)
	_rusticated(p, n, a)
	_rusticated(p + Vector3.UP.cross(n) * b, n, w - b)
	_face(_wall, p, n, a, 0, b, 0.45, 0, _paint * 0.9)
	_face(_wall, p, n, a, hi, b, _h, 0, _tint())
	_glazing(p, n, a, 0.45, b, hi, -0.15, 2)
	var sign: Color = [Color(0.16, 0.2, 0.18), Color(0.35, 0.12, 0.1), Color(0.12, 0.14, 0.2), Color(0.85, 0.83, 0.78)][_rng.randi() % 4]
	_face("granite", p, n, a + 0.1, hi + 0.12, b - 0.1, hi + 0.55, 0.03, sign)

## Plaster with deep horizontal grooves.
func _rusticated(p: Vector3, n: Vector3, w: float) -> void:
	_face(_wall, p, n, 0, 0, w, _h, 0, _paint * 0.95)
	var y := 0.5
	while y < _h - 0.2:
		_face("joint", p, n, 0, y, w, y + 0.035, 0.005)
		y += 0.5

## The entrance: stone jambs, a cornice over the door and a step.
func _classic_door(p: Vector3, n: Vector3, trim: Color) -> void:
	var u := Vector3.UP.cross(n)
	var h := Stairs.DOOR.y + 0.3
	for x: float in [-1.0, 1.0]:
		_slab("granite", p + u * x * (Stairs.DOOR.x / 2 + 0.2) + Vector3.UP * h / 2 + n * 0.08, n, Vector3(0.36, h, 0.16), trim)
	_slab("granite", p + Vector3.UP * (h + 0.2) + n * 0.14, n, Vector3(Stairs.DOOR.x + 1.1, 0.24, 0.3), trim)
	_slab("granite", p + Vector3.UP * (h + 0.45) + n * 0.06, n, Vector3(Stairs.DOOR.x + 0.6, 0.3, 0.12), trim * 0.92)
	_slab("plinth", p + Vector3.UP * 0.12 + n * 0.45, n, Vector3(Stairs.DOOR.x + 1.0, 0.24, 0.9))

## A window in the mansard: the bottom of its slope, the top of it.
func _dormer(a: Vector3, e: Vector3, col: Color, trim: Color) -> void:
	var out := Vector3(a.x - e.x, 0, a.z - e.z)
	var run := out.length()
	if run < 0.5:
		return
	var n := out / run
	var o := a.lerp(e, 0.35)
	var turn := Basis(Vector3.UP.cross(n), Vector3.UP, n)
	_b.box("granite", o + Vector3.UP * 0.75 - n * 0.4, Vector3(1.3, 1.5, 0.8), trim, turn)
	_face("glass", o - n * 0.0 + Vector3.UP.cross(n) * -0.4, n, 0, 0.25, 0.8, 1.3, 0.01, Color(0.75, 0.75, 0.75))
	_b.box("ribbed", o + Vector3.UP * 1.58 - n * 0.4, Vector3(1.5, 0.12, 1.0), col, turn)

## The entrance of a house of flats in a modern city: a frame of dark metal, a glass panel over the door, a thin canopy.
func _modern_door(p: Vector3, n: Vector3) -> void:
	var u := Vector3.UP.cross(n)
	var h := Stairs.DOOR.y + 0.3
	for x: float in [-1.0, 1.0]:
		_slab("dark", p + u * x * (Stairs.DOOR.x / 2 + 0.06) + Vector3.UP * (h + 0.35) / 2 + n * 0.05, n, Vector3(0.12, h + 0.35, 0.1))
	_face("glass", p, n, -Stairs.DOOR.x / 2, h, Stairs.DOOR.x / 2, h + 0.6, 0.02, Color(0.6, 0.6, 0.6))
	_slab("dark", p + Vector3.UP * (h + 0.65) + n * 0.05, n, Vector3(Stairs.DOOR.x + 0.24, 0.1, 0.1))
	_slab("metal", p + Vector3.UP * (h + 0.8) + n * 0.7, n, Vector3(Stairs.DOOR.x + 1.6, 0.1, 1.4))
	_slab("lamp", p + Vector3.UP * (h + 0.73) + n * 0.7, n, Vector3(0.4, 0.04, 0.12))
	_slab("plinth", p + Vector3.UP * 0.12 + n * 0.5, n, Vector3(Stairs.DOOR.x + 1.2, 0.24, 1.0))

## A door that does not open yet: a private house gets wood, steps up to the floor and a small roof over them,
## a shop or a school gets glass. p: the middle of the threshold at the floor of the house.
func _porch_door(p: Vector3, n: Vector3, rise: float, private: bool, id: int, opens := false) -> void:
	var u := Vector3.UP.cross(n)
	var w := 1.0 if private else 1.8
	var h := 2.1 if private else 2.4
	var wood: Color = [Color(0.36, 0.22, 0.14), Color(0.5, 0.33, 0.2), Color(0.24, 0.17, 0.13), Color(0.85, 0.85, 0.82), Color(0.3, 0.36, 0.3)][id % 5]
	if opens:                                     # the leaf is a node of its own, Home moves it; here only the frame
		for x: float in [-1.0, 1.0]:
			_slab("joint", p + u * x * (w / 2 + 0.04) + Vector3.UP * (h + 0.08) / 2 + n * 0.02, n, Vector3(0.08, h + 0.08, 0.06))
		_slab("joint", p + Vector3.UP * (h + 0.04) + n * 0.02, n, Vector3(w + 0.16, 0.08, 0.06))
	else:
		_face("joint", p, n, -w / 2 - 0.08, 0, w / 2 + 0.08, h + 0.08, 0.01)
	if opens:
		pass
	elif private:
		_face("granite", p, n, -w / 2, 0, w / 2, h, 0.03, wood)
		_face("granite", p, n, -w / 2 + 0.12, 0.25, w / 2 - 0.12, 0.95, 0.045, wood * 0.85)
		_face("granite", p, n, -w / 2 + 0.12, 1.1, w / 2 - 0.12, h - 0.15, 0.045, wood * 0.85)
		_slab("metal", p + u * (w / 2 - 0.15) + Vector3.UP * 1.0 + n * 0.07, n, Vector3(0.14, 0.04, 0.05))
	else:
		_face("glass", p, n, -w / 2, 0, w / 2, h, 0.03, Color(0.7, 0.7, 0.7))
		_face("frame", p, n, -0.03, 0, 0.03, h, 0.04)
		for x: float in [-1.0, 1.0]:
			_face("frame", p, n, x * w / 2 - 0.05, 0, x * w / 2 + 0.05, h, 0.04)
		_face("frame", p, n, -w / 2, h - 0.06, w / 2, h, 0.04)
	# A landing at the threshold, steps down from it to the ground.
	var ground := p.y - rise
	var risers := clampi(roundi(rise / 0.17), 1, 6)
	_slab("plinth", Vector3(p.x, (ground - 0.1 + p.y) / 2, p.z) + n * 0.3, n, Vector3(w + 0.8, p.y - ground + 0.1, 0.6))
	for k in range(1, risers):
		var top := ground + rise * (risers - k) / risers
		_slab("plinth", Vector3(p.x, (ground - 0.1 + top) / 2, p.z) + n * (0.6 + (k - 0.5) * 0.3), n, Vector3(w + 0.8, top - ground + 0.1, 0.3))
	if private:
		_slab("ribbed", p + Vector3.UP * (h + 0.35) + n * 0.55, n, Vector3(w + 0.9, 0.08, 1.1), Color(0.45, 0.3, 0.24))
	else:
		_slab("metal", p + Vector3.UP * (h + 0.3) + n * 0.6, n, Vector3(w + 1.2, 0.12, 1.2))
