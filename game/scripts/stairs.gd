class_name Stairs
extends Node3D
## The entrance of a house: a door that opens with the key E and the staircase behind it.
## The door belongs to the tile. The staircase is made in a worker thread when the player comes close
## and goes away when the player leaves. Equal floors share their meshes, so all staircases together cost little.
##
## Local axes: the zero point is on the wall of the house under the middle of the door, X goes right for a person
## who looks at the house, Z goes out to the street, Y is up from the floor behind the door.
## From the door a lane goes in under the second flight. The first flight is to the right of it.
## proto/world.py (stairs_fit) checks with the same numbers that the staircase fits into the house.

const LAYER := 4                       # the lamps of the staircase light only this layer
const DOOR := Vector2(1.0, 2.1)
const X0 := -0.7                       # the left wall
const X1 := 2.1                        # the right wall
const GAP := Vector2(0.62, 0.78)       # between the two flights
const WING := 1.2                      # a landing is this much wider on each side
const FRONT := -0.35                   # inner side of the street wall
const M := -1.7                        # the edge of a landing with a window
const H := -4.2                        # the edge of a landing with doors
const BACK := -6.7
const THICK := 0.2                     # of the floors
const TALL := 2.6                      # from the last floor to the ceiling
const BUILD := 28.0                    # m to the player
const DROP := 45.0
const WHITE := Color(0.84, 0.84, 0.82)

## By the photos p1, p2, p3 in this order: walls, base strip, bars, handrail, doors.
const LOOKS := [
	{"kind": 0, "wall": Color(0.88, 0.71, 0.53), "base": Color(0.85, 0.62, 0.45), "bars": Color(0.9, 0.7, 0.52), "rail": Color(0.8, 0.13, 0.06)},
	{"kind": 1, "wall": Color(0.62, 0.68, 0.3), "base": Color(0.42, 0.08, 0.08), "bars": Color(0.62, 0.82, 0.52), "rail": Color(0.4, 0.07, 0.07)},
	{"kind": 2, "wall": Color(0.4, 0.72, 0.54), "base": Color(0.33, 0.08, 0.09), "bars": Color(0.03, 0.03, 0.035), "rail": Color(0.3, 0.15, 0.08)},
	{"kind": 0, "wall": Color(0.55, 0.68, 0.78), "base": Color(0.3, 0.4, 0.5), "bars": Color(0.6, 0.72, 0.8), "rail": Color(0.16, 0.26, 0.42)},
	{"kind": 1, "wall": Color(0.82, 0.74, 0.5), "base": Color(0.4, 0.2, 0.12), "bars": Color(0.45, 0.5, 0.52), "rail": Color(0.36, 0.14, 0.08)},
	{"kind": 2, "wall": Color(0.5, 0.68, 0.76), "base": Color(0.28, 0.16, 0.13), "bars": Color(0.05, 0.05, 0.055), "rail": Color(0.33, 0.17, 0.08)},
	{"kind": 0, "wall": Color(0.62, 0.76, 0.6), "base": Color(0.34, 0.47, 0.36), "bars": Color(0.66, 0.78, 0.62), "rail": Color(0.5, 0.16, 0.08)},
	{"kind": 2, "wall": Color(0.86, 0.76, 0.52), "base": Color(0.36, 0.1, 0.08), "bars": Color(0.04, 0.04, 0.045), "rail": Color(0.28, 0.13, 0.07)},
	{"kind": 0, "wall": Color(0.36, 0.58, 0.78), "base": Color(0.24, 0.36, 0.5), "bars": Color(0.34, 0.54, 0.72), "rail": Color(0.4, 0.2, 0.12)},      # only for houses that ask for it
	{"kind": 2, "wall": Color(0.92, 0.91, 0.88), "base": Color(0.46, 0.45, 0.43), "bars": Color(0.08, 0.08, 0.09), "rail": Color(0.28, 0.19, 0.12)},    # outside Russia: white walls, stone floors
]
const CLEAN := 9
const COMMON := 8                      # so many of them go to any house
const LEAVES := [Color(0.24, 0.12, 0.09), Color(0.12, 0.12, 0.13), Color(0.25, 0.17, 0.12), Color(0.17, 0.2, 0.19), Color(0.27, 0.1, 0.08)]

static var all: Array[Stairs] = []     # in the scene now
static var _meshes := {}
static var _lock := Mutex.new()

## Another city begins: its materials are new.
static func forget() -> void:
	all.clear()
	_meshes.clear()

var ground := 0.6                      # from the floor behind the door to the first floor with flats
var level := 2.8
var levels := 12
var look := 0
var number := 0                        # makes the traces on the walls of every entrance different
var dirty := false                     # many writings, soot on the ceilings, cans with cigarette ends
var flip := false                      # everything is mirrored, the flights are to the left
var wings := Vector2(WING, WING)
var picture := ""                      # the door is a part of this painting
var face := 0.1                        # how far the front side of the door stands from the wall
var shut_for_good := false             # there is no room for a staircase behind this door
var lift := false                      # a shaft fits behind the landings: the left lift works
var plan := {}                         # a long panel house: its depth, the ends of the section, the bays of both facades. Flats open then

const FLAT_Z := -5.5                   # the middle of the doors of the flats in the side walls of a landing
var _flat_open := {}                   # floor * 4 + side (0 left, 1 right, 2 and 3 in the back wall) -> how far the door is open
var _flat_want := {}
var _flat_leaf := {}
var _flat_task := {}
var _flat_made := {}                   # ready flats, Flat nodes
var _flat_ready := {}                  # made in a thread, wait for the scene
var _leaves_wait: Array[Node] = []     # leaves of the flat doors made in the thread

var open := 0.0
var want := 0.0
var inside: Node3D
var _mats := {}
var _leaf := Node3D.new()
var _bolt: CollisionShape3D
var _task := -1
var _made: Array[Node] = []            # parts of the staircase that wait for the scene
var _b: MeshBuilder
var _f := PackedFloat32Array()         # heights of the landings with doors
var _m := PackedFloat32Array()         # heights of the landings with windows

# --- The door ------------------------------------------------------------

func setup(mats: Dictionary, at: Transform3D, id: int) -> void:
	_mats = mats
	number = id
	transform = at
	var town: Dictionary = World.spec.get("stairs", {})
	dirty = town.get("dirty", false)
	look = int(town.get("looks", {}).get(str(number / 8), posmod(hash(number), COMMON) if World.style == "soviet" else CLEAN))
	add_child(_leaf)
	var side := -1.0 if flip else 1.0
	_leaf.position = Vector3(-DOOR.x / 2 * side, 0, face)
	var key := "door %s %s %s" % [picture, face, flip]
	_lock.lock()
	var pair: Array = _meshes.get(key, [])
	_lock.unlock()
	if pair.is_empty():
		pair = [_door_mesh(side), _frame_mesh()]
		_lock.lock()
		_meshes[key] = pair
		_lock.unlock()
	var a := MeshInstance3D.new()
	a.mesh = pair[0]
	a.layers = 1 | LAYER
	_leaf.add_child(a)
	var c := MeshInstance3D.new()
	c.mesh = pair[1]
	c.layers = 1 | LAYER
	c.visibility_range_end = 60.0
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(c)
	var body := StaticBody3D.new()
	_bolt = _box_shape(body, Vector3(0, DOOR.y / 2, face - 0.05), Vector3(DOOR.x + 0.1, DOOR.y, 0.1))
	add_child(body)
	set_physics_process(false)

func _door_mesh(side: float) -> ArrayMesh:
	var b := MeshBuilder.new()
	var w := DOOR.x - 0.01
	var x := DOOR.x / 2 * side
	b.box("door", Vector3(x, DOOR.y / 2 + 0.005, -0.03), Vector3(w, DOOR.y - 0.01, 0.05))
	if picture != "":
		# The painting is 3.2 x 2.56 m, the door begins 1.1 m from its left side.
		b.quad(picture, Vector3(x - w / 2, 0.005, -0.004), Vector3(x + w / 2, 0.005, -0.004), Vector3(x + w / 2, DOOR.y - 0.005, -0.004), Vector3(x - w / 2, DOOR.y - 0.005, -0.004), Color.WHITE, Rect2(1.1 / 3.2, 1.0 - DOOR.y / 2.56, 1.0 / 3.2, DOOR.y / 2.56))
	else:
		for y: float in [0.55, 1.5]:
			b.box("door", Vector3(x, y, 0.0), Vector3(w - 0.24, 0.8, 0.02), Color(0.8, 0.8, 0.8))
	var knob := (DOOR.x - 0.1) * side
	b.box("metal", Vector3(knob, 1.05, 0.045), Vector3(0.03, 0.36, 0.03))
	b.box("metal", Vector3(knob, 1.05, 0.015), Vector3(0.03, 0.03, 0.05))
	b.box("metal", Vector3(knob, 1.05, -0.09), Vector3(0.03, 0.2, 0.03))
	b.box("metal", Vector3(knob, 1.05, -0.06), Vector3(0.03, 0.03, 0.06))
	return b.build(_mats)

## The sides of the hole in the wall, and what shows that the door has an intercom.
func _frame_mesh() -> ArrayMesh:
	_b = MeshBuilder.new()
	var w := DOOR.x / 2
	var grey := Color(0.55, 0.55, 0.54)
	_q("whitewash", [Vector3(-w, 0, FRONT), Vector3(-w, 0, face), Vector3(-w, DOOR.y, face), Vector3(-w, DOOR.y, FRONT)], Vector3.RIGHT, grey)
	_q("whitewash", [Vector3(w, 0, FRONT), Vector3(w, 0, face), Vector3(w, DOOR.y, face), Vector3(w, DOOR.y, FRONT)], Vector3.LEFT, grey)
	_q("whitewash", [Vector3(-w, DOOR.y, FRONT), Vector3(w, DOOR.y, FRONT), Vector3(w, DOOR.y, face), Vector3(-w, DOOR.y, face)], Vector3.DOWN, grey)
	_q("plinth", [Vector3(-w, 0, FRONT), Vector3(w, 0, FRONT), Vector3(w, 0, 0), Vector3(-w, 0, 0)], Vector3.UP, grey)
	if picture == "":
		for x: float in [-w - 0.025, w + 0.025]:
			_b.box("metal", Vector3(x, DOOR.y / 2 + 0.03, face), Vector3(0.06, DOOR.y + 0.06, 0.04))
		_b.box("metal", Vector3(0, DOOR.y + 0.025, face), Vector3(DOOR.x, 0.06, 0.04))
	return _b.build(_mats)

func _enter_tree() -> void:
	all.append(self)

func _exit_tree() -> void:
	all.erase(self)
	_drop()

