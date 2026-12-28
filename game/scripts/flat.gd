class_name Flat
extends Node3D
## A flat behind a door on a landing of a long panel house: a hall from the door along the house,
## rooms on the street side and on the yard side, a kitchen next to the staircase, a bathroom at the end of the hall.
## Walls between rooms stand between the windows of the facade, so every room has its own windows.
## Stairs makes it in a worker thread when the player opens the door and frees it with the staircase.
## The axes are those of Stairs: X along the house, Z out to the street, Y up from the floor of the flat.

const HIGH := 2.6                      # from the floor to the ceiling
const HALL := 1.6
const T := 0.1                         # thickness of the inner walls
const OPEN := Vector2(0.8, 2.05)       # a doorway between rooms
const PAPER := [Color(0.86, 0.82, 0.7), Color(0.78, 0.84, 0.8), Color(0.88, 0.8, 0.76), Color(0.8, 0.82, 0.88), Color(0.9, 0.88, 0.82), Color(0.84, 0.86, 0.72), Color(0.92, 0.92, 0.9), Color(0.9, 0.84, 0.86), Color(0.86, 0.86, 0.82)]
## Colors that people choose for walls, from green to black. Half of the rooms get one of them.
const BOLD := [Color(0.36, 0.55, 0.32), Color(0.62, 0.52, 0.38), Color(0.12, 0.12, 0.13), Color(0.66, 0.58, 0.8), Color(0.86, 0.5, 0.2), Color(0.5, 0.16, 0.2),
	Color(0.2, 0.46, 0.5), Color(0.78, 0.64, 0.22), Color(0.86, 0.56, 0.62), Color(0.16, 0.22, 0.42), Color(0.4, 0.26, 0.18), Color(0.46, 0.5, 0.26),
	Color(0.5, 0.7, 0.86), Color(0.56, 0.8, 0.66), Color(0.9, 0.82, 0.3), Color(0.35, 0.35, 0.38), Color(0.62, 0.3, 0.5), Color(0.72, 0.36, 0.28)]
const INK := [Color(0.55, 0.42, 0.3), Color(0.45, 0.52, 0.36), Color(0.62, 0.4, 0.42), Color(0.4, 0.46, 0.58), Color(0.7, 0.6, 0.35), Color(0.5, 0.3, 0.25), Color(0.35, 0.4, 0.35)]
const TILES := [Color(0.92, 0.92, 0.9), Color(0.72, 0.82, 0.86), Color(0.76, 0.84, 0.74), Color(0.88, 0.82, 0.7), Color(0.5, 0.62, 0.7)]
const WALLS := preload("res://shaders/wallpaper.gdshader")
const FLOOR := 0.02                    # the floor is drawn a bit higher: the plinths and loggias of the house are at 0
const RECESS := 1.1                    # a loggia goes this much into the flat, its window is in the wall behind it
const FLOORS := [Color(0.55, 0.36, 0.22), Color(0.62, 0.45, 0.3), Color(0.42, 0.28, 0.2), Color(0.66, 0.56, 0.42)]

## What a bay of the facade has in its wall: [width, height, sill] of the window, or [] for none.
## The same numbers as House._facade.
static func window_of(kind: String, level: int) -> Array:
	match kind:
		"w2", "b":
			return [1.4 if kind == "w2" else 2.05, 1.45, 0.85]
		"w3":
			return [2.05, 1.45, 0.85]
		"mural":
			return [1.4, 1.45, 0.85] if level > 0 else []
		"s":
			return [0.8, 0.75, 1.4] if level > 0 else []
		"l", "yl", "yr":
			return [1.3, 1.45, 0.85]
	return []

## A window of a house by its outline as House._outline_bay draws it: [width, height, sill, kind], width 0 for none.
## k: the bay on its wall of `count`, level: the floor above the ground floor of shops, if there is one.
static func outline_window(style: String, k: int, count: int, level: int) -> Array:
	match style:
		"tower":
			if count >= 3 and k % 4 == 1:
				return [1.4, 1.45, 0.85, "l"]
			return [1.9 if k % 3 == 0 else 1.4, 1.45, 0.85, "w"]
		"public":
			return [2.1, 1.8, 0.85, "w"]
		"classic":
			return [1.25, 2.0 if level < 2 else 1.75, 0.95, "w"]
		"cottage":
			return [1.2, 1.3, 0.85, "w"]
	return [0.0, 0.0, 0.0, ""]

## Windows of walls [from, to, style, bay width, blind] that lie on the line z = at (along X) or x = at (along Z),
## between a and e along that line: [kind, from, to, width, height, sill], the same as the facade draws them.
static func bays_on(walls: Array, along_x: bool, at: float, a: float, e: float, level: int) -> Array:
	var out := []
	for ed: Array in walls:
		var p0: Vector2 = ed[0]
		var p1: Vector2 = ed[1]
		var u := p1 - p0
		var length := u.length()
		if length < 1.0 or ed[4]:
			continue
		u /= length
		if along_x and (absf(u.y) > 0.1 or absf(p0.y - at) > 0.3) or not along_x and (absf(u.x) > 0.1 or absf(p0.x - at) > 0.3):
			continue
		var count := maxi(1, roundi(length / float(ed[3])))
		var w := length / count
		for k in count:
			var q0 := p0 + u * w * k
			var q1 := p0 + u * w * (k + 1)
			var lo := minf(q0.x, q1.x) if along_x else minf(q0.y, q1.y)
			var hi := maxf(q0.x, q1.x) if along_x else maxf(q0.y, q1.y)
			var win := outline_window(ed[2], k, count, level)
			if hi > a and lo < e and win[0] > 0.0 and w >= (1.9 if ed[2] == "classic" else 2.2):      # narrower bays are blank, as on the facade
				out.append([win[3], lo, hi, win[0], win[1], win[2]])
	return out