## The door that the player can use from this place, or null.
static func door_near(p: Vector3) -> Stairs:
	var best: Stairs = null
	var least := 2.0
	for s in all:
		var q := s.to_local(p)
		var d := Vector2(q.x, q.z - s.face).length()
		if d < least and absf(q.y) < 1.2 and not s.shut_for_good:
			least = d
			best = s
	return best

func use() -> void:
	want = 0.0 if want > 0.5 else 1.0
	set_physics_process(true)

## The game calls it a few times per second.
static func watch(p: Vector3) -> void:
	for s in all:
		if s.shut_for_good:
			continue
		var far := Vector2(p.x - s.global_position.x, p.z - s.global_position.z).length()      # not the height: the player can be on the last floor
		if far < BUILD and s.inside == null and s._task < 0:
			s._task = WorkerThreadPool.add_task(s._make)
			s.set_physics_process(true)
		elif far > DROP and s.inside != null:
			s._drop()
			s.want = 0.0
			s.set_physics_process(true)

func _drop() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	for n in _made:
		n.free()
	_made.clear()
	for k: int in _flat_task:
		WorkerThreadPool.wait_for_task_completion(_flat_task[k])
	_flat_task.clear()
	for f: Node in _flat_made.values() + _flat_ready.values():
		if f.is_inside_tree():
			f.queue_free()
		else:
			f.free()
	_flat_made.clear()
	_flat_ready.clear()
	_flat_open.clear()
	_flat_want.clear()
	for l: Node in _flat_leaf.values():
		if l.is_inside_tree():
			l.queue_free()
		else:
			l.free()
	_flat_leaf.clear()
	_leaves_wait.clear()
	if inside:
		inside.queue_free()
		inside = null

func is_ready() -> bool:
	return inside != null and _made.is_empty()

func holds(p: Vector3) -> bool:
	var q := to_local(p)
	if flip:
		q.x = -q.x
	return q.z < 0.0 and q.z > BACK - (2.1 if _working() else 0.3) and q.x > X0 - WING - 0.3 and q.x < X1 + WING + 0.3 and q.y > -1.0 and q.y < ground + level * levels + 1.0

func _physics_process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		inside = Node3D.new()
		inside.visible = false
		add_child(inside)
		for l in _leaves_wait:
			add_child(l)
		_leaves_wait.clear()
	if inside and not _made.is_empty():      # a few parts per step, so that the picture does not stop
		for i in mini(2, _made.size()):
			inside.add_child(_made.pop_back())
	var near := is_instance_valid(Walker.me) and Walker.me.active
	var p := to_local(Walker.me.global_position) if near else Vector3(0, 0, 99)
	if want > 0.5 and Vector2(p.x, p.z).length() > 4.0:
		want = 0.0                             # the door closes by itself
	var goal := want if is_ready() else 0.0
	if goal < open and Vector2(p.x, p.z).length() < 0.95 and absf(p.y) < 2.0:
		goal = open                            # somebody stands in the door
	if open != goal:
		open = move_toward(open, goal, delta * 1.6)
		_leaf.rotation.y = smoothstep(0.0, 1.0, open) * 1.75 * (1.0 if flip else -1.0)
		_bolt.disabled = open > 0.0
	if inside:
		inside.visible = open > 0.0 or (near and holds(Walker.me.global_position)) or _flat_open.values().any(func(v: float) -> bool: return v > 0.0)
	_flat_doors(delta, p)
	if inside == null and _task < 0 and open == 0.0 and _flat_task.is_empty():
		set_physics_process(false)

# --- The staircase -------------------------------------------------------

## Runs in a worker thread.
func _make() -> void:
	_heights()
	var n := _f.size()
	var out: Array[Node] = []
	var side := -1.0 if flip else 1.0
	for i in n:
		var kind := "first%s" % (n == 2) if i == 0 else "last" if i == n - 1 else "before last" if i == n - 2 else "mid%d" % (i % 3)
		var key := "%s %d %s %s %s %s %s %s%s%s" % [kind, look, flip, wings, level, ground if i == 0 else 0.0, levels > 5, _side_open(i, 0), _side_open(i, 1), _back_flats()]      # which walls open for flats too
		_lock.lock()
		var mesh: Mesh = _meshes.get(key)
		_lock.unlock()
		if mesh == null:
			mesh = _floor_mesh(i)
			_lock.lock()
			_meshes[key] = mesh
			_lock.unlock()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.layers = LAYER
		mi.position.y = _f[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 22.0
		out.append(mi)
		var marks := MeshInstance3D.new()
		marks.mesh = _marks_mesh(i)
		marks.layers = LAYER
		marks.position.y = _f[i]
		marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marks.visibility_range_end = 16.0
		out.append(marks)
		var top := _f[i + 1] - THICK if i < n - 1 else _f[i] + TALL
		for q: Vector3 in [Vector3(0.7, top - 0.35, -5.4)] + ([Vector3(1.4, _m[i] + 2.1, -1.1)] if i < n - 1 else []):
			var l := OmniLight3D.new()
			l.position = Vector3(q.x * side, q.y, q.z)
			l.omni_range = 5.0
			l.light_energy = 0.55 if q.z < -3.0 else 0.35
			l.light_color = Color(1, 0.93, 0.8)
			l.light_cull_mask = LAYER
			l.distance_fade_enabled = true
			l.distance_fade_begin = 12.0
			l.distance_fade_length = 5.0
			out.append(l)
		if ground < 2.0 or i > 0:
			var t := Label3D.new()
			t.text = str(i + (1 if ground < 2.0 else 0))
			t.font_size = 96
			t.pixel_size = 0.0032
			t.shaded = true
			t.outline_size = 0
			t.modulate = (LOOKS[look]["base"] as Color) * 0.8
			t.layers = LAYER
			t.position = Vector3((X0 + 0.02) * side, _f[i] + 1.95, H + 0.4)
			t.rotation.y = PI / 2 * side
			t.visibility_range_end = 14.0
			out.append(t)
	_solids(out, side)
	if _flats():
		_flat_leaves(out)
	if _working():
		var names := PackedStringArray()
		for i in n:
			names.append(str(i + (1 if ground < 2.0 else 0)) if ground < 2.0 or i > 0 else ("1" if World.style == "soviet" else "P"))
		var l := Lift.new()
		l.setup(_mats, _f, names, flip)
		out.append(l)
	# The sky must not light the staircase: this box has its own even light and its own reflections.
	var tall := _f[n - 1] + TALL
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0.7 * side, tall / 2, BACK / 2)
	probe.size = Vector3(22, tall + 16, 24)      # its effect fades at the edges of the box, so the box is bigger
	probe.origin_offset = Vector3(0, _f[0] + 1.6 - tall / 2, -2.0)
	probe.reflection_mask = LAYER
	probe.cull_mask = LAYER
	probe.interior = true
	probe.max_distance = 25.0
	probe.intensity = 0.4
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(1, 0.98, 0.95)
	probe.ambient_color_energy = 0.62
	out.append(probe)
	out.reverse()                                # the floors near the door come first, parts are taken from the end
	_made = out

# --- The flats ------------------------------------------------------------

## Flats open in long panel houses and in houses by their outline. Their doors are in the side walls of the landings.
func _flats() -> bool:
	if plan.is_empty():
		return false
	return plan.has("outline") or not flip and float(plan["depth"]) > 9.5

## Does the side wall of the landing on floor i open into a flat: side 0 left, 1 right.
func _side_open(i: int, side: int) -> bool:
	return _flats() and not _flat_spec(i * 4 + side).is_empty()

## Back flats: in long houses without a lift there are two doors in the back wall of a landing, small flats are behind it.
func _back_flats() -> bool:
	return _flats() and plan.has("depth") and not _working() and levels <= 5 and BACK - 0.2 + float(plan["depth"]) - 0.35 > 4.5

## Openings in the back wall of the landings: [x0, x1, height, a sill], for the lift or for the doors of the back flats.
func _back_openings() -> Array:
	if _working():
		return [[Lift.X - Lift.WIDE / 2, Lift.X + Lift.WIDE / 2, Lift.HIGH, true]]
	if _back_flats():
		return [[-0.6, 0.4, 2.1, false], [1.1, 2.1, 2.1, false]]
	return []

## Where the door of a flat is: the middle of its threshold, the turn of the door, the direction to the landing.
func _flat_place(side: int) -> Array:
	match side:
		0:
			return [Vector3(X0 - wings.x, 0, FLAT_Z), PI / 2, Vector3.RIGHT]
		1:
			return [Vector3(X1 + wings.y, 0, FLAT_Z), -PI / 2, Vector3.LEFT]
		2:
			return [Vector3(-0.1, 0, BACK), 0.0, Vector3.BACK]
	return [Vector3(1.6, 0, BACK), 0.0, Vector3.BACK]

## What the flat behind a door is: the spec of Flat.setup, or {} if there is none.
func _flat_spec(key: int) -> Dictionary:
	var i := key / 4
	var side := key % 4
	var xl := X0 - wings.x
	var xr := X1 + wings.y
	if i >= _f.size() or (ground > 2.0 and i == 0):
		return {}
	if plan.has("outline"):
		if side >= 2:
			return {}
		var r := _outline_rect(side == 1)
		if r.size.x < 4.5:
			return {}
		var level_ := i - (1 if ground > 2.0 else 0)           # the windows of the facade count the floors above the shops
		return {"x0": r.position.x, "x1": r.end.x, "front": FRONT, "back": r.position.y, "door_z": FLAT_Z, "door_at_x1": side == 0,
			"front_bays": _edge_bays(true, 0.0, r.position.x, r.end.x, level_), "back_bays": _edge_bays(true, r.position.y - 0.35, r.position.x, r.end.x, level_),
			"end_bays": _edge_bays(false, r.position.x - 0.35 if side == 0 else r.end.x + 0.35, r.position.y, r.end.y, level_),
			"level": level_, "high": level - 0.2, "seed": hash([number, key]), "mirrored": flip}
	var back := -float(plan["depth"]) + 0.35
	if side >= 2:
		if not _back_flats():
			return {}
		return {"small": true, "x0": xl + 0.1 if side == 2 else 0.8, "x1": 0.7 if side == 2 else xr - 0.1, "front": BACK - 0.2, "back": back,
			"door_x": -0.1 if side == 2 else 1.6, "back_bays": plan["back"], "level": i, "seed": hash([number, key]), "mirrored": false}
	var right := side == 1
	var x0: float = xr + 0.2 if right else float(plan["x0"]) + 0.1
	var x1: float = float(plan["x1"]) - 0.1 if right else xl - 0.2
	if x1 - x0 < 6.0:
		return {}
	return {"x0": x0, "x1": x1, "front": FRONT, "back": back, "door_z": FLAT_Z, "door_at_x1": not right,
		"front_bays": plan["front"], "back_bays": plan["back"], "level": i, "seed": hash([number, key]), "mirrored": false}