var _b := MeshBuilder.new()
var _body := StaticBody3D.new()
var _side := 1.0
var _rng := RandomNumberGenerator.new()
var _lamps: Array[Vector3] = []
var _high := HIGH                      # the ceiling of this flat: a floor of the house less its slab
var _sunny: Array[Vector3] = []        # inside every window, where the light of the day comes in
var _lights: Array = []                # [OmniLight3D, a room without windows]
var _day_lights: Array[OmniLight3D] = []
var _probe: ReflectionProbe
var _time := -1
var _walls := {}                       # material name -> ShaderMaterial of the walls of one room
var _care := 0.0                       # how the people live: 0 everything new, 1 nothing was done for 40 years
var _russian := true
var rooms: Array = []                  # [x a, x b, z a, z b, wallpaper, floor, kind], for the self-test
var doors: Array[Vector3] = []         # the middles of the doorways, for the self-test
var ways: Array = []                   # doorways: [middle, along the wall, into the room, width]
var _leaves: Array = []                # inner doors: [hinge node, its closed turn, the side it opens to, open, want]

static var all: Array[Flat] = []
var _carpets: Array = []
var theme := ""

## Runs in a worker thread. spec: x0, x1 of the flat, front and back (z of the inner faces of the outer walls),
## door_x, door_z, door_at_x1 (the door is in the wall at x1), front_bays and back_bays ([kind, x0, x1]), level, seed, mirrored.
func setup(mats: Dictionary, spec: Dictionary) -> void:
	_side = -1.0 if spec["mirrored"] else 1.0
	_rng.seed = spec["seed"]
	_high = spec.get("high", HIGH)
	var x0: float = spec["x0"]
	var x1: float = spec["x1"]
	var fz: float = spec["front"]
	var bz: float = spec["back"]
	_russian = World.style == "soviet"
	_care = [0.05, 0.1, 0.4, 0.55, 0.85, 0.95][_rng.randi() % 6]
	var used: Array[int] = []
	if spec.get("small", false):
		_small(spec, used)
	else:
		_big(spec, used)
	# Floors, the ceiling, the lamps.
	var deep := []                             # [x0, x1, z of the outer wall, z behind the loggia]
	for q: Array in [[spec.get("front_bays", []), fz, -1.0], [spec["back_bays"], bz, 1.0]]:
		for bay: Array in q[0]:
			if bay[0] in ["l", "yl", "yr"] and minf(bay[2], x1) - maxf(bay[1], x0) >= 0.5:
				deep.append([maxf(bay[1], x0), minf(bay[2], x1), q[1], q[1] + q[2] * RECESS])
	for r: Array in rooms:
		var za: float = minf(r[2], r[3])
		var zb: float = maxf(r[2], r[3])
		var xs: Array[float] = [r[0], r[1]]
		for d: Array in deep:
			for x: float in [d[0], d[1]]:
				if x > r[0] and x < r[1] and not xs.has(x):
					xs.append(x)
		xs.sort()
		for i in xs.size() - 1:
			var a := za
			var e := zb
			for d: Array in deep:
				if (xs[i] + xs[i + 1]) / 2 > d[0] and (xs[i] + xs[i + 1]) / 2 < d[1]:
					if absf(d[2] - zb) < 0.01:
						e = d[3]
					elif absf(d[2] - za) < 0.01:
						a = d[3]
			_q("plain", Vector3(xs[i], FLOOR, e), Vector3(xs[i + 1], FLOOR, e), Vector3(xs[i + 1], FLOOR, a), Vector3(xs[i], FLOOR, a), r[5])
		_lamps.append(Vector3((r[0] + r[1]) / 2, _high - 0.3, (r[2] + r[3]) / 2) + Vector3.UP * (1.0 if r[6] in ["hall", "bath"] else 0.0))
		_b.box("shine", Vector3((r[0] + r[1]) / 2, _high - 0.06, (r[2] + r[3]) / 2), Vector3(0.3, 0.06, 0.3))
	_q("plain", Vector3(x0, _high, minf(fz, bz)), Vector3(x1, _high, minf(fz, bz)), Vector3(x1, _high, maxf(fz, bz)), Vector3(x0, _high, maxf(fz, bz)), Color(0.93, 0.93, 0.92))
	_furnish(spec)
	_box(Vector3((x0 + x1) / 2, -0.1, (fz + bz) / 2), Vector3(x1 - x0, 0.2, absf(fz - bz)))
	_box(Vector3((x0 + x1) / 2, _high + 0.1, (fz + bz) / 2), Vector3(x1 - x0, 0.2, absf(fz - bz)))
	var mesh := MeshInstance3D.new()
	if spec["mirrored"]:
		_b.mirror_x()
	var all := mats.duplicate()
	all.merge(_walls)
	for c: Array in _carpets:
		all[c[0]] = c[1]
	mesh.mesh = _b.build(all)
	mesh.layers = Stairs.LAYER
	add_child(mesh)
	add_child(_body)
	_inner_doors(mats)
	for p in _lamps:
		var l := OmniLight3D.new()
		var dark := p.y > _high                 # a hall or a bathroom: the lamp burns also by day
		p.y = _high - 0.3
		l.position = _v(p)
		_lights.append([l, dark])
		l.omni_range = 4.5
		l.light_energy = 0.55
		l.light_color = Color(1, 0.9, 0.75)
		l.light_cull_mask = Stairs.LAYER
		l.distance_fade_enabled = true
		l.distance_fade_begin = 14.0
		l.distance_fade_length = 4.0
		add_child(l)
	_sunny.sort_custom(func(a: Vector3, c: Vector3) -> bool: return a.x < c.x)
	for i in mini(_sunny.size(), 8):
		var w := OmniLight3D.new()
		w.position = _v(_sunny[i * _sunny.size() / mini(_sunny.size(), 8)])
		w.omni_range = 4.0
		w.light_cull_mask = Stairs.LAYER
		w.distance_fade_enabled = true
		w.distance_fade_begin = 14.0
		w.distance_fade_length = 4.0
		add_child(w)
		_day_lights.append(w)
	var probe := ReflectionProbe.new()
	_probe = probe
	probe.position = _v(Vector3((x0 + x1) / 2, _high / 2, (fz + bz) / 2))
	probe.size = Vector3(absf(x1 - x0) + 4, _high + 4, absf(fz - bz) + 4)
	probe.cull_mask = Stairs.LAYER
	probe.reflection_mask = Stairs.LAYER
	probe.interior = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(1, 0.97, 0.92)
	probe.ambient_color_energy = 0.5
	probe.intensity = 0.3
	add_child(probe)