## The flat on one side of the landing in a house by its outline: the biggest rectangle in the outline from the wall
## of the landing to the side, from the street wall into the house. In the axes of the staircase before mirroring.
var _rects := {}
func _outline_rect(right: bool) -> Rect2:
	_lock.lock()
	var known: Variant = _rects.get(right)
	_lock.unlock()
	if known != null:
		return known
	var inner: PackedVector2Array = plan["inner"]
	var near := X1 + wings.y + 0.2 if right else X0 - wings.x - 0.2
	var inside := func(x0: float, x1: float, z0: float) -> bool:      # slivers along the street wall do not count
		var out := 0.0
		for g: PackedVector2Array in Geometry2D.clip_polygons(PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, FRONT), Vector2(x0, FRONT)]), inner):
			out += absf(House._area(g))
		return out < 0.05
	var best := Rect2()
	for k in range(9, 25):
		var wide := k * 0.5
		var x0 := near if right else near - wide
		var x1 := near + wide if right else near
		for d in range(18, 29):
			var z0 := FRONT - d * 0.5
			if wide * d * 0.5 > best.get_area() and inside.call(x0, x1, z0):
				best = Rect2(x0, z0, wide, FRONT - z0)
	if best.has_area():
		# Up to the walls: the windows are found on them.
		while inside.call(best.position.x - (0.0 if right else 0.05), best.end.x + (0.05 if right else 0.0), best.position.y) and best.size.x < 13.0:
			best = best.grow_individual(0.0 if right else 0.05, 0, 0.05 if right else 0.0, 0)
		while inside.call(best.position.x, best.end.x, best.position.y - 0.05) and best.size.y < 15.0:
			best = best.grow_individual(0, 0.05, 0, 0)
	_lock.lock()
	_rects[right] = best
	_lock.unlock()
	return best

## Windows of the walls of the outline on the line z = at (along X) or x = at (along Z), between a and e along that line:
## [kind, from, to, width, height, sill], the same as the facade draws them, see Flat.outline_window.
func _edge_bays(along_x: bool, at: float, a: float, e: float, level_: int) -> Array:
	return Flat.bays_on(plan["edges"], along_x, at, a, e, level_)

## A mirror across x = 0: the staircase of a mirrored door is built in the axes before mirroring.
const MIRROR := Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.BACK), Vector3.ZERO)

## A leaf of a flat door on every landing, hinged at the side nearer the street, with a solid body.
func _flat_leaves(out: Array[Node]) -> void:
	var b := MeshBuilder.new()
	var keep := _b
	_b = b
	var r := RandomNumberGenerator.new()
	r.seed = hash(number)
	_flat_door(Transform3D(Basis.IDENTITY, Vector3(0.5, 0, 0)), r, false)
	_b = keep
	if flip:
		b.mirror_x()
	var mesh := b.build(_mats)
	for i in _f.size():
		for side in 4:
			var key := i * 4 + side
			if _flat_spec(key).is_empty():
				continue
			var place := _flat_place(side)
			var frame := Transform3D(Basis(Vector3.UP, place[1]), place[0] + Vector3.UP * _f[i])
			var leaf := Node3D.new()
			leaf.transform = frame * Transform3D(Basis.IDENTITY, Vector3(-0.5, 0, 0))
			if flip:
				leaf.transform = MIRROR * leaf.transform * MIRROR
			leaf.set_meta("frame", leaf.transform)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.layers = LAYER
			leaf.add_child(mi)
			var body := StaticBody3D.new()
			_box_shape(body, Vector3(-0.5 if flip else 0.5, 1.05, 0.02), Vector3(1.0, 2.1, 0.08))
			leaf.add_child(body)
			_leaves_wait.append(leaf)        # not in `inside`: a closed door must be seen from the flat too
			_flat_leaf[key] = leaf

## The doors on a landing that do not open: [place, number] in the axes before mirroring. Their bells ring.
func _closed_doors(i: int) -> Array:
	var out := []
	for side in 2:
		if not _side_open(i, side):
			out.append([_flat_place(side)[0], i * 8 + side])
	if levels <= 5 and not _back_flats():
		out.append([Vector3(-0.1, 0, BACK), i * 8 + 2])
		out.append([Vector3(1.6, 0, BACK), i * 8 + 3])
	elif levels > 5 and wings.x > 0.0:
		out.append([Vector3(X0 - wings.x + 0.65, 0, BACK), i * 8 + 4])
	return out

## E at a door of a flat that does not open: its bell rings. True if there was such a door.
static func ring_near(p: Vector3) -> bool:
	for s in all:
		if s.inside == null or not s.holds(p):
			continue
		var q := s.to_local(p)
		if s.flip:
			q.x = -q.x
		for i in s._f.size():
			if absf(q.y - s._f[i]) > 1.0:
				continue
			var open_near := INF                   # a door that opens and stands closer wins
			for key: int in s._flat_leaf:
				if key / 4 == i:
					var o: Vector3 = s._flat_place(key % 4)[0]
					open_near = minf(open_near, Vector2(q.x - o.x, q.z - o.z).length())
			for d: Array in s._closed_doors(i):
				var at: Vector3 = d[0]
				var far := Vector2(q.x - at.x, q.z - at.z).length()
				if far < 1.2 and far < open_near:
					var bell := at + Vector3(0, s._f[i] + 1.4, 0)
					Bell.ring(s, Vector3(-bell.x if s.flip else bell.x, bell.y, bell.z), s.number * 64 + int(d[1]))
					return true
	return false

## The flat door that the player can use from this place: [stairs, key], or [].
static func flat_door_near(p: Vector3) -> Array:
	for s in all:
		if not s._flats() or not s.is_ready():
			continue
		var q := s.to_local(p)
		if s.flip:
			q.x = -q.x
		for key: int in s._flat_leaf:
			var at: Vector3 = s._flat_place(key % 4)[0]
			if absf(q.y - s._f[key / 4]) < 1.0 and Vector2(q.x - at.x, q.z - at.z).length() < 1.3:
				return [s, key]
	return []

func use_flat(key: int) -> void:
	_flat_want[key] = not _flat_want.get(key, false)
	if _flat_want[key] and not _flat_made.has(key) and not _flat_ready.has(key) and not _flat_task.has(key):
		_flat_task[key] = WorkerThreadPool.add_task(_make_flat.bind(key))
	set_physics_process(true)

## Runs in a worker thread.
func _make_flat(key: int) -> void:
	var f := Flat.new()
	f.setup(_mats, _flat_spec(key))
	f.position.y = _f[key / 4]
	_lock.lock()
	_flat_ready[key] = f
	_lock.unlock()

func _flat_doors(delta: float, p: Vector3) -> void:
	if flip:
		p.x = -p.x
	for key: int in _flat_task.keys():
		if WorkerThreadPool.is_task_completed(_flat_task[key]):
			WorkerThreadPool.wait_for_task_completion(_flat_task[key])
			_flat_task.erase(key)
			_lock.lock()
			var f: Flat = _flat_ready[key]
			_flat_ready.erase(key)
			_lock.unlock()
			add_child(f)
			_flat_made[key] = f
	for key: int in _flat_want:
		var i := key / 4
		var place := _flat_place(key % 4)
		var at: Vector3 = place[0]
		var d := Vector2(p.x - at.x, p.z - at.z)
		var out := Vector2(place[2].x, place[2].z).dot(d) > 0.0        # on the side of the landing
		if _flat_want[key] and (absf(p.y - _f[i]) > 3.0 or out and d.length() > 4.0):
			_flat_want[key] = false          # it closes behind a player who went away from the flat
		var goal := 1.0 if _flat_want[key] and _flat_made.has(key) else 0.0
		var o: float = _flat_open.get(key, 0.0)
		if goal < o and d.length() < 0.9 and absf(p.y - _f[i]) < 2.0:
			goal = o                           # somebody stands in the door
		if o != goal and _flat_leaf.has(key):
			o = move_toward(o, goal, delta * 1.6)
			_flat_open[key] = o
			var leaf: Node3D = _flat_leaf[key]
			leaf.transform = (leaf.get_meta("frame") as Transform3D) * Transform3D(Basis(Vector3.UP, smoothstep(0.0, 1.0, o) * (-1.6 if flip else 1.6)), Vector3.ZERO)

## The left lift of the landing takes people: the house is high and a shaft fits behind the wall.
func _working() -> bool:
	return lift and levels > 5

func _heights() -> void:
	_f = PackedFloat32Array()
	_m = PackedFloat32Array()
	if ground > 2.0:
		_f.append(0.0)                           # a high ground floor with shops, the flats begin above it
	for i in levels:
		_f.append(ground + i * level)
	for i in _f.size() - 1:
		# People walk in under the first landing, so it cannot be lower.
		_m.append(maxf((_f[i] + _f[i + 1]) / 2, 2.35 if i == 0 else 0.0))

static func _count(rise: float) -> int:
	return maxi(2, roundi(rise / 0.155))

## The lower end of the flight that goes up from landing `i` to the window.
func _start(i: int) -> float:
	return M - maxf(M - H, _count(_m[i] - _f[i]) * 0.23)

func _box_shape(body: StaticBody3D, center: Vector3, size: Vector3) -> CollisionShape3D:
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	c.position = center
	body.add_child(c)
	return c

func _solids(out: Array[Node], side: float) -> void:
	var n := _f.size()
	var tall := _f[n - 1] + TALL
	var xl := X0 - wings.x
	var xr := X1 + wings.y
	var walls := StaticBody3D.new()
	var put := func(body: StaticBody3D, a: Vector3, c: Vector3) -> void:
		var mid := (a + c) / 2
		_box_shape(body, Vector3(mid.x * side, mid.y, mid.z), (c - a).abs())
	put.call(walls, Vector3(xl, -1.0, BACK), Vector3(xr, 0.0, 0.0))
	# Both corners at the foot of the flights are cut, else a running walker sticks to them.
	var cut := 0.15
	var cl := cut if wings.x > 0.0 else 0.0
	var cr := cut if wings.y > 0.0 else 0.0
	put.call(walls, Vector3(X0 - 0.2, 0, H + cl), Vector3(X0, tall, FRONT))
	put.call(walls, Vector3(X1, 0, H + cr), Vector3(X1 + 0.2, tall, FRONT))
	for q: Array in [[X0, -1.0, cl], [X1, 1.0, cr]]:
		if q[2] > 0.0:
			var wedge := ConvexPolygonShape3D.new()
			var points := PackedVector3Array()
			for y: float in [0.0, tall]:
				for e: Vector2 in [Vector2(0, cut), Vector2(cut, 0), Vector2(cut, cut)]:
					points.append(Vector3((q[0] + q[1] * e.x) * side, y, H + e.y))
			wedge.points = points
			var cs := CollisionShape3D.new()
			cs.shape = wedge
			walls.add_child(cs)
	# The side walls of the landings: a doorway on every floor where a flat opens behind it.
	for wall in 2:
		var x := xl - 0.2 if wall == 0 else xr
		if not range(n).any(func(i: int) -> bool: return _side_open(i, wall)):
			put.call(walls, Vector3(x, 0, BACK), Vector3(x + 0.2, tall, H))
			continue
		put.call(walls, Vector3(x, 0, BACK), Vector3(x + 0.2, tall, FLAT_Z - 0.5))
		put.call(walls, Vector3(x, 0, FLAT_Z + 0.5), Vector3(x + 0.2, tall, H))
		if _f[0] > 0.0:
			put.call(walls, Vector3(x, 0, FLAT_Z - 0.5), Vector3(x + 0.2, _f[0], FLAT_Z + 0.5))
		for i in n:
			put.call(walls, Vector3(x, _f[i] + (2.1 if _side_open(i, wall) else 0.0), FLAT_Z - 0.5), Vector3(x + 0.2, _f[i + 1] if i < n - 1 else tall, FLAT_Z + 0.5))
	if wings.x > 0.0:
		put.call(walls, Vector3(xl, 0, H), Vector3(X0 - cut, tall, H + 0.2))
	if wings.y > 0.0:
		put.call(walls, Vector3(X1 + cut, 0, H), Vector3(xr, tall, H + 0.2))
	var at := xl                         # the back wall with the openings of the lift or of the back flats on every floor
	for o: Array in _back_openings():
		put.call(walls, Vector3(at, 0, BACK - 0.2), Vector3(o[0], tall, BACK))
		if _f[0] > 0.0:
			put.call(walls, Vector3(o[0], 0, BACK - 0.2), Vector3(o[1], _f[0], BACK))
		for i in n:
			put.call(walls, Vector3(o[0], _f[i] + o[2], BACK - 0.2), Vector3(o[1], _f[i + 1] if i < n - 1 else tall, BACK))
		at = o[1]
	put.call(walls, Vector3(at, 0, BACK - 0.2), Vector3(xr, tall, BACK))
	put.call(walls, Vector3(X0, 0, FRONT), Vector3(-DOOR.x / 2, 2.2, FRONT + 0.3))
	put.call(walls, Vector3(DOOR.x / 2, 0, FRONT), Vector3(X1, 2.2, FRONT + 0.3))
	put.call(walls, Vector3(X0, 2.15, FRONT), Vector3(X1, tall, FRONT + 0.3))
	put.call(walls, Vector3(GAP.x, 0, H), Vector3(GAP.y, tall, M - 0.02))           # between the flights
	put.call(walls, Vector3(GAP.x, 0, _start(0)), Vector3(GAP.y, _m[0] + 0.9, H))   # the first flight can be longer
	put.call(walls, Vector3(xl, tall, BACK), Vector3(xr, tall + 0.2, FRONT))
	put.call(walls, Vector3(GAP.y, _f[n - 1], H), Vector3(X1, _f[n - 1] + 1.2, H + 0.08))    # the last landing has a railing here
	out.append(walls)
	if _f[0] > 0.0:
		var steps := StaticBody3D.new()
		put.call(steps, Vector3(xl, 0, BACK), Vector3(xr, _f[0], H))
		_ramp(steps, X0, GAP.x, H + _low_run(), 0.0, H, _f[0], 1.0, side)
		out.append(steps)
	for i in n:
		var body := StaticBody3D.new()
		if i > 0:
			put.call(body, Vector3(xl, _f[i] - THICK, BACK), Vector3(xr, _f[i], H))
		if i < n - 1:
			put.call(body, Vector3(X0, _m[i] - THICK, M), Vector3(X1, _m[i], FRONT))
			_ramp(body, GAP.y, X1, _start(i), _f[i], M, _m[i], _f[i] + 1.0 if i == 0 else 0.25, side)
			_ramp(body, X0, GAP.x, M, _m[i], H, _f[i + 1], 0.25, side)
		out.append(body)

func _low_run() -> float:
	return _count(_f[0]) * 0.3

## A smooth slope through the edges of the steps. It begins one step before the flight.
func _ramp(body: StaticBody3D, x0: float, x1: float, z0: float, y0: float, z1: float, y1: float, thick: float, side: float) -> void:
	var step := (z1 - z0) / _count(y1 - y0)
	var points := PackedVector3Array()
	for x: float in [x0 * side, x1 * side]:
		for q: Vector2 in [Vector2(z0 - step, y0), Vector2(z1 - step, y1), Vector2(z1, y1)]:
			points.append(Vector3(x, q.y, q.x))
			points.append(Vector3(x, q.y - thick, q.x))
	var s := ConvexPolygonShape3D.new()
	s.points = points
	var c := CollisionShape3D.new()
	c.shape = s
	body.add_child(c)

# --- Shapes --------------------------------------------------------------

## A flat piece with four corners in a row that looks to the side `n`.
func _q(mat: String, p: Array, n: Vector3, col := Color.WHITE) -> void:
	if (p[1] - p[0]).cross(p[2] - p[0]).dot(n) + (p[2] - p[0]).cross(p[3] - p[0]).dot(n) > 0.0:
		_b.quad(mat, p[0], p[1], p[2], p[3], col)
	else:
		_b.quad(mat, p[1], p[0], p[3], p[2], col)

## A piece of a wall along Z at `x`: from the line y0..y1 up to the line t0..t1.
func _side(x: float, n: Vector3, z0: float, z1: float, y0: float, y1: float, t0: float, t1: float, mat: String, col: Color) -> void:
	if maxf(t0 - y0, t1 - y1) > 0.004:
		_q(mat, [Vector3(x, y0, z0), Vector3(x, y1, z1), Vector3(x, t1, z1), Vector3(x, t0, z0)], n, col)

## A wall along Z above a floor or a flight: base strip, paint up to 1.5 m, whitewash up to the ceiling.
func _wall_z(x: float, n: Vector3, z0: float, z1: float, y0: float, y1: float, t0: float, t1: float, base: float) -> void:
	var c: Dictionary = LOOKS[look]
	var a0 := minf(y0 + 1.5, t0)
	var a1 := minf(y1 + 1.5, t1)
	_side(x, n, z0, z1, y0, y1, a0, a1, "paint", c["wall"])
	_side(x, n, z0, z1, a0, a1, t0, t1, "whitewash", WHITE)
	_side(x + n.x * 0.012, n, z0, z1, y0, y1, minf(y0 + base, t0), minf(y1 + base, t1), "paint", c["base"])

## The same for a wall along X that looks to the side `n`.
func _wall_x(z: float, n: Vector3, x0: float, x1: float, y: float, t: float, base: float) -> void:
	if x1 - x0 < 0.01 or t - y < 0.01:
		return
	var c: Dictionary = LOOKS[look]
	var a := minf(y + 1.5, t)
	for q: Array in [[y, a, 0.0, "paint", c["wall"]], [a, t, 0.0, "whitewash", WHITE], [y, minf(y + base, t), 0.012, "paint", c["base"]]]:
		if q[1] - q[0] > 0.004:
			var o: float = z + n.z * q[2]
			_q(q[3], [Vector3(x0, q[0], o), Vector3(x1, q[0], o), Vector3(x1, q[1], o), Vector3(x0, q[1], o)], n, q[4])

func _flat(mat: String, x0: float, x1: float, z0: float, z1: float, y: float, n: Vector3, col: Color) -> void:
	_q(mat, [Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1)], n, col)

## A bar between two points: `wide` along X, `high` across it.
func _bar(mat: String, a: Vector3, c: Vector3, wide: float, high: float, col: Color) -> void:
	var d := (c - a).normalized()
	var up := d.cross(Vector3.RIGHT).normalized()
	_b.box(mat, (a + c) / 2, Vector3(wide, high, a.distance_to(c)), col, Basis(up.cross(d), up, d))

## Steps from z0, y0 to z1, y1.
func _flight(x0: float, x1: float, z0: float, y0: float, z1: float, y1: float) -> void:
	var kind: int = LOOKS[look]["kind"]
	var n := _count(y1 - y0)
	var run := (z1 - z0) / n
	var rise := (y1 - y0) / n
	var back := Vector3(0, 0, -signf(run))
	var mat := "terrazzo" if kind == 2 else "cement"
	var strips := [[x0, x1, false]]
	if kind == 1:
		strips = [[x0, x0 + 0.13, true], [x0 + 0.13, x1 - 0.13, false], [x1 - 0.13, x1, true]]
	for i in n:
		var z := z0 + run * i
		var y := y0 + rise * i
		for q: Array in strips:
			var m := "paint" if q[2] else mat
			var c: Color = LOOKS[look]["base"] if q[2] else Color.WHITE
			_q(m, [Vector3(q[0], y, z), Vector3(q[1], y, z), Vector3(q[1], y + rise, z), Vector3(q[0], y + rise, z)], back, c * 0.95)
			if i < n - 1:
				_flat(m, q[0], q[1], z, z + run, y + rise, Vector3.UP, c)
				if not q[2]:           # worn light edge
					_flat(m, q[0], q[1], z, z + run * 0.12, y + rise + 0.003, Vector3.UP, Color(1.25, 1.25, 1.22))
	# The last step is a part of the landing.
	_flat(mat, x0, x1, z1 - run, z1, y1, Vector3.UP, Color.WHITE)

## The railing of a flight: bars with a handrail. `x` is its middle, z0, y0 to z1, y1 is the line under the steps.
func _railing(x: float, z0: float, y0: float, z1: float, y1: float) -> void:
	var c: Dictionary = LOOKS[look]
	var n := _count(y1 - y0)
	var step := (z1 - z0) / n
	var rise := (y1 - y0) / n
	var line := func(z: float) -> float: return y0 + rise + (z - z0) / (z1 - z0) * (y1 - y0)
	var a := z0 + step * 0.4
	var e := z1 - step * 0.6
	var tall := 0.92
	var p := func(z: float, up: float) -> Vector3: return Vector3(x, line.call(z) + up, z)
	if c["kind"] == 2:
		_bar("paint", p.call(a, tall), p.call(e, tall), 0.075, 0.05, c["rail"])
		_bar("paint", p.call(a, 0.07), p.call(e, 0.07), 0.035, 0.02, c["bars"])
		_bar("paint", p.call(a, tall - 0.035), p.call(e, tall - 0.035), 0.035, 0.02, c["bars"])
		var count := roundi(absf(e - a) / 0.135)
		for i in count + 1:
			var foot: Vector3 = p.call(lerpf(a, e, float(i) / count), 0.02)
			_b.post("paint", foot, tall - 0.05, 0.022, Basis.IDENTITY, c["bars"])
			for y: float in [0.26, 0.6]:           # turned rings
				_b.post("paint", foot + Vector3.UP * (y - 0.05), 0.1, 0.04, Basis(Vector3.UP, PI / 4), c["bars"])
	else:
		_bar("paint", p.call(a, tall), p.call(e, tall), 0.06, 0.055, c["rail"])
		_bar("paint", p.call(a, 0.12), p.call(e, 0.12), 0.03, 0.035, c["bars"])
		_bar("paint", p.call(a, tall - 0.1), p.call(e, tall - 0.1), 0.03, 0.03, c["bars"])
		for z: float in [a, e]:                    # wide posts at the ends
			_b.post("paint", p.call(z, -0.25), tall + 0.25, 0.05, Basis.IDENTITY, c["bars"])
		var count := roundi(absf(e - a) / 0.17)
		for i in range(1, count):
			var foot: Vector3 = p.call(lerpf(a, e, float(i) / count), 0.12)
			_b.box("paint", foot + Vector3.UP * (tall - 0.22) / 2, Vector3(0.012, tall - 0.22, 0.04), c["bars"])