## A flat at a side wall of the landing: the hall along the house from the door, rooms on both sides, the bathroom at its end.
func _big(spec: Dictionary, used: Array[int]) -> void:
	var x0: float = spec["x0"]
	var x1: float = spec["x1"]
	var fz: float = spec["front"]
	var bz: float = spec["back"]
	var level: int = spec["level"]
	var dz: float = spec["door_z"]
	var at_x1: bool = spec["door_at_x1"]
	# The hall between the back rooms and the front rooms. In a deep house it is wider, so that the rooms are not too deep.
	var h0 := dz - HALL / 2 - clampf(dz - HALL / 2 - bz - 5.4, 0.0, 1.8)
	var h1 := dz + HALL / 2
	var near := x1 if at_x1 else x0            # the end with the door
	var far := x0 if at_x1 else x1
	var dir := -1.0 if at_x1 else 1.0          # from the door into the flat
	# Rooms: cuts at the edges of the bays, 2.8 to 4.6 m apart, the kitchen near the door on the yard side.
	var front_cuts := _cuts(spec["front_bays"], near, far, dir, [3.6])
	var back_cuts := _cuts(spec["back_bays"], near, far, dir, [3.0, 3.6])
	# The bathroom closes the far end of the hall. It leaves room for the doorways of the last rooms.
	var last_front: float = absf(far - (front_cuts[-1] if not front_cuts.is_empty() else near))
	var last_back: float = absf(far - (back_cuts[-1] if not back_cuts.is_empty() else near))
	var bath := far - dir * clampf(minf(last_front, last_back) - 1.2, 1.4, 2.2)
	var edges: Array = [near] + front_cuts + [far]
	for i in edges.size() - 1:
		rooms.append([minf(edges[i], edges[i + 1]), maxf(edges[i], edges[i + 1]), h1, fz, _wall_style("room", used), FLOORS[_rng.randi() % FLOORS.size()], "room"])
	edges = [near] + back_cuts + [far]
	for i in edges.size() - 1:
		var kitchen := i == 0
		rooms.append([minf(edges[i], edges[i + 1]), maxf(edges[i], edges[i + 1]), bz, h0, _wall_style("kitchen" if kitchen else "room", used), Color(0.72, 0.7, 0.66) if kitchen else FLOORS[_rng.randi() % FLOORS.size()], "kitchen" if kitchen else "room"])
	var hall_col := _wall_style("hall", used)
	var hall_a := minf(near, bath)
	var hall_b := maxf(near, bath)
	rooms.append([hall_a, hall_b, h0, h1, hall_col, Color(0.5, 0.36, 0.26), "hall"])
	rooms.append([minf(bath, far), maxf(bath, far), h0, h1, _wall_style("bath", used), Color(0.8, 0.82, 0.84), "bath"])
	# Outer walls: windows of the facade on both long sides, the door of the flat at the staircase.
	_outer_z(fz, -1.0, x0, x1, spec["front_bays"], level, rooms)
	_outer_z(bz, 1.0, x0, x1, spec["back_bays"], level, rooms)
	for x: float in [x0, x1]:
		var holes: Array = [[dz - 0.5, dz + 0.5, 0.0, 2.1]] if (x == x1) == at_x1 else []
		if (x == x1) != at_x1:                 # the far end: in a house by its outline it can have windows
			for b: Array in spec.get("end_bays", []):
				var w: Array = b.slice(3)
				var mid: float = (b[1] + b[2]) / 2
				if w.size() > 2 and mid - w[0] / 2 > minf(fz, bz) + 0.2 and mid + w[0] / 2 < maxf(fz, bz) - 0.2:
					holes.append([mid - w[0] / 2, mid + w[0] / 2, w[2], w[2] + w[1]])
					_sunny.append(Vector3(x + (0.9 if x == x0 else -0.9), w[2] + w[1] / 2, mid))
		_wall_x(x, -1.0 if x == x1 else 1.0, minf(fz, bz), maxf(fz, bz), holes, rooms, true)
	# The sides and the top of the entrance through the wall of the staircase, seen from both sides.
	var door_x := x1 if at_x1 else x0
	var out_x := door_x + (0.2 if at_x1 else -0.2)
	var white := Color(0.9, 0.9, 0.88)
	for z: float in [dz - 0.5, dz + 0.5]:
		_two("plain", Vector3(door_x, 0, z), Vector3(out_x, 0, z), Vector3(out_x, 2.1, z), Vector3(door_x, 2.1, z), white)
	_two("plain", Vector3(door_x, 2.1, dz - 0.5), Vector3(out_x, 2.1, dz - 0.5), Vector3(out_x, 2.1, dz + 0.5), Vector3(door_x, 2.1, dz + 0.5), white)
	# Inner walls: along the hall with a doorway into every room, and between the rooms.
	for r: Array in rooms:
		if r[6] == "hall" or r[6] == "bath":
			continue
		var z: float = h1 if r[3] == fz else h0
		var mid: float = clampf((r[0] + r[1]) / 2, maxf(r[0], hall_a) + 0.55, minf(r[1], hall_b) - 0.55)      # into the hall, the sides of the opening clear of the walls across
		_inner_z(z, r[0], r[1], [[mid - OPEN.x / 2, mid + OPEN.x / 2, 0.0, OPEN.y]], rooms)
		doors.append(Vector3(mid, 0, z))
		ways.append([Vector3(mid, 0, z), Vector3.RIGHT, Vector3.BACK if r[3] == fz else Vector3.FORWARD, OPEN.x])
	for x: float in front_cuts:
		_inner_x(x, h1, fz, [], rooms)
	for x: float in back_cuts:
		_inner_x(x, bz, h0, [], rooms)
	_inner_x(bath, h0, h1, [[dz - 0.35, dz + 0.35, 0.0, OPEN.y]], rooms)
	doors.append(Vector3(bath, 0, dz))
	ways.append([Vector3(bath, 0, dz), Vector3.BACK, Vector3(dir, 0, 0), 0.7])