## Joins the railings of two flights at a landing.
func _turn(z: float, y: float) -> void:
	var c: Dictionary = LOOKS[look]
	_b.box("paint", Vector3((GAP.x + GAP.y) / 2, y, z), Vector3(GAP.y - GAP.x + 0.1, 0.055, 0.06), c["rail"])

## A flat door on a wall. `t`: its foot in the middle, it looks along Z.
func _flat_door(t: Transform3D, r: RandomNumberGenerator, mat := true) -> void:
	var col: Color = LEAVES[r.randi() % LEAVES.size()] * r.randf_range(0.85, 1.15)
	var put := func(mat: String, at: Vector3, size: Vector3, c: Color) -> void: _b.box(mat, t * at, size, c, t.basis)
	put.call("paint", Vector3(0, 1.03, 0.02), Vector3(1.0, 2.1, 0.05), col * 0.6)
	put.call("paint", Vector3(0, 1.01, 0.045), Vector3(0.88, 2.02, 0.03), col)
	match r.randi() % 3:
		0:
			for i in 7:
				put.call("paint", Vector3(-0.36 + i * 0.12, 1.01, 0.061), Vector3(0.008, 1.98, 0.004), col * 0.5)
		1:
			for y: float in [0.55, 1.5]:
				put.call("paint", Vector3(0, y, 0.063), Vector3(0.62, 0.72, 0.012), col * 1.25)
	put.call("metal", Vector3(0.35, 1.0, 0.085), Vector3(0.035, 0.18, 0.02), Color(1.6, 1.6, 1.6))
	put.call("metal", Vector3(0.3, 1.02, 0.11), Vector3(0.12, 0.02, 0.02), Color(1.8, 1.8, 1.8))
	put.call("metal", Vector3(0.35, 1.25, 0.07), Vector3(0.05, 0.05, 0.02), Color(1.5, 1.5, 1.5))
	put.call("metal", Vector3(0, 1.55, 0.066), Vector3(0.03, 0.03, 0.02), Color(1.8, 1.8, 1.8))
	if mat:                                    # the bell is on the wall; a leaf that moves goes without it
		put.call("plain", Vector3(0.62, 1.4, 0.02), Vector3(0.05, 0.08, 0.03), Color(0.85, 0.85, 0.82))
	if r.randf() < 0.6 and mat:
		put.call("plain", Vector3(0, 0.012, 0.4), Vector3(0.7, 0.02, 0.42), [Color(0.12, 0.12, 0.13), Color(0.25, 0.17, 0.1), Color(0.14, 0.2, 0.14)][r.randi() % 3])

func _lift(x: float) -> void:
	var at := Vector3(x, 0, BACK)
	_b.box("metal", at + Vector3(0, 1.05, 0.02), Vector3(1.0, 2.14, 0.06), Color(1.1, 1.1, 1.1))
	for s: float in [-1.0, 1.0]:
		_b.box("post", at + Vector3(s * 0.212, 1.01, 0.05), Vector3(0.416, 2.02, 0.02), Color(1.15, 1.15, 1.15))
	_b.box("metal", at + Vector3(0.62, 1.15, 0.015), Vector3(0.09, 0.2, 0.03), Color(1.6, 1.6, 1.6))
	_b.box("shine", at + Vector3(0.62, 1.15, 0.032), Vector3(0.025, 0.025, 0.01), Color(1, 0.35, 0.2))

## The frame of the working lift around its opening, with the call button. Its doors move, Lift makes them.
func _lift_frame(x: float) -> void:
	var at := Vector3(x, 0, BACK)
	var w := Lift.WIDE
	for s: float in [-1.0, 1.0]:
		_b.box("metal", at + Vector3(s * (w / 2 + 0.04), Lift.HIGH / 2 + 0.04, 0.02), Vector3(0.08, Lift.HIGH + 0.08, 0.05), Color(1.1, 1.1, 1.1))
	_b.box("metal", at + Vector3(0, Lift.HIGH + 0.04, 0.02), Vector3(w + 0.16, 0.08, 0.05), Color(1.1, 1.1, 1.1))
	_b.box("metal", at + Vector3(0.62, 1.15, 0.015), Vector3(0.09, 0.2, 0.03), Color(1.6, 1.6, 1.6))
	_b.box("shine", at + Vector3(0.62, 1.15, 0.032), Vector3(0.025, 0.025, 0.01), Color(1, 0.35, 0.2))
	_b.box("plain", at + Vector3(0, Lift.HIGH + 0.22, 0.01), Vector3(0.22, 0.16, 0.02), Color(0.08, 0.08, 0.08))