## A small flat behind the back wall of a landing: a short hall with the bathroom beside it, one room with the windows to the yard.
func _small(spec: Dictionary, used: Array[int]) -> void:
	var x0: float = spec["x0"]
	var x1: float = spec["x1"]
	var fz: float = spec["front"]              # the wall with the door
	var bz: float = spec["back"]
	var dx: float = spec["door_x"]
	var hz := fz - 1.8                         # the hall ends here, deep enough for the open door
	var left := dx - 0.6 - x0
	var right := x1 - dx - 0.6
	rooms.append([x0, x1, bz, hz, _wall_style("room", used), FLOORS[_rng.randi() % FLOORS.size()], "room"])
	var bath := -INF
	if maxf(left, right) >= 1.1:
		bath = dx - 0.55 if left > right else dx + 0.55
		if left > right:
			rooms.append([x0, bath, hz, fz, _wall_style("bath", used), Color(0.8, 0.82, 0.84), "bath"])
			rooms.append([bath, x1, hz, fz, _wall_style("hall", used), Color(0.5, 0.36, 0.26), "hall"])
		else:
			rooms.append([bath, x1, hz, fz, _wall_style("bath", used), Color(0.8, 0.82, 0.84), "bath"])
			rooms.append([x0, bath, hz, fz, _wall_style("hall", used), Color(0.5, 0.36, 0.26), "hall"])
	else:
		rooms.append([x0, x1, hz, fz, _wall_style("hall", used), Color(0.5, 0.36, 0.26), "hall"])
	_wall_with_windows(fz, -1.0, x0, x1, [], [[dx - 0.5, dx + 0.5, 0.0, 2.1]], rooms)
	var white := Color(0.9, 0.9, 0.88)
	for x: float in [dx - 0.5, dx + 0.5]:        # the sides of the entrance through the wall of the staircase
		_two("plain", Vector3(x, 0, fz), Vector3(x, 0, fz + 0.2), Vector3(x, 2.1, fz + 0.2), Vector3(x, 2.1, fz), white)
	_two("plain", Vector3(dx - 0.5, 2.1, fz), Vector3(dx + 0.5, 2.1, fz), Vector3(dx + 0.5, 2.1, fz + 0.2), Vector3(dx - 0.5, 2.1, fz + 0.2), white)
	_outer_z(bz, 1.0, x0, x1, spec["back_bays"], spec["level"], rooms)
	_wall_x(x0, 1.0, bz, fz, [], rooms, true)
	_wall_x(x1, -1.0, bz, fz, [], rooms, true)
	_inner_z(hz, x0, x1, [[dx - OPEN.x / 2, dx + OPEN.x / 2, 0.0, OPEN.y]], rooms)
	doors.append(Vector3(dx, 0, hz))
	ways.append([Vector3(dx, 0, hz), Vector3.RIGHT, Vector3.FORWARD, OPEN.x])
	if bath > -INF:
		_inner_x(bath, hz, fz, [[hz + 0.15, hz + 0.85, 0.0, OPEN.y]], rooms)
		doors.append(Vector3(bath, 0, hz + 0.5))
		ways.append([Vector3(bath, 0, hz + 0.5), Vector3.BACK, Vector3.LEFT if left > right else Vector3.RIGHT, 0.7])

# --- Furniture ---------------------------------------------------------------

## Things in every room by its role. Doorways and the way from the entrance stay free.
func _furnish(spec: Dictionary) -> void:
	theme = Furnish.theme_of(_care, _russian, _rng)
	var f := Furnish.new(_b, _rng, theme)
	var free: Array[Rect2] = []
	for w: Array in ways:
		var c: Vector3 = w[0]
		var along: Vector3 = w[1]
		var half := along.abs() * (float(w[3]) / 2 + 0.3) + (Vector3.ONE - along.abs()) * 1.0
		free.append(Rect2(c.x - half.x, c.z - half.z, half.x * 2, half.z * 2))
	if spec.get("small", false):
		var dx: float = spec["door_x"]
		free.append(Rect2(dx - 0.7, float(spec["front"]) - 1.3, 1.4, 1.3))
	else:
		var near: float = spec["x1"] if spec["door_at_x1"] else spec["x0"]
		var dz: float = spec["door_z"]
		free.append(Rect2(near - 1.3, dz - 0.7, 2.6, 1.4))
	f.keep_free(free)
	var fz: float = spec["front"]
	var bz: float = spec["back"]
	var living := false
	for r: Array in rooms:
		var role: String = r[6]
		var windows: Array[float] = []
		if role == "room" or role == "kitchen":
			var outer: float = fz if absf(r[3] - fz) < 0.01 or absf(r[2] - fz) < 0.01 else bz
			if spec.get("small", false):
				outer = bz
			windows = [outer, outer + (RECESS if outer == bz else -RECESS)]
		if role == "room":
			role = "living" if not living else "bedroom"
			living = true
		f.room(r, role, windows)
	for q: Array in f.solids:
		_box(q[0], q[1])
	_carpets = f.rugs

# --- Inner doors -----------------------------------------------------------

func _enter_tree() -> void:
	all.append(self)
	_daylight()

## Lamps by evening and night, the light of the windows by day. T changes the time, so it is checked all the time.
func _daylight() -> void:
	_time = World.time
	var day := _time <= 1
	for l: Array in _lights:
		(l[0] as OmniLight3D).visible = not day or l[1]
	for w in _day_lights:
		w.visible = _time != 3
		w.light_energy = [0.8, 1.0, 0.25, 0.0][_time]
		w.light_color = [Color(1, 0.92, 0.82), Color(0.9, 0.94, 1.0), Color(1, 0.7, 0.5), Color.WHITE][_time]
	if _probe:
		_probe.ambient_color_energy = [0.7, 0.85, 0.45, 0.35][_time]

func _process(_delta: float) -> void:
	if World.time != _time:
		_daylight()

func _exit_tree() -> void:
	all.erase(self)

## A leaf in every doorway, on hinges at one side, opening into the room. Most stand open, a bathroom is mostly shut.
func _inner_doors(mats: Dictionary) -> void:
	var paint: Color = [Color(0.92, 0.92, 0.9), Color(0.92, 0.92, 0.9), Color(0.45, 0.28, 0.17), Color(0.72, 0.56, 0.38), Color(0.3, 0.2, 0.15)][_rng.randi() % 5]
	var meshes := {}
	for w: Array in ways:
		var wide: float = w[3]
		if not meshes.has(wide):
			var b := MeshBuilder.new()
			b.box("plain", Vector3(wide / 2, OPEN.y / 2, 0), Vector3(wide - 0.02, OPEN.y - 0.02, 0.04), paint)
			for z: float in [-0.022, 0.022]:
				b.box("plain", Vector3(wide / 2, OPEN.y * 0.7, z), Vector3(wide - 0.2, OPEN.y * 0.45, 0.004), paint * 0.92)
				b.box("plain", Vector3(wide / 2, OPEN.y * 0.24, z), Vector3(wide - 0.2, OPEN.y * 0.3, 0.004), paint * 0.92)
				b.box("metal", Vector3(wide - 0.08, 1.0, z * 2.6), Vector3(0.12, 0.025, 0.03), Color(1.6, 1.5, 1.2))
			meshes[wide] = b.build(mats)
		var along: Vector3 = w[1] * Vector3(_side, 1, 1)
		var into: Vector3 = w[2] * Vector3(_side, 1, 1)
		var hinge := Node3D.new()
		hinge.position = _v(w[0]) - along * wide / 2 + Vector3.UP * FLOOR
		var turn := atan2(-along.z, along.x)
		var opens := signf(Vector3(-sin(turn), 0, -cos(turn)).dot(into))
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[wide]
		mi.layers = Stairs.LAYER
		hinge.add_child(mi)
		var body := StaticBody3D.new()
		var c := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(wide - 0.05, OPEN.y, 0.05)
		c.shape = box
		c.position = Vector3(wide / 2, OPEN.y / 2, 0)
		body.add_child(c)
		hinge.add_child(body)
		var bath: bool = absf(along.z) > 0.5 and wide < 0.75
		var open := 1.0 if _rng.randf() < (0.3 if bath else 0.75) else 0.0
		_leaves.append([hinge, turn, opens, open, open > 0.5])
		_place_leaf(_leaves[-1])
		add_child(hinge)