## A plant in a pot: long leaves, or a stem with small leaves.
func _plant(o: Vector3, r: RandomNumberGenerator) -> void:
	var clay: Color = [Color(0.42, 0.19, 0.13), Color(0.8, 0.79, 0.75), Color(0.5, 0.26, 0.16)][r.randi() % 3]
	var pot := 0.075
	for i in 8:
		var a := Vector3(cos(TAU * i / 8), 0, -sin(TAU * i / 8))
		var c := Vector3(cos(TAU * (i + 1) / 8), 0, -sin(TAU * (i + 1) / 8))
		_b.quad("plain", o + a * pot * 0.72, o + c * pot * 0.72, o + c * pot + Vector3.UP * 0.14, o + a * pot + Vector3.UP * 0.14, clay)
		_b.tri("plain", o + Vector3.UP * 0.125, o + a * pot + Vector3.UP * 0.125, o + c * pot + Vector3.UP * 0.125, Color(0.08, 0.055, 0.04))
	var green := Color(0.13, 0.3, 0.09) * r.randf_range(0.8, 1.3)
	var both := func(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
		_b.tri("plain", a, b, c, col)
		_b.tri("plain", a, c, b, col)
	var top := o + Vector3.UP * 0.12
	if r.randf() < 0.5:
		for i in 13:
			var ang := TAU * i / 13 + r.randf()
			var d := Vector3(cos(ang), 0, sin(ang))
			var side := Vector3(-d.z, 0, d.x) * 0.014
			var reach := r.randf_range(0.1, 0.24)
			var mid := top + d * reach * 0.5 + Vector3.UP * r.randf_range(0.16, 0.34)
			var tip := top + d * reach + Vector3.UP * r.randf_range(0.02, 0.25)
			var col := green * r.randf_range(0.8, 1.3)
			both.call(top - side, top + side, mid + side, col)
			both.call(top - side, mid + side, mid - side, col)
			both.call(mid - side, mid + side, tip, col)
	else:
		var tall := r.randf_range(0.35, 0.75)
		var bend := Vector3(r.randf_range(-0.12, 0.12), 0, r.randf_range(-0.02, 0.1))
		_b.post("plain", top, tall * 0.5, 0.014, Basis.IDENTITY, Color(0.25, 0.18, 0.1))
		for i in 34:
			var f := r.randf_range(0.3, 1.0)
			var ang := r.randf() * TAU
			var d := Vector3(cos(ang), r.randf_range(-0.3, 0.5), sin(ang))
			var at := top + Vector3.UP * tall * f + bend * f + d * 0.04
			var side := Vector3(-d.z, 0, d.x) * 0.03
			var tip := at + d * r.randf_range(0.08, 0.15)
			var col := green * r.randf_range(0.7, 1.4)
			both.call(at, (at + tip) / 2 + side, tip, col)
			both.call(at, tip, (at + tip) / 2 - side, col)

## The wall with a window above the landing `y`.
func _window(y: float, top: float, r: RandomNumberGenerator) -> void:
	var a := -0.15
	var e := 1.55
	var lo := y + 0.85
	var hi := y + 2.05
	var c: Dictionary = LOOKS[look]
	var paint: Color = c["wall"]
	var line := y + 1.5
	var z := FRONT
	for q: Array in [[X0, y, X1, lo, paint], [X0, lo, a, line, paint], [e, lo, X1, line, paint], [X0, line, a, hi, WHITE], [e, line, X1, hi, WHITE], [X0, hi, X1, top, WHITE]]:
		_q("whitewash" if q[4] == WHITE else "paint", [Vector3(q[0], q[1], z), Vector3(q[2], q[1], z), Vector3(q[2], q[3], z), Vector3(q[0], q[3], z)], Vector3.FORWARD, q[4])
	var base := 0.3 if c["kind"] == 2 else 0.12
	_q("paint", [Vector3(X0, y, z - 0.012), Vector3(X1, y, z - 0.012), Vector3(X1, y + base, z - 0.012), Vector3(X0, y + base, z - 0.012)], Vector3.FORWARD, c["base"])
	# The sides of the opening, the frame, the glass and the sill.
	var g := -0.12
	_q("whitewash", [Vector3(a, lo, z), Vector3(a, lo, g), Vector3(a, hi, g), Vector3(a, hi, z)], Vector3.RIGHT, WHITE)
	_q("whitewash", [Vector3(e, lo, z), Vector3(e, lo, g), Vector3(e, hi, g), Vector3(e, hi, z)], Vector3.LEFT, WHITE)
	_q("whitewash", [Vector3(a, hi, z), Vector3(e, hi, z), Vector3(e, hi, g), Vector3(a, hi, g)], Vector3.DOWN, WHITE)
	var mid := (a + e) / 2
	for x: float in [a + 0.03, mid, e - 0.03]:
		_b.box("frame", Vector3(x, (lo + hi) / 2, g), Vector3(0.08 if x == mid else 0.06, hi - lo, 0.06))
	for h: float in [lo + 0.03, hi - 0.03]:
		_b.box("frame", Vector3(mid, h, g), Vector3(e - a, 0.06, 0.055))
	_q("clear", [Vector3(a, lo, g), Vector3(e, lo, g), Vector3(e, hi, g), Vector3(a, hi, g)], Vector3.FORWARD)
	_b.box("frame", Vector3(mid, lo - 0.015, -0.27), Vector3(e - a + 0.16, 0.035, 0.32))
	# Pots on the sill. Everybody grows something in an entrance like that.
	var pots := r.randi_range(1, 4) if c["kind"] == 2 or r.randf() < 0.5 else 0
	for i in pots:
		_plant(Vector3(lerpf(a + 0.15, e - 0.15, (i + 0.5) / pots) + r.randf_range(-0.06, 0.06), lo + 0.003, -0.29), r)
	# A cast-iron radiator with its pipe.
	var iron: Color = c["base"] if c["kind"] > 0 else c["wall"] * 0.93
	for i in 6:
		var x := 0.95 + i * 0.085
		_b.box("paint", Vector3(x, y + 0.42, z - 0.1), Vector3(0.062, 0.5, 0.13), iron)
		_b.box("paint", Vector3(x, y + 0.42, z - 0.1), Vector3(0.035, 0.56, 0.09), iron * 0.9)
	for q: Array in [[y + 0.62, 1.0], [y + 0.24, 1.0]]:
		_b.box("paint", Vector3((X0 + 0.1 + 0.95) / 2, q[0], z - 0.07), Vector3(0.85 - X0, 0.028, 0.028), iron)
	_b.post("paint", Vector3(X0 + 0.1, y, z - 0.07), top - y, 0.032, Basis.IDENTITY, iron)

## Everything between landing `i` with doors and the next one. Zero height is the floor of this landing.
func _floor_mesh(i: int) -> ArrayMesh:
	_b = MeshBuilder.new()
	var c: Dictionary = LOOKS[look]
	var kind: int = c["kind"]
	var base := 0.3 if kind == 2 else 0.12
	var r := RandomNumberGenerator.new()
	r.seed = hash([look, i % 3, i == 0])
	var o := _f[i]
	var last := i == _f.size() - 1
	var top := TALL if last else _f[i + 1] - o                  # the next floor, or the ceiling
	var under := top if last else top - THICK
	var xl := X0 - wings.x
	var xr := X1 + wings.y
	var floor_mat := ["cement", "cement", "stair_tile"][kind] as String
	# The landing with doors.
	_flat(floor_mat, xl, xr, BACK, H, 0.0, Vector3.UP, Color.WHITE)
	if i == 0 and o > 0.0:
		_flight(X0, GAP.x, H + _low_run(), -o, H, 0.0)
	_flat("whitewash", xl, xr, BACK, H, under, Vector3.DOWN, WHITE)
	for q: Array in [[xl, Vector3.RIGHT, 0], [xr, Vector3.LEFT, 1]]:
		var x: float = q[0]
		var n: Vector3 = q[1]
		if not _side_open(i, q[2]):
			_wall_z(x, n, BACK, H, 0, 0, under, under, base)
		else:
			_wall_z(x, n, BACK, FLAT_Z - 0.5, 0, 0, under, under, base)
			_wall_z(x, n, FLAT_Z + 0.5, H, 0, 0, under, under, base)
			_side(x, n, FLAT_Z - 0.5, FLAT_Z + 0.5, 2.1, 2.1, under, under, "whitewash", WHITE)
			var far := x - n.x * 0.2         # the other side of the wall
			_q("whitewash", [Vector3(far, 0, FLAT_Z - 0.5), Vector3(x, 0, FLAT_Z - 0.5), Vector3(x, 2.1, FLAT_Z - 0.5), Vector3(far, 2.1, FLAT_Z - 0.5)], Vector3.BACK, WHITE)
			_q("whitewash", [Vector3(far, 0, FLAT_Z + 0.5), Vector3(x, 0, FLAT_Z + 0.5), Vector3(x, 2.1, FLAT_Z + 0.5), Vector3(far, 2.1, FLAT_Z + 0.5)], Vector3.FORWARD, WHITE)
			_q("whitewash", [Vector3(far, 2.1, FLAT_Z - 0.5), Vector3(x, 2.1, FLAT_Z - 0.5), Vector3(x, 2.1, FLAT_Z + 0.5), Vector3(far, 2.1, FLAT_Z + 0.5)], Vector3.DOWN, WHITE)
	var at := xl
	for gap: Array in _back_openings():
		var a: float = gap[0]
		var e: float = gap[1]
		var high: float = gap[2]
		_wall_x(BACK, Vector3.BACK, at, a, 0, under, base)
		_q("whitewash", [Vector3(a, high, BACK), Vector3(e, high, BACK), Vector3(e, under, BACK), Vector3(a, under, BACK)], Vector3.BACK, WHITE)
		if gap[3]:
			_q("plain", [Vector3(a, 0, BACK), Vector3(a, 0, BACK - 0.24), Vector3(e, 0, BACK - 0.24), Vector3(e, 0, BACK)], Vector3.UP, Color(0.5, 0.5, 0.5))      # the sill
		for x: float in [a, e]:      # the sides of the opening in the wall
			var n := Vector3.RIGHT if x == a else Vector3.LEFT
			_q("whitewash", [Vector3(x, 0, BACK), Vector3(x, 0, BACK - 0.2), Vector3(x, high, BACK - 0.2), Vector3(x, high, BACK)], n, WHITE)
		_q("whitewash", [Vector3(a, high, BACK - 0.2), Vector3(e, high, BACK - 0.2), Vector3(e, high, BACK), Vector3(a, high, BACK)], Vector3.DOWN, WHITE)
		at = e
	_wall_x(BACK, Vector3.BACK, at, xr, 0, under, base)
	_wall_x(H, Vector3.FORWARD, xl, X0, 0, under, base)
	_wall_x(H, Vector3.FORWARD, X1, xr, 0, under, base)
	_doors(xl, xr, r, i)
	_b.box("shine", Vector3(0.7, under - 0.03, -5.45), Vector3(0.24, 0.06, 0.24))
	# Pipes in the corner, with a grey-white paint.
	for k in 2:
		_b.tube("frame", Vector3(xr - 0.12 - k * 0.13, 0, H - 0.1), Vector3(xr - 0.12 - k * 0.13, under, H - 0.1), 0.035, 0.035, 8)
	if last:
		_top_floor(o)
		return _done()
	var m := _m[i] - o
	var s := _start(i)
	var next := _m[i + 1] - o if i + 2 < _f.size() else top + TALL          # the next landing with a window, or the ceiling
	var next_under := next - THICK if i + 2 < _f.size() else next
	_q("whitewash", [Vector3(X0, under, H), Vector3(X1, under, H), Vector3(X1, top, H), Vector3(X0, top, H)], Vector3.BACK, WHITE)      # the edge of the next floor
	# The landing with a window.
	_flat(floor_mat, X0, X1, M, FRONT, m, Vector3.UP, Color.WHITE)
	_flat("whitewash", X0, X1, M, FRONT, m - THICK, Vector3.DOWN, WHITE)
	_q("whitewash", [Vector3(X0, m - THICK, M), Vector3(X1, m - THICK, M), Vector3(X1, m, M), Vector3(X0, m, M)], Vector3.FORWARD, WHITE)
	_window(m, next_under, r)
	_wall_z(X0, Vector3.RIGHT, M, FRONT, m, m, next_under, next_under, base)
	_wall_z(X1, Vector3.LEFT, M, FRONT, m, m, next_under, next_under, base)
	# Both flights: steps, the white side below, the stringers, railings.
	_flight(GAP.y, X1, s, 0.0, M, m)
	_flight(X0, GAP.x, M, m, H, top)
	var low := THICK
	var rise_a := m / _count(m)
	var rise_b := (top - m) / _count(top - m)
	if i > 0:
		_q("whitewash", [Vector3(GAP.y, -low, H), Vector3(X1, -low, H), Vector3(X1, m - low, M), Vector3(GAP.y, m - low, M)], Vector3.DOWN, WHITE)
		_side(GAP.y, Vector3.LEFT, H, M, -low, m - low, rise_a, m + rise_a, "paint", c["base"])
	_q("whitewash", [Vector3(X0, m - low, M), Vector3(GAP.x, m - low, M), Vector3(GAP.x, top - low, H), Vector3(X0, top - low, H)], Vector3.DOWN, WHITE)
	_side(GAP.x, Vector3.RIGHT, M, H, m - low, top - low, m + rise_b, top + rise_b, "paint", c["base"])
	_railing(GAP.y + 0.02, s, 0.0, M, m)
	_railing(GAP.x - 0.02, M, m, H, top)
	_turn(M - 0.12, m + 0.94)
	if i + 2 < _f.size():
		_turn(H + 0.1, top + 1.0)
	# The outer walls along the flights go up to the flights of the next floor.
	var a_top := func(z: float) -> float:
		return top + TALL if i + 2 >= _f.size() else lerpf(top, next, (z - H) / (M - H)) - low
	var b_top := func(z: float) -> float:
		if i + 2 >= _f.size():
			return top + TALL
		return lerpf(next, _f[i + 2] - o, (z - M) / (H - M)) - low
	var a_low := func(z: float) -> float: return m * (z - s) / (M - s)
	var from := maxf(s, H)
	_wall_z(X1, Vector3.LEFT, from, M, a_low.call(from), m, a_top.call(from), a_top.call(M), base + rise_a)
	_wall_z(X0, Vector3.RIGHT, M, H, m, top, b_top.call(M), b_top.call(H), base + rise_b)
	if i == 0:
		_ground_floor(o, m, s, b_top)
	return _done()

func _done() -> ArrayMesh:
	if flip:
		for mat: String in _b._data:
			var d: Array = _b._data[mat]
			var v: PackedVector3Array = d[0]
			var n: PackedVector3Array = d[1]
			var t: PackedFloat32Array = d[2]
			var idx: PackedInt32Array = d[5]
			for i in v.size():
				v[i].x = -v[i].x
				n[i].x = -n[i].x
				t[i * 4] = -t[i * 4]
				t[i * 4 + 3] = -t[i * 4 + 3]
			for i in range(0, idx.size(), 3):
				var k := idx[i]
				idx[i] = idx[i + 1]
				idx[i + 1] = k
			d[0] = v
			d[1] = n
			d[2] = t
			d[5] = idx
	return _b.build(_mats)

## Flats, lifts and the box with the electric meters around the landing of floor i.
func _doors(xl: float, xr: float, r: RandomNumberGenerator, i: int) -> void:
	for q: Array in [[xl, PI / 2, 0], [xr, -PI / 2, 1]]:
		var t := Transform3D(Basis(Vector3.UP, q[1]), Vector3(q[0], 0, FLAT_Z))
		if not _side_open(i, q[2]):
			_flat_door(t, r)
		else:                              # the door opens, _make adds it; the bell and the mat stay
			_b.box("plain", t * Vector3(0.62, 1.4, 0.02), Vector3(0.05, 0.08, 0.03), Color(0.85, 0.85, 0.82), t.basis)
			if r.randf() < 0.6:
				_b.box("plain", t * Vector3(0, 0.012, 0.4), Vector3(0.7, 0.02, 0.42), [Color(0.12, 0.12, 0.13), Color(0.25, 0.17, 0.1), Color(0.14, 0.2, 0.14)][r.randi() % 3], t.basis)
	var red := Color(0.3, 0.05, 0.05)
	if levels > 5:
		if _working():
			_lift_frame(Lift.X)
		else:
			_lift(0.1)
		_lift(1.6)
		if wings.x > 0.0:
			_flat_door(Transform3D(Basis.IDENTITY, Vector3(xl + 0.65, 0, BACK)), r)
	elif not _back_flats():
		_flat_door(Transform3D(Basis.IDENTITY, Vector3(-0.1, 0, BACK)), r)
		_flat_door(Transform3D(Basis.IDENTITY, Vector3(1.6, 0, BACK)), r)
	else:
		for x: float in [-0.1, 1.6]:
			_b.box("plain", Vector3(x + 0.62, 1.4, BACK + 0.02), Vector3(0.05, 0.08, 0.03), Color(0.85, 0.85, 0.82))
			if r.randf() < 0.6:
				_b.box("plain", Vector3(x, 0.012, BACK + 0.4), Vector3(0.7, 0.02, 0.42), [Color(0.12, 0.12, 0.13), Color(0.25, 0.17, 0.1), Color(0.14, 0.2, 0.14)][r.randi() % 3])
	if wings.y > 0.0:
		_b.box("paint", Vector3(xr - 0.6, 1.5, BACK + 0.03), Vector3(0.7, 0.95, 0.08), red)
		for k in 2:
			_b.box("paint", Vector3(xr - 0.775 + k * 0.35, 1.5, BACK + 0.075), Vector3(0.33, 0.9, 0.012), red * 1.25)
		_b.box("metal", Vector3(xr - 0.56, 1.5, BACK + 0.09), Vector3(0.02, 0.07, 0.02), Color(1.8, 1.8, 1.8))

## The last floor: a railing where the next flight would begin, and the ceiling above the flights.
func _top_floor(_o: float) -> void:
	var c: Dictionary = LOOKS[look]
	_flat("whitewash", X0, X1, H, FRONT, TALL, Vector3.DOWN, WHITE)
	_b.box("paint", Vector3((GAP.y + X1) / 2, 1.0, H + 0.04), Vector3(X1 - GAP.y, 0.055, 0.06), c["rail"])
	_b.box("paint", Vector3((GAP.y + X1) / 2, 0.1, H + 0.04), Vector3(X1 - GAP.y, 0.035, 0.03), c["bars"])
	for k in 9:
		_b.box("paint", Vector3(lerpf(GAP.y + 0.03, X1 - 0.05, k / 8.0), 0.5, H + 0.04), Vector3(0.03, 1.0, 0.012), c["bars"])

## The lane from the door, the walls under the first flight, mailboxes.
func _ground_floor(o: float, m: float, s: float, _b_top: Callable) -> void:
	var c: Dictionary = LOOKS[look]
	var kind: int = c["kind"]
	var base := 0.3 if kind == 2 else 0.12
	var y := -o                                    # the floor behind the door
	var mat := "terrazzo" if kind == 2 else "cement"
	var steps := H + (_low_run() if o > 0.0 else 0.0)
	_flat(mat, X0, GAP.x, steps, M, y, Vector3.UP, Color.WHITE)
	_flat(mat, X0, X1, M, FRONT, y, Vector3.UP, Color.WHITE)
	var low := THICK
	var top := _f[1] - o
	var b_under := func(z: float) -> float: return lerpf(m, top, (z - M) / (H - M)) - low
	# Left wall: at the door, along the lane, along the low steps.
	_wall_z(X0, Vector3.RIGHT, M, FRONT, y, y, m - THICK, m - THICK, base)
	_wall_z(X0, Vector3.RIGHT, steps, M, y, y, b_under.call(steps), b_under.call(M), base)
	if o > 0.0:
		_wall_z(X0, Vector3.RIGHT, H, steps, 0.0, y, b_under.call(H), b_under.call(steps), base + o / _count(o))
	# Right wall of the lane: it closes the space under the first flight.
	var line := func(z: float) -> float: return m * (z - s) / (M - s)
	_side(GAP.x, Vector3.LEFT, H, M, y, y, line.call(H) + m / _count(m), m + m / _count(m), "paint", c["wall"])
	_side(GAP.x - 0.012, Vector3.LEFT, steps, M, y, y, y + base, y + base, "paint", c["base"])
	_q("paint", [Vector3(GAP.x, 0, H), Vector3(GAP.y + 0.01, 0, H), Vector3(GAP.y + 0.01, line.call(H), H), Vector3(GAP.x, line.call(H), H)], Vector3.FORWARD, c["wall"])
	_q("paint", [Vector3(GAP.x, line.call(maxf(s, H)), maxf(s, H)), Vector3(GAP.y + 0.01, line.call(maxf(s, H)), maxf(s, H)), Vector3(GAP.y + 0.01, m, M), Vector3(GAP.x, m, M)], Vector3.UP, c["base"])
	if s < H:                                      # the part of the flight that stands in the hall
		_side(GAP.y, Vector3.LEFT, s, H, 0, 0, m / _count(m), line.call(H) + m / _count(m), "paint", c["wall"])
		_side(X1, Vector3.RIGHT, s, H, 0, 0, m / _count(m), line.call(H) + m / _count(m), "paint", c["wall"])
	# The place under the landing to the right of the door, with mailboxes.
	_wall_x(M, Vector3.BACK, GAP.x, X1, y, m - THICK, base)
	_wall_z(X1, Vector3.LEFT, M, FRONT, y, y, m - THICK, m - THICK, base)
	_wall_x(FRONT, Vector3.FORWARD, DOOR.x / 2, X1, y, m - THICK, base)
	_wall_x(FRONT, Vector3.FORWARD, X0, -DOOR.x / 2, y, m - THICK, base)
	_q("whitewash", [Vector3(-DOOR.x / 2, y + DOOR.y, FRONT), Vector3(DOOR.x / 2, y + DOOR.y, FRONT), Vector3(DOOR.x / 2, m - THICK, FRONT), Vector3(-DOOR.x / 2, m - THICK, FRONT)], Vector3.FORWARD, WHITE)
	var tin: Color = [Color(0.3, 0.42, 0.55), Color(0.62, 0.63, 0.62), Color(0.25, 0.4, 0.32)][look % 3]
	for k in 4:
		for j in 5:
			var at := Vector3(0.96 + k * 0.29, y + 0.75 + j * 0.23, M + 0.09)
			_b.box("paint", at, Vector3(0.275, 0.215, 0.16), tin * (0.94 + 0.06 * ((k + j) % 2)))
			_b.box("joint", at + Vector3(0, 0.06, 0.081), Vector3(0.18, 0.012, 0.004))
			_b.box("metal", at + Vector3(0, -0.03, 0.082), Vector3(0.018, 0.018, 0.008), Color(1.8, 1.8, 1.8))
	_b.box("shine", Vector3(0.0, m - THICK - 0.03, -1.05), Vector3(0.2, 0.05, 0.2))
	# A board with papers by the door.
	_b.box("wood", Vector3(X0 + 0.015, y + 1.45, -2.4), Vector3(0.02, 0.7, 0.9))
	for k in 4:
		_b.box("frame", Vector3(X0 + 0.028, y + 1.3 + (k / 2) * 0.32, -2.6 + (k % 2) * 0.4), Vector3(0.004, 0.27, 0.2), Color(1, 1, 0.97 - 0.1 * (k % 2)))

# --- Traces of life ------------------------------------------------------

## One picture of tex/stair_marks.png on a wall. `o`: its lower left corner, `u`: to the right along the wall, with the slope of a flight.
func _mark(cell: int, o: Vector3, u: Vector3, n: Vector3, w: float, h: float, mirrored := false, strength := 1.0, turned := false) -> void:
	_stick("marks", Rect2(cell % 4 / 4.0 + 0.002, cell / 4 / 4.0 + 0.002, 0.246, 0.246), cell % 4, o, u, Vector3.UP, n, w, h, mirrored, strength, turned)

## The same for tex/stair_words.png: 4 x 9 pictures, twice as wide as high.
func _word(cell: int, o: Vector3, u: Vector3, up: Vector3, n: Vector3, w: float, strength: float) -> void:
	_stick("words", Rect2(cell % 4 / 4.0 + 0.001, cell / 4 / 9.0 + 0.001, 0.248, 0.109), 4 + cell % 5, o, u, up, n, w, w / 2, false, strength, false)

func _stick(mat: String, part: Rect2, layer: int, o: Vector3, u: Vector3, high: Vector3, n: Vector3, w: float, h: float, mirrored: bool, strength: float, turned: bool) -> void:
	var a := o + n * (0.004 + 0.0004 * layer)
	var up := high * h
	# A little less than the cell, so that the next one does not shine through.
	_b.quad(mat, a, a + u * w, a + u * w + up, a + up, Color(1, 1, 1, strength), part)
	if mirrored != flip:                       # the whole mesh of a mirrored house is turned over later, the letters must stay readable
		var uv: PackedVector2Array = _b._data[mat][4]
		var k := uv.size() - 4
		for q: int in [0, 2]:
			var t := uv[k + q]
			uv[k + q] = uv[k + q + 1]
			uv[k + q + 1] = t
		_b._data[mat][4] = uv
	if turned:                                 # upside down
		var uv: PackedVector2Array = _b._data[mat][4]
		var k := uv.size() - 4
		for q: int in [0, 1]:
			var t := uv[k + q]
			uv[k + q] = uv[k + 3 - q]
			uv[k + 3 - q] = t
		_b._data[mat][4] = uv

## Scuffs from furniture, scratches, chips and sometimes a half erased writing between landing `i` and the next one.
func _marks_mesh(i: int) -> ArrayMesh:
	_b = MeshBuilder.new()
	var r := RandomNumberGenerator.new()
	r.seed = hash([number, i])
	var last := i == _f.size() - 1
	var xl := X0 - wings.x
	var xr := X1 + wings.y
	var up := _f[i + 1] - _f[i] if not last else 0.0
	var m := _m[i] - _f[i] if not last else 0.0
	# Pieces of walls: lower left corner for a person who looks at it, direction, length, rise, how often something hits it.
	var walls := [
		[Vector3(xl, 0, H), Vector3.FORWARD, 0.72, 0.0, 0.6], [Vector3(xl, 0, -6.05), Vector3.FORWARD, 0.6, 0.0, 0.5],
		[Vector3(xr, 0, BACK), Vector3.BACK, 0.62, 0.0, 0.5], [Vector3(xr, 0, -4.95), Vector3.BACK, 0.7, 0.0, 0.6],
	]
	if wings.x > 0.0:
		walls.append([Vector3(X0, 0, H), Vector3.LEFT, wings.x, 0.0, 0.8])
	if wings.y > 0.0:
		walls.append([Vector3(xr, 0, H), Vector3.LEFT, wings.y - 0.3, 0.0, 0.8])
	if levels > 5:
		walls.append([Vector3(0.8, 0, BACK), Vector3.RIGHT, 0.28, 0.0, 0.5])
	if not last:
		var s := maxf(_start(i), H)
		walls.append([Vector3(X1, m * (s - _start(i)) / (M - _start(i)), s), Vector3.BACK, M - s, m * (M - s) / (M - _start(i)), 2.2])
		walls.append([Vector3(X0, m, M), Vector3.FORWARD, M - H, up - m, 2.2])
		walls.append([Vector3(X0, m, FRONT), Vector3.FORWARD, FRONT - M, 0.0, 1.2])
		walls.append([Vector3(X1, m, M), Vector3.BACK, FRONT - M, 0.0, 1.2])
	if i == 0:
		var y := -_f[0]
		var steps := H + (_low_run() if _f[0] > 0.0 else 0.0)
		walls.append([Vector3(X0, y, -1.0), Vector3.FORWARD, -1.0 - steps - 0.9, 0.0, 1.6])
		walls.append([Vector3(GAP.x, y, steps), Vector3.BACK, M - steps, 0.0, 1.2])
		walls.append([Vector3(X1, y, M), Vector3.BACK, FRONT - M, 0.0, 1.4])
	var base := 0.32 if LOOKS[look]["kind"] == 2 else 0.14
	var wear := 1.0 if World.style == "soviet" else 0.2        # outside Russia the entrances are kept clean
	for q: Array in walls:
		var o: Vector3 = q[0]
		var u: Vector3 = q[1]
		var length: float = q[2]
		var slope: Vector3 = u + Vector3.UP * (q[3] / length)
		var n := u.cross(Vector3.UP)
		# A place on this wall: a picture w x h somewhere between the heights lo and hi above the floor or the steps.
		var place := func(cell: int, w: float, h: float, lo: float, hi: float, strength: float) -> void:
			w = minf(w, length)
			var from := o + slope * r.randf_range(0.0, length - w) + Vector3.UP * r.randf_range(lo, maxf(lo, hi - h))
			_mark(cell, from, slope, n, w, h, cell < 8 and r.randf() < 0.5, strength)
		var steep := 0.18 if q[3] > 0.0 else 0.0         # the steps stand above the line of the slope
		for k in _some(r, 0.9 * q[4] * wear):
			place.call(r.randi() % 2, r.randf_range(0.8, 1.7), r.randf_range(0.35, 0.6), base + steep + 0.1, 1.45, r.randf_range(0.45, 1.0))
		for k in _some(r, 0.7 * q[4] * wear):
			place.call(2 + r.randi() % 2, r.randf_range(0.6, 1.2), r.randf_range(0.5, 0.9), base + steep, 1.7, r.randf_range(0.5, 0.95))
		for k in _some(r, 0.8 * q[4] * wear):
			var size := r.randf_range(0.12, 0.34)
			place.call(4 + r.randi() % 3, size, size, base + steep, 1.4, 1.0)
		for k in _some(r, 0.45 * q[4] * wear):
			place.call(13, r.randf_range(0.7, 1.4), r.randf_range(0.6, 1.0), 0.6, 1.8, r.randf_range(0.5, 1.0))
		if dirty:
			# Names, love and the rest. The most of it is where people sit: by the windows and on the ground floor.
			for k in _some(r, 0.5 + length * (2.4 if i == 0 or q[4] == 1.2 else 1.6)):
				var w := minf(r.randf_range(0.35, 1.0), length)
				var lo := base + 0.45 + steep
				_word(r.randi() % WORDS, o + slope * r.randf_range(0.0, length - w) + Vector3.UP * r.randf_range(lo, maxf(lo, 2.05 - w / 2)), slope, Vector3.UP, n, w, r.randf_range(0.8, 1.0))
			# Small letters scratched with a key, at the height of a hand.
			if r.randf() < 0.15:
				var w := r.randf_range(0.12, 0.22)
				_word(SCRATCHED + r.randi() % 4, o + slope * r.randf_range(0.0, length - w) + Vector3.UP * r.randf_range(1.05 + steep, 1.45), slope, Vector3.UP, n, w, 1.0)
		elif length > 0.8 and r.randf() < (0.2 if i < 4 else 0.12) * wear:
			var w := r.randf_range(0.5, 0.8)
			place.call(8 + r.randi() % 5, w, w, 1.0 + steep, 2.0, r.randf_range(0.5, 0.9))
		if length > 0.6 and q[3] == 0.0 and r.randf() < (0.5 if i == 0 else 0.1):
			place.call(15, 0.2, 0.27, 1.35, 1.85, 0.95)
	# Paint falls off the corners first: here people turn with sofas.
	for q: Array in [[X0, wings.x, -1.0], [X1, wings.y, 1.0]]:
		if q[1] > 0.0:
			var x: float = q[0]
			# The wing of the landing and the side of the flight: [the end of the wall is on the right, corner, direction, side].
			for e: Array in [[x < 0.0, Vector3.LEFT, Vector3.FORWARD], [x > 0.0, Vector3.FORWARD if x < 0.0 else Vector3.BACK, Vector3.RIGHT if x < 0.0 else Vector3.LEFT]]:
				for k in _some(r, 0.8):
					var w := r.randf_range(0.12, 0.3)
					var h := w * r.randf_range(1.2, 2.2)
					# The left wing ends at the left side of its wall, the left flight at the right side; on the right it is the other way round.
					var o := Vector3(x, r.randf_range(base + 0.1, 1.5 - h), H)
					_mark(7, o if e[0] else o - e[1] * w, e[1], e[2], w, h, e[0], r.randf_range(0.8, 1.0), r.randf() < 0.5)
	if dirty:
		_dirt(i, xl, xr, up, m, r)
	if not last and r.randf() < 0.22 * wear:   # water came through the ceiling
		var under := (_m[i + 1] - _f[i] if i + 2 < _f.size() else up + TALL + THICK) - THICK
		var w := r.randf_range(0.6, 1.0)
		_mark(14, Vector3(X0, under - 0.7, FRONT), Vector3.FORWARD, Vector3.RIGHT, w, 0.7, false, 0.9)
	return _done()

const WORDS := 28                      # pictures with words, soot is after them
const SCRATCHED := 32

## Traces of lighters on the ceilings, and cans with cigarette ends.
func _dirt(i: int, xl: float, xr: float, up: float, m: float, r: RandomNumberGenerator) -> void:
	var last := i == _f.size() - 1
	var spots := []                            # ceilings: x, x, z, z, height
	spots.append([xl, xr, BACK, H, TALL if last else up - THICK])
	if not last and i + 2 < _f.size():
		spots.append([X0, X1, M, FRONT, _m[i + 1] - _f[i] - THICK])
	for q: Array in spots:
		for k in _some(r, 2.4):
			var w := r.randf_range(0.35, 0.8)
			var o := Vector3(r.randf_range(q[0] + 0.05, q[1] - w - 0.05), q[4], r.randf_range(q[2] + 0.05, q[3] - w / 2 - 0.05))
			_word(WORDS + r.randi() % 4, o, Vector3.RIGHT, Vector3.BACK, Vector3.DOWN, w, r.randf_range(0.65, 1.0))
	if r.randf() < 0.55:
		_can(Vector3(xl + 0.16, 0, H - 0.16), r)
	if not last:
		if r.randf() < 0.65:
			_can(Vector3(-0.08 if r.randf() < 0.5 else 1.48, m + 0.853, -0.3), r)
		if r.randf() < 0.45:
			_can(Vector3(X0 + 0.3, m, FRONT - 0.14), r)

## A tin can or a jar for coffee, full of ash. Not everybody hits it.
func _can(o: Vector3, r: RandomNumberGenerator) -> void:
	var wide := r.randf_range(0.036, 0.05)
	var high := r.randf_range(0.075, 0.12)
	var label: Color = [Color(0.55, 0.55, 0.54), Color(0.35, 0.16, 0.08), Color(0.5, 0.1, 0.08), Color(0.16, 0.3, 0.42), Color(0.6, 0.52, 0.2)][r.randi() % 5]
	for i in 10:
		var a := Vector3(cos(TAU * i / 10), 0, -sin(TAU * i / 10)) * wide
		var c := Vector3(cos(TAU * (i + 1) / 10), 0, -sin(TAU * (i + 1) / 10)) * wide
		for q: Array in [[0.0, 0.12, Color(0.6, 0.6, 0.58)], [0.12, 0.88, label], [0.88, 1.0, Color(0.6, 0.6, 0.58)]]:
			_b.quad("plain", o + a + Vector3.UP * high * q[0], o + c + Vector3.UP * high * q[0], o + c + Vector3.UP * high * q[1], o + a + Vector3.UP * high * q[1], q[2])
		_b.quad("plain", o + c + Vector3.UP * high * 0.7, o + a + Vector3.UP * high * 0.7, o + a + Vector3.UP * high, o + c + Vector3.UP * high, Color(0.3, 0.3, 0.29))
		_b.tri("plain", o + Vector3.UP * high * 0.8, o + a + Vector3.UP * high * 0.8, o + c + Vector3.UP * high * 0.8, Color(0.16, 0.155, 0.15))
	for i in r.randi_range(4, 9):
		var inside := i < 5
		var a := r.randf() * TAU
		var at := o + (Vector3(cos(a), 0, sin(a)) * wide * r.randf_range(0.1, 0.7) + Vector3.UP * high * 0.95 if inside else Vector3(cos(a), 0, sin(a)) * r.randf_range(0.06, 0.12) + Vector3.UP * 0.005)
		var turn := Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(0.5, 1.3) if inside else 0.0)
		_b.box("plain", at, Vector3(0.008, 0.008, 0.02), Color(0.85, 0.84, 0.8), turn)
		_b.box("plain", at + turn * Vector3(0, 0, 0.02), Vector3(0.008, 0.008, 0.022), Color(0.78, 0.48, 0.2), turn)

static func _some(r: RandomNumberGenerator, mean: float) -> int:
	return int(mean + r.randf())