func _place_leaf(l: Array) -> void:
	var a: float = l[1] + l[2] * smoothstep(0.0, 1.0, l[3]) * 1.65
	(l[0] as Node3D).rotation = Vector3(0, a, 0)

## The inner door that the player can use from this place: [flat, number], or []. Of two doors close by, the one ahead wins.
static func door_near(p: Vector3, look := Vector3.ZERO) -> Array:
	var best := []
	var least := INF
	for f in all:
		for i in f._leaves.size():
			var m := f.to_global(f._v(f.ways[i][0]))
			var to := Vector2(m.x - p.x, m.z - p.z)
			if to.length() > 1.1 or absf(p.y - m.y) > 1.2:
				continue
			var score := to.length() - 0.6 * to.normalized().dot(Vector2(look.x, look.z))
			if score < least:
				least = score
				best = [f, i]
	return best

func use(i: int) -> void:
	_leaves[i][4] = not _leaves[i][4]
	set_physics_process(true)

func _physics_process(delta: float) -> void:
	var moving := false
	for l: Array in _leaves:
		var goal := 1.0 if l[4] else 0.0
		if l[3] != goal:
			l[3] = move_toward(l[3], goal, delta * 1.8)
			_place_leaf(l)
			moving = true
	if not moving:
		set_physics_process(false)

## The walls of a room: a new material, its name goes into the room. In Russia mostly wallpaper,
## a different pattern in every room, new or old by how the people live; tiles in the bathroom.
func _wall_style(kind: String, used: Array[int]) -> String:
	var m := ShaderMaterial.new()
	m.shader = WALLS
	var age := clampf(_care + _rng.randf_range(-0.15, 0.15), 0.0, 1.0)
	var pattern := 0
	var base: Color = PAPER[_rng.randi() % PAPER.size()]
	var ink: Color = INK[_rng.randi() % INK.size()].lerp(base, _rng.randf_range(0.2, 0.5))
	if _rng.randf() < 0.55:
		# A bold color: the picture is a lighter or a darker tone of it, or gold, cream, black.
		base = BOLD[_rng.randi() % BOLD.size()]
		var pick := _rng.randi() % 4
		ink = base.lightened(0.35) if pick == 0 else base.darkened(0.35) if pick == 1 else [Color(0.8, 0.66, 0.3), Color(0.92, 0.88, 0.78), Color(0.08, 0.08, 0.08)][_rng.randi() % 3]
		if ink.get_luminance() < 0.15 and base.get_luminance() < 0.15:
			ink = Color(0.8, 0.66, 0.3)
	if kind == "bath":
		pattern = 6
		base = TILES[_rng.randi() % TILES.size()]
	elif _russian and _rng.randf() < (0.6 if kind == "kitchen" else 0.88):
		var left := [1, 2, 3, 4, 5].filter(func(k: int) -> bool: return not used.has(k))
		pattern = left[_rng.randi() % left.size()] if not left.is_empty() else 1 + _rng.randi() % 5
		used.append(pattern)
	elif not _russian:
		age *= 0.3
		base = base.lerp(Color(0.95, 0.94, 0.92), 0.4)
	m.set_shader_parameter("base", base)
	m.set_shader_parameter("ink", ink)
	m.set_shader_parameter("pattern", pattern)
	m.set_shader_parameter("age", age)
	m.set_shader_parameter("seed", _rng.randf() * 100.0)
	m.set_shader_parameter("scale", _rng.randf_range(0.8, 1.4))
	m.set_shader_parameter("high", _high)
	var name := "walls_%d" % _walls.size()
	_walls[name] = m
	return name

## Where walls between rooms go: at edges of bays, 2.6 to 5.8 m apart, the first ones near the given widths from the door, then about 3.6 m.
func _cuts(bays: Array, near: float, far: float, dir: float, first: Array) -> Array:
	var edges: Array[float] = []
	for b: Array in bays:
		for x: float in [b[1], b[2]]:
			if (x - near) * dir > 2.4 and (far - x) * dir > 2.6 and not edges.has(x):
				edges.append(x)
	var out := []
	var at := near
	var k := 0
	while true:
		var want: float = first[k] if k < first.size() else 3.6
		k += 1
		var best := INF
		for x in edges:
			var step := (x - at) * dir
			if step > 2.6 and step < 5.8 and absf(step - want) < absf(best - want):
				best = step
		if best == INF or (far - (at + best * dir)) * dir < 2.8:
			break
		at += best * dir
		out.append(at)
	return out

func _v(p: Vector3) -> Vector3:
	return Vector3(p.x * _side, p.y, p.z)

func _q(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col := Color.WHITE) -> void:
	_b.quad(mat, a, b, c, d, col)

func _box(center: Vector3, size: Vector3) -> void:
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	c.position = _v(center)
	_body.add_child(c)

## The room that holds this point, for the color of a wall.
func _paper(p: Vector2, rooms: Array) -> String:
	for r: Array in rooms:
		if p.x >= r[0] - 0.01 and p.x <= r[1] + 0.01 and p.y >= minf(r[2], r[3]) - 0.01 and p.y <= maxf(r[2], r[3]) + 0.01:
			return r[4]
	return rooms[0][4]

## A face of a wall in the plane z = const, from u0 to u1 along X, with holes [u0, u1, v0, v1]. n: 1 looks to +Z.
func _face_z(z: float, n: float, u0: float, u1: float, holes: Array, mat: String, solid: bool) -> void:
	var pieces := _cut(u0, u1, holes)
	for p: Array in pieces:
		var a := Vector3(p[0], p[2], z)
		var b := Vector3(p[1], p[2], z)
		var c := Vector3(p[1], p[3], z)
		var d := Vector3(p[0], p[3], z)
		if n > 0:
			_q(mat, a, b, c, d)
		else:
			_q(mat, b, a, d, c)
		if solid:
			_box(Vector3((p[0] + p[1]) / 2, (p[2] + p[3]) / 2, z - n * 0.1), Vector3(p[1] - p[0], p[3] - p[2], 0.2))

## The same in the plane x = const along Z. n: 1 looks to +X.
func _face_x(x: float, n: float, u0: float, u1: float, holes: Array, mat: String, solid: bool) -> void:
	for p: Array in _cut(u0, u1, holes):
		var a := Vector3(x, p[2], p[1])
		var b := Vector3(x, p[2], p[0])
		var c := Vector3(x, p[3], p[0])
		var d := Vector3(x, p[3], p[1])
		if n > 0:
			_q(mat, a, b, c, d)
		else:
			_q(mat, b, a, d, c)
		if solid:
			_box(Vector3(x - n * 0.1, (p[2] + p[3]) / 2, (p[0] + p[1]) / 2), Vector3(0.2, p[3] - p[2], p[1] - p[0]))

## Rectangles [u0, u1, v0, v1] that cover u0..u1 by 0.._high without the holes.
func _cut(u0: float, u1: float, holes: Array) -> Array:
	var out := []
	var hs := holes.duplicate()
	hs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var at := u0
	for h: Array in hs:
		var a := maxf(h[0], u0)
		var b := minf(h[1], u1)
		if b <= a:
			continue
		if a > at:
			out.append([at, a, 0.0, _high])
		if h[2] > 0.0:
			out.append([a, b, 0.0, h[2]])
		if h[3] < _high:
			out.append([a, b, h[3], _high])
		at = b
	if u1 > at:
		out.append([at, u1, 0.0, _high])
	return out

## A long outer wall with the windows of its bays. n: the side it looks to, into the flat.
func _outer_z(z: float, n: float, x0: float, x1: float, bays: Array, level: int, rooms: Array) -> void:
	var holes := []
	var deep := []                             # loggias and niches: [x0, x1, the window]
	for b: Array in bays:
		var w: Array = b.slice(3) if b.size() > 3 else window_of(b[0], level)
		var a: float = maxf(b[1], x0)
		var e: float = minf(b[2], x1)
		if e - a < 0.5:
			continue
		if b[0] in ["l", "yl", "yr"]:
			var ww := minf(w[0] if b[0] != "l" else b[2] - b[1] - 0.9, e - a - 0.4)
			var mid: float = (a + e) / 2
			deep.append([a, e, [mid - ww / 2, mid + ww / 2, w[2], w[2] + w[1]] if ww > 0.5 else []])
			holes.append([a, e, 0.0, _high])
			continue
		if w.is_empty():
			continue
		var mid: float = (b[1] + b[2]) / 2
		var ww := minf(w[0], b[2] - b[1] - 0.3)
		if mid - ww / 2 < x0 + 0.1 or mid + ww / 2 > x1 - 0.1:
			continue
		holes.append([mid - ww / 2, mid + ww / 2, w[2], w[2] + w[1]])
	_wall_with_windows(z, n, x0, x1, holes.filter(func(h: Array) -> bool: return h[3] < _high), holes, rooms)
	for q: Array in deep:
		var z2 := z + n * RECESS
		var win: Array = [q[2]] if not q[2].is_empty() else []
		_wall_with_windows(z2, n, q[0], q[1], win, win, rooms)
		if q[0] > x0 + 0.01:
			_face_x(q[0], -1.0, minf(z, z2), maxf(z, z2), [], _paper(Vector2(q[0] - 0.3, z + n * 0.5), rooms), true)
		if q[1] < x1 - 0.01:
			_face_x(q[1], 1.0, minf(z, z2), maxf(z, z2), [], _paper(Vector2(q[1] + 0.3, z + n * 0.5), rooms), true)

## A wall in the plane z with window openings: the pieces in the colors of the rooms, the sides of the openings, sills and frames.
## frames: the openings that are windows; cut: all openings, also those where the wall goes back for a loggia.
func _wall_with_windows(z: float, n: float, x0: float, x1: float, frames: Array, cut: Array, rooms: Array) -> void:
	var cuts: Array[float] = [x0, x1]
	for r: Array in rooms:
		for x: float in [r[0], r[1]]:
			if x > x0 and x < x1 and not cuts.has(x):
				cuts.append(x)
	cuts.sort()
	for i in cuts.size() - 1:
		_face_z(z, n, cuts[i], cuts[i + 1], cut, _paper(Vector2((cuts[i] + cuts[i + 1]) / 2, z + n * 0.5), rooms), true)
	var glass := z - n * 0.2
	for h: Array in frames:
		_sunny.append(Vector3((h[0] + h[1]) / 2, (h[2] + h[3]) / 2, z + n * 0.9))
		var a := Vector3(h[0], h[2], z)
		var b := Vector3(h[1], h[2], z)
		var up := Vector3.UP * (float(h[3]) - float(h[2]))
		var g := Vector3(0, 0, -n * 0.2)
		var white := Color(0.92, 0.92, 0.9)
		_two("plain", a, b, b + g, a + g, white)
		_two("plain", a + up + g, b + up + g, b + up, a + up, white)
		_two("plain", a, a + g, a + g + up, a + up, white)
		_two("plain", b + g, b, b + up, b + g + up, white)
		_b.box("plain", Vector3((h[0] + h[1]) / 2, h[2] - 0.02, z + n * 0.08), Vector3(h[1] - h[0] + 0.2, 0.04, 0.28), white)
		var panes := 1 if h[1] - h[0] < 1.0 else 2 if h[1] - h[0] < 1.7 else 3
		for k in range(1, panes):
			var x: float = lerpf(h[0], h[1], float(k) / panes)
			_b.box("frame", Vector3(x, (h[2] + h[3]) / 2, glass + n * 0.03), Vector3(0.06, h[3] - h[2], 0.06))
		for y: float in [h[2] + 0.03, h[3] - 0.03]:
			_b.box("frame", Vector3((h[0] + h[1]) / 2, y, glass + n * 0.03), Vector3(h[1] - h[0], 0.06, 0.06))
		for x: float in [h[0] + 0.03, h[1] - 0.03]:
			_b.box("frame", Vector3(x, (h[2] + h[3]) / 2, glass + n * 0.03), Vector3(0.06, h[3] - h[2], 0.06))

## A quad seen from both sides.
func _two(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_q(mat, a, b, c, d, col)
	_q(mat, b, a, d, c, col)

## An end wall of the flat, in the plane x = const.
func _wall_x(x: float, n: float, z0: float, z1: float, holes: Array, rooms: Array, solid: bool) -> void:
	var cuts: Array[float] = [z0, z1]
	for r: Array in rooms:
		for z: float in [r[2], r[3]]:
			if z > z0 and z < z1 and not cuts.has(z):
				cuts.append(z)
	cuts.sort()
	for i in cuts.size() - 1:
		_face_x(x, n, cuts[i], cuts[i + 1], holes, _paper(Vector2(x + n * 0.5, (cuts[i] + cuts[i + 1]) / 2), rooms), solid)

## An inner wall along X at z between two rooms, both faces in the colors of their rooms.
func _inner_z(z: float, x0: float, x1: float, holes: Array, rooms: Array) -> void:
	var mid := (x0 + x1) / 2
	_face_z(z + T / 2, 1.0, x0, x1, holes, _paper(Vector2(mid, z + 0.5), rooms), false)
	_face_z(z - T / 2, -1.0, x0, x1, holes, _paper(Vector2(mid, z - 0.5), rooms), false)
	for p: Array in _cut(x0, x1, holes):
		_box(Vector3((p[0] + p[1]) / 2, (p[2] + p[3]) / 2, z), Vector3(p[1] - p[0], p[3] - p[2], T))
	for h: Array in holes:
		for x: float in [h[0], h[1]]:
			_two("plain", Vector3(x, 0, z - T / 2), Vector3(x, 0, z + T / 2), Vector3(x, h[3], z + T / 2), Vector3(x, h[3], z - T / 2), Color(0.9, 0.9, 0.88))
		_two("plain", Vector3(h[0], h[3], z - T / 2), Vector3(h[1], h[3], z - T / 2), Vector3(h[1], h[3], z + T / 2), Vector3(h[0], h[3], z + T / 2), Color(0.9, 0.9, 0.88))

## An inner wall along Z at x from z0 to z1.
func _inner_x(x: float, z0: float, z1: float, holes: Array, rooms: Array) -> void:
	var a := minf(z0, z1)
	var b := maxf(z0, z1)
	var mid := (a + b) / 2
	_face_x(x + T / 2, 1.0, a, b, holes, _paper(Vector2(x + 0.5, mid), rooms), false)
	_face_x(x - T / 2, -1.0, a, b, holes, _paper(Vector2(x - 0.5, mid), rooms), false)
	for p: Array in _cut(a, b, holes):
		_box(Vector3(x, (p[2] + p[3]) / 2, (p[0] + p[1]) / 2), Vector3(T, p[3] - p[2], p[1] - p[0]))
	for h: Array in holes:
		for z: float in [h[0], h[1]]:
			_two("plain", Vector3(x - T / 2, 0, z), Vector3(x + T / 2, 0, z), Vector3(x + T / 2, h[3], z), Vector3(x - T / 2, h[3], z), Color(0.9, 0.9, 0.88))
		_two("plain", Vector3(x - T / 2, h[3], h[0]), Vector3(x - T / 2, h[3], h[1]), Vector3(x + T / 2, h[3], h[1]), Vector3(x + T / 2, h[3], h[0]), Color(0.9, 0.9, 0.88))
