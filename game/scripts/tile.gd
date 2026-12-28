class_name Tile
extends Node3D
## One 200 x 200 m piece of the city. `prepare` runs in a worker thread and only makes objects
## outside the scene. `World` then adds them to the scene little by little.

const SIZE := 200.0
const SUB := 401                       # height points per side, every 0.5 m
const TREE_NEAR := 60.0
enum Pave {ASPHALT, SOIL, GRAVEL, SLABS, SETT, RUTS}      # the numbers come from proto/world.py

static var _houses := {}               # ready meshes of long houses
static var _lock := Mutex.new()

var key := Vector2i.ZERO
var grid: PackedFloat32Array           # ground every 4 m, without curbs
var asphalt: PackedByteArray           # share of asphalt every 0.5 m
var extra: PackedByteArray             # ground behind retaining walls, 2 cm per step
var cut: PackedByteArray               # how deep a ravine is, 5 cm per step
var mask: PackedByteArray              # 0 is free grass
var pave: PackedByteArray              # what a road is made of every 0.5 m, see Pave
var joints: PackedVector3Array         # the ends of the joints between slabs
var near_joints := {}                  # Vector2i, 4 m squares -> numbers of joints
var lamps: Array[Light3D] = []
var parts: Array[Node] = []            # waiting for the scene
var info := {}
var _raw: PackedByteArray
var _base := 0
var _mats := {}
var _rng := RandomNumberGenerator.new()
var _shared := {}

## Another city begins: its materials are new.
static func forget() -> void:
	_houses.clear()

## Reads a file of proto/world.py. Returns [info, bytes, offset of the arrays].
static func open(path: String) -> Array:
	var f := FileAccess.get_file_as_bytes(path)
	if f.size() < 8:
		return []
	var b := f.slice(4).decompress(f.decode_u32(0), FileAccess.COMPRESSION_DEFLATE)
	var n := b.decode_u32(0)
	return [JSON.parse_string(b.slice(4, 4 + n).get_string_from_utf8()), b, 4 + n]

func _bytes(name: String) -> PackedByteArray:
	var a: Dictionary = info["arrays"]
	if not a.has(name):
		return PackedByteArray()
	return _raw.slice(_base + int(a[name][0]), _base + int(a[name][0]) + int(a[name][1]))

func _floats(name: String) -> PackedFloat32Array:
	return _bytes(name).to_float32_array()

static func origin(k: Vector2i) -> Vector3:
	return Vector3(k.x * SIZE, 0, -k.y * SIZE)

# --- Ground --------------------------------------------------------------

## x is east from the west side, z is south from the north side. Both in 0..200.
func base_y(x: float, z: float) -> float:
	var a := clampf(x / 4.0, 0.0, 49.999)
	var b := clampf(z / 4.0, 0.0, 49.999)
	var i := int(a)
	var k := int(b) * 51 + i
	a -= i
	return lerpf(lerpf(grid[k], grid[k + 1], a), lerpf(grid[k + 51], grid[k + 52], a), b - int(b))

func height(x: float, z: float) -> float:
	var y := base_y(x, z) + World.CURB
	var i := clampi(roundi(x * 2.0), 0, SUB - 1) + clampi(roundi(z * 2.0), 0, SUB - 1) * SUB
	if not asphalt.is_empty():
		y -= World.CURB * asphalt[i] / 255.0
	if not extra.is_empty():
		y += extra[i] * 0.02
	if not cut.is_empty():
		y -= cut[i] * 0.05
	return y

## What a wheel at this place of the world stands on. On a bridge it is always asphalt.
static func pave_at(p: Vector3) -> Pave:
	var t: Tile = World.tiles.get(World.key_of(p))
	if t == null or t.pave.is_empty() or absf(World.ground_y(p.x, p.z) - p.y) > 0.6:
		return Pave.ASPHALT
	var o := p - origin(t.key)
	return t.pave[clampi(roundi(o.x * 2.0), 0, SUB - 1) + clampi(roundi((o.z + SIZE) * 2.0), 0, SUB - 1) * SUB] as Pave

## The number of the joint between two slabs that lies on the way from `a` to `b`, or -1.
static func joint_between(a: Vector3, b: Vector3) -> int:
	var t: Tile = World.tiles.get(World.key_of(b))
	if t == null or t.joints.is_empty():
		return -1
	var o := origin(t.key)
	var p := Vector2(a.x - o.x, a.z - o.z)
	var q := Vector2(b.x - o.x, b.z - o.z)
	for i: int in t.near_joints.get(Vector2i(floori(q.x / 4.0), floori(q.y / 4.0)), PackedInt32Array()):
		if Geometry2D.segment_intersects_segment(p, q, Vector2(t.joints[i].x, t.joints[i].z), Vector2(t.joints[i + 1].x, t.joints[i + 1].z)) != null:
			return i
	return -1

# --- Making --------------------------------------------------------------

## Only the data about the ground, nothing is built.
func read(k: Vector2i) -> bool:
	key = k
	position = origin(k)
	_rng.seed = hash(k)
	var f := Tile.open(World.path("tiles/%d_%d.near" % [k.x, k.y]))
	if f.is_empty():
		return false
	info = f[0]
	_raw = f[1]
	_base = f[2]
	grid = _floats("grid")
	asphalt = _bytes("asphalt")
	extra = _bytes("extra")
	cut = _bytes("cut")
	mask = _bytes("mask")
	pave = _bytes("pave")
	return true

func prepare(k: Vector2i, mats: Dictionary, shared: Dictionary) -> bool:
	_mats = mats
	_shared = shared
	if not read(k):
		return false
	_ground()
	_buildings()
	_street_things()
	_decks()
	_rails()
	_cars()
	_plants()
	_raw = PackedByteArray()
	return true

func _mesh(mesh: Mesh, at := Transform3D.IDENTITY, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = at
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.append(mi)
	return mi

func _solid(body: StaticBody3D, center: Vector3, size: Vector3, yaw := 0.0) -> void:
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	c.shape = b
	c.position = center
	c.rotation.y = yaw
	body.add_child(c)

func _vectors(name: String) -> PackedVector3Array:
	return _bytes(name).to_vector3_array()

func _ground() -> void:
	for layer: String in info["layers"]:
		var v := _vectors(layer + "_v")
		var tangents := PackedFloat32Array()
		tangents.resize(v.size() * 4)
		tangents.fill(0.0)
		for i in v.size():
			tangents[i * 4] = 1.0
			tangents[i * 4 + 3] = 1.0
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = _vectors(layer + "_n")
		arr[Mesh.ARRAY_TANGENT] = tangents
		arr[Mesh.ARRAY_INDEX] = _bytes(layer + "_i").to_int32_array()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, _mats["ground_" + layer])
		_mesh(mesh, Transform3D.IDENTITY, false)
	# The height map has soft curbs, so wheels and feet climb them. Its scale is 0.5.
	var h := PackedFloat32Array()
	h.resize(SUB * SUB)
	var i := 0
	var flat := asphalt.is_empty()
	var plain := extra.is_empty()
	var whole := cut.is_empty()
	for z in SUB:
		var b := minf(z / 8.0, 49.999)
		var row := int(b) * 51
		b -= int(b)
		var left := 0.0
		var step := 0.0
		for x in SUB:
			if x % 8 == 0:
				var c := row + mini(x / 8, 49)
				left = lerpf(grid[c], grid[c + 51], b)
				step = (lerpf(grid[c + 1], grid[c + 52], b) - left) / 8.0
				if x == 400:
					left += step * 8.0
			var y := left + step * (x % 8) + World.CURB
			if not flat:
				y -= World.CURB * asphalt[i] / 255.0
			if not plain:
				y += extra[i] * 0.02
			if not whole:
				y -= cut[i] * 0.05
			h[i] = y * 2.0
			i += 1
	# 16 small bodies instead of one: the physics engine builds each one in the main thread.
	for cz in 4:
		for cx in 4:
			var piece := PackedFloat32Array()
			for z in 101:
				var at := (cz * 100 + z) * SUB + cx * 100
				piece.append_array(h.slice(at, at + 101))
			var shape := HeightMapShape3D.new()
			shape.map_width = 101
			shape.map_depth = 101
			shape.map_data = piece
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.scale = Vector3.ONE * 0.5
			cs.position = Vector3(cx * 50.0 + 25.0, 0, cz * 50.0 + 25.0 - SIZE)
			var body := StaticBody3D.new()
			body.add_child(cs)
			parts.append(body)

## The files count north from the south side, Z counts south: a point (x, n) is at (x, -n).
func _at(x: float, n: float) -> Vector3:
	return Vector3(x, height(x, SIZE - n), -n)

func _buildings() -> void:
	var body := StaticBody3D.new()
	for h: Dictionary in info["houses"]:
		var t := Transform3D(Basis(Vector3.UP, h["yaw"]), Vector3(h["x"], h["y"] + World.CURB, h["z"]))
		var length: float = h["length"]
		var depth: float = h["depth"]
		var sections := House.sections_of(h["kit"], length)
		var name := "%s %s %s %s" % [h["kit"], length, depth, h["levels"]]
		_lock.lock()
		var mesh: Mesh = _houses.get(name)
		_lock.unlock()
		if mesh == null:
			mesh = House.build_long(_mats, h["kit"], length, depth, int(h["levels"]), sections, int(h["id"]) % 1000)
			_lock.lock()
			_houses[name] = mesh
			_lock.unlock()
		_mesh(mesh, t)
		var doors: Array[Transform3D] = []
		for s in sections:
			var x := House.entrance_x(s, length, sections)
			doors.append(t * House.long_door(s, length, depth, sections))
			_porch(body, t * Transform3D(Basis.IDENTITY, Vector3(x, 0.49, depth / 2)), 3.6, 2.4)
			var st := _door(doors[s], int(h["id"]) * 8 + s, House.PLINTH - 0.49, 2.8, int(h["levels"]), 0.1)
			st.plan = House.flat_plan(h["kit"], length, depth, sections, s)
			_lamp_light(t * Vector3(x, 2.8, depth / 2 + 1.4), 7.0, 1.6)
		# Four walls. People can go in through the doors.
		var c := [Vector3(-length / 2, 0, depth / 2), Vector3(length / 2, 0, depth / 2), Vector3(length / 2, 0, -depth / 2), Vector3(-length / 2, 0, -depth / 2)]
		for i in 4:
			_wall_solid(body, t * c[i], t * c[(i + 1) % 4], 0.0, doors)
	var village := MeshBuilder.new()
	for d: Dictionary in info["buildings"]:
		if d.has("pitch"):
			House.add_village(village, d)
		else:
			_mesh(House.build_outline(_mats, d))
		var doors: Array[Transform3D] = []
		if d.get("look", "") not in ["brick", "shop"]:
			for i in d.get("doors", []).size():
				var q: Array = House.outline_door(d, i)
				var t: Transform3D = q[0]
				doors.append(t)
				_porch(body, t.translated_local(Vector3(-1.75, 0, 0)) if d["style"] == "series" else t, 7.5 if d["style"] == "series" else 3.0, 2.5 if d["style"] == "series" else 2.2)
				var st := _door(t, int(d["id"]) * 8 + i, q[1], d.get("level", 2.8), q[3], q[2], q[4], d["doors"][i].slice(4))
				if d["style"] in ["tower", "public", "classic"] and not st.shut_for_good:
					st.plan = House.outline_plan(d, t, st.flip)
		var home := House.home_plan(d)
		if home.is_empty():
			for q: Array in d.get("porch_doors", []):      # a door that stays shut: a bell at it
				var n := Vector3(q[2], 0, -q[3])
				var bell := Bell.new()
				bell.number = int(d["id"])
				bell.transform = Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), Vector3(q[0], float(d["y"]), -q[1]))
				parts.append(bell)
		if not home.is_empty():
			# A private house that opens: its door, and a gap in its solid walls there.
			var q: Array = d["porch_doors"][0]
			var n := Vector3(q[2], 0, -q[3])
			var door := Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), Vector3(q[0], float(d["y"]) + 0.4, -q[1]))
			var h := Home.new()
			h.setup(_mats, door, home, int(d["id"]))
			parts.append(h)
			doors.append(door)
		for q: Array in d.get("porches", []):
			# The steps of House._school_porch: a slab with a ramp under the steps.
			var a := Vector3(q[0], d["y"], -q[1])
			var e := Vector3(q[2], d["y"], -q[3])
			var n := (e - a).normalized().cross(Vector3.UP)
			var yaw := atan2(n.x, n.z)
			_solid(body, a.lerp(e, q[4]) + n * 2.0 + Vector3.UP * 0.1, Vector3(9.0, 1.4, 4.0), yaw)
			_solid(body, a.lerp(e, q[4]) + n * 4.7 - Vector3.UP * 0.15, Vector3(9.0, 1.4, 2.4), yaw)
			var ramp: CollisionShape3D = body.get_child(-1)
			ramp.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, 0.45)
		for q: Array in d.get("solid", []):
			# The walls of a house with passages. The last number is where the wall starts above the ground.
			var a := Vector3(q[0], d["y"], -q[1])
			var u := Vector3(q[2], d["y"], -q[3]) - a
			var up := 60.0 + float(q[4]) if q[4] > 0 else 0.0
			_wall_solid(body, a, a + u, up, doors)
		for q: Array in d.get("doors", []) if d["style"] == "series" else []:
			var out := Vector3(q[2], 0, -q[3])
			var o := Vector3(q[0], d["y"], -q[1]) + Vector3.UP.cross(out) * 1.7 + out * 1.3
			_lamp_light(o + Vector3.UP * 2.7, 7.0, 1.6)
		for q: Array in d.get("passages", []):
			var mid := (Vector2(q[0][0], q[0][1]) + Vector2(q[2][0], q[2][1])) / 2
			_lamp_light(Vector3(mid.x, d["y"] + d["arch"][1] - 0.15, -mid.y), 9.0, 2.0)
		if d["style"] == "look" and d["look"] == "shop":
			parts.append(Shop.make(_mats, d))
		if d.has("flat_top"):
			# People can stand on this roof: a flat surface, and walls that end there.
			var roof := PackedVector3Array()
			for q: Array in d["roof"]:
				roof.append(Vector3(q[0], d["flat_top"], -q[1]))
			var top := ConcavePolygonShape3D.new()
			top.backface_collision = true
			top.set_faces(roof)
			var cs := CollisionShape3D.new()
			cs.shape = top
			body.add_child(cs)
		for ring: Array in d["rings"] if not d.has("solid") and d.get("look") != "shop" else []:
			for i in ring.size():
				var c: Array = ring[(i + 1) % ring.size()]
				var a := Vector3(ring[i][0], d["y"], -ring[i][1])
				var u := Vector3(c[0], d["y"], -c[1]) - a
				# Thin walls just inside the outline.
				var up: float = d["flat_top"] - d["y"] - 60.0 if d.has("flat_top") else 0.0
				_wall_solid(body, a, a + u, up, doors)
	if not village.is_empty():
		_mesh(village.build(_mats))
	for m: Dictionary in info.get("monuments", []):
		Monument.make(self, body, m)
	for f: Dictionary in info["fences"]:
		_fence(f, body)
	if not info["blocks"].is_empty():
		var b := MeshBuilder.new()
		for q: Array in info["blocks"]:
			var k := _rng.randf_range(0.88, 1.0)
			var size := Vector3(q[4], q[5], q[6])
			b.box(q[7], Vector3(q[0], q[1], q[2]), size, Color(k, k, k), Basis(Vector3.UP, q[3]))
			_solid(body, Vector3(q[0], q[1], q[2]), size, q[3])
		_mesh(b.build(_mats))
	parts.append(body)

## Concrete slabs around the garages, metal bars around the schools: "tall" by a sports field, "low" and dark.
func _fence(f: Dictionary, body: StaticBody3D) -> void:
	var b := MeshBuilder.new()
	var line: Array = f["line"]
	var white: bool = f["kind"] == "white"
	var concrete: bool = white or f["kind"] == "wall"
	var tall: bool = f["kind"] == "tall"
	var high := 4.0 if tall else 1.6
	for i in line.size() - 1:
		var a := Vector2(line[i][0], line[i][1])
		var c := Vector2(line[i + 1][0], line[i + 1][1])
		var count := maxi(1, roundi(a.distance_to(c) / 3.0))
		var yaw := atan2(c.y - a.y, c.x - a.x)
		var turn := Basis(Vector3.UP, yaw)
		var w := a.distance_to(c) / count
		for k in count:
			var p := a.lerp(c, (k + 0.5) / count)
			var o := _at(p.x, p.y)
			if concrete:
				var tone := _rng.randf_range(0.85, 1.0)
				b.box("granite" if white else "panel", o + Vector3.UP * 1.0, Vector3(w - 0.04, 2.5, 0.12), Color(tone, tone, tone) * (0.86 if white else 1.0), turn)
				b.box("plinth", o + turn * Vector3(-w / 2, 1.0, 0), Vector3(0.2, 2.7, 0.22), Color.WHITE, turn)
			else:
				var paint: String = {"tall": "post", "low": "metal"}.get(f["kind"], "bars")
				var tone: Color = {"low": Color(0.4, 0.4, 0.4)}.get(f["kind"], Color.WHITE)
				var pole := 0.1 if tall else 0.07
				b.box(paint, o + turn * Vector3(-w / 2, high / 2, 0), Vector3(pole, high + 0.6, pole), tone, turn)
				for y: float in ([0.3, 2.05, 3.95] if tall else [0.3, 1.6]):
					b.box(paint, o + Vector3.UP * y, Vector3(w, 0.04, 0.03), tone, turn)
				for j in 14:
					b.post(paint, o + turn * Vector3(-w / 2 + w * (j + 0.5) / 14, 0.15, 0), high, 0.02, turn, tone)
			_solid(body, o + Vector3.UP * (high / 2 + 0.2), Vector3(w, high + 1.0, 0.2), yaw)
	_mesh(b.build(_mats), Transform3D.IDENTITY, concrete).visibility_range_end = 400.0 if concrete else 130.0

## A solid wall 120 m high along a side of a house, thin where it has doors: a staircase begins right behind them.
func _wall_solid(body: StaticBody3D, a: Vector3, c: Vector3, up: float, doors: Array[Transform3D]) -> void:
	var u := (c - a).normalized()
	var back := u.cross(Vector3.DOWN)
	var length := a.distance_to(c)
	var yaw := atan2(-u.z, u.x)
	var holes: Array[Vector2] = []             # along the wall, height
	for t in doors:
		var p := t.origin - a
		if t.basis.x.dot(u) > 0.99 and absf(p.dot(back)) < 0.6 and p.dot(u) > 0.0 and p.dot(u) < length:
			holes.append(Vector2(p.dot(u), p.y))
	holes.sort()
	var thick := 0.6 if holes.is_empty() else 0.35
	var x := 0.0
	for q: Vector2 in holes + ([Vector2(length + Stairs.DOOR.x / 2, 0)] as Array[Vector2]):
		var to := q.x - Stairs.DOOR.x / 2
		if to - x > 0.01:
			_solid(body, a + u * (x + to) / 2 + back * thick / 2 + Vector3.UP * up, Vector3(to - x, 120, thick), yaw)
		x = to + Stairs.DOOR.x
	for q in holes:
		_solid(body, a + u * q.x + back * thick / 2 + Vector3.UP * (q.y + Stairs.DOOR.y + 30), Vector3(Stairs.DOOR.x, 60, thick), yaw)
		_solid(body, a + u * q.x + back * thick / 2 + Vector3.UP * (q.y - 5), Vector3(Stairs.DOOR.x, 10, thick), yaw)

## The landing in front of a door is a hill, so that people can walk up from three sides.
func _porch(body: StaticBody3D, t: Transform3D, wide: float, deep: float) -> void:
	var points := PackedVector3Array()
	for q: Array in [[0.0, 0.0], [-1.5, 2.8]]:
		for x: float in [-wide / 2 - q[1], wide / 2 + q[1]]:
			for z: float in [0.0, deep + q[1]]:
				points.append(t * Vector3(x, q[0], z))
				points.append(t * Vector3(x, -2.5, z))
	var s := ConvexPolygonShape3D.new()
	s.points = points
	var c := CollisionShape3D.new()
	c.shape = s
	body.add_child(c)
	# No grass on it.
	for i in int(wide * 3) + 1:
		for k in int(deep * 3) + 2:
			var p := t * Vector3(-wide / 2 + i / 3.0, 0, k / 3.0)
			var x := int(p.x * 2.0)
			var z := int((p.z + SIZE) * 2.0)
			if x >= 0 and x < 400 and z >= 0 and z < 400:
				mask[z * 400 + x] = 1

## `room` is what proto/world.py found out: [mirrored, left wing, right wing]. Without it the staircase has all its size.
func _door(t: Transform3D, number: int, ground: float, level: float, levels: int, face: float, picture := "", room: Array = [0, 1, 1, 1]) -> Stairs:
	var s := Stairs.new()
	s.ground = ground
	s.level = level
	s.levels = levels
	s.face = face
	s.picture = picture
	if room.is_empty() or levels < 2:
		s.shut_for_good = true
	else:
		s.flip = room[0] > 0.5
		s.wings = Vector2(room[1], room[2]) * Stairs.WING
		s.lift = room.size() > 3 and room[3] > 0.5          # maps made before the lifts have three numbers
	s.setup(_mats, t, number)
	parts.append(s)
	return s

func _lamp_light(at: Vector3, reach: float, energy: float) -> void:
	var l := SpotLight3D.new()
	l.position = at
	l.rotation.x = -PI / 2
	l.spot_range = reach
	l.spot_angle = 68.0
	l.spot_attenuation = 0.8
	l.light_color = Color(1, 0.8, 0.55)
	l.light_energy = energy
	l.shadow_enabled = false
	l.light_cull_mask = ~Stairs.LAYER          # it has no shadow, so it would light the staircase through the wall
	l.distance_fade_enabled = true
	l.distance_fade_begin = 90.0
	l.distance_fade_length = 25.0
	l.visible = _shared["night"]
	parts.append(l)
	lamps.append(l)

func _street_things() -> void:
	var b := MeshBuilder.new()
	var c := _vectors("curbs")
	for i in range(0, c.size(), 2):
		var p := c[i]
		var q := c[i + 1]
		var d := (q - p).normalized()
		var out := Vector3(-d.z, 0, d.x).normalized() * 0.16
		var top := Vector3.UP * (World.CURB + 0.012)
		var low := Vector3.DOWN * 0.1
		var k := _rng.randf_range(0.85, 1.0)
		var col := Color(k, k, k)
		b.quad("curb", q + low, p + low, p + top, q + top, col)
		b.quad("curb", p + top, p + top + out, q + top + out, q + top, col)
	# Roads of soil and gravel are cut into the ground, their sides are slopes of earth.
	var e := _vectors("banks")
	for i in range(0, e.size(), 2):
		var in_ := (e[i + 1] - e[i]).normalized().cross(Vector3.UP) * -0.4
		var top := Vector3.UP * (World.CURB + 0.02)
		var low := Vector3.UP * 0.012
		b.quad("ground_dirt", e[i + 1] + in_ + low, e[i] + in_ + low, e[i] + top, e[i + 1] + top)
	joints = _vectors("joints")
	for i in range(0, joints.size(), 2):
		var side := (joints[i + 1] - joints[i]).normalized().cross(Vector3.UP) * 0.028
		var n := maxi(ceili(joints[i].distance_to(joints[i + 1])), 1)
		var a := joints[i]
		for k in n:                      # in short pieces, so that it lies on the ground
			var z := joints[i].lerp(joints[i + 1], (k + 1.0) / n)
			z.y = base_y(z.x, z.z + SIZE)
			a.y = base_y(a.x, a.z + SIZE)
			var up := Vector3.UP * 0.02
			b.quad("joint", a - side + up, a + side + up, z + side + up, z - side + up)
			a = z
		for k in 9:
			var p := joints[i].lerp(joints[i + 1], k / 8.0)
			var c4 := Vector2i(floori(p.x / 4.0), floori(p.z / 4.0))
			if not near_joints.has(c4):
				near_joints[c4] = PackedInt32Array()
			if not near_joints[c4].has(i):
				near_joints[c4].append(i)
	var cracks := _vectors("cracks")
	for i in range(0, cracks.size(), 2):
		var a := cracks[i]
		var z := cracks[i + 1]
		a.y = base_y(a.x, a.z + SIZE) + 0.021
		z.y = base_y(z.x, z.z + SIZE) + 0.021
		var side := (z - a).normalized().cross(Vector3.UP) * 0.011
		b.quad("joint", a - side, a + side, z + side, z - side)
	var d := _vectors("dashes")
	for i in range(0, d.size(), 2):
		var up := Vector3.UP * 0.045
		var side := (d[i + 1] - d[i]).normalized().cross(Vector3.UP) * 0.06
		b.quad("marking", d[i] - side + up, d[i] + side + up, d[i + 1] + side + up, d[i + 1] - side + up)
	if not b.is_empty():
		_mesh(b.build(_mats), Transform3D.IDENTITY, false)
	b = MeshBuilder.new()
	var body := StaticBody3D.new()
	var s := _floats("lamps")
	for i in range(0, s.size(), 5):
		var o := Vector3(s[i], s[i + 1], s[i + 2])
		var turn := Basis(Vector3.UP, s[i + 3])
		var h := s[i + 4]
		b.tube("post", o + Vector3.DOWN * 0.3, o + Vector3.UP * 1.3, 0.1, 0.1, 8)
		b.tube("post", o + Vector3.UP * 1.3, o + Vector3.UP * (h + 0.1), 0.075, 0.045, 8)
		b.box("post", o + turn * Vector3(0, h + 0.08, 0.8), Vector3(0.07, 0.07, 1.8), Color.WHITE, turn * Basis(Vector3.RIGHT, -0.12))
		b.box("metal", o + turn * Vector3(0, h + 0.2, 1.8), Vector3(0.3, 0.12, 0.75), Color(1.3, 1.3, 1.3), turn)
		b.box("lamp", o + turn * Vector3(0, h + 0.13, 1.8), Vector3(0.22, 0.03, 0.6), Color.WHITE, turn)
		_lamp_light(o + turn * Vector3(0, h + 0.05, 1.8), h * 2.6, 5.5)
		_solid(body, o + Vector3.UP * 2, Vector3(0.2, 4, 0.2))
	_signals(b, body)
	_stops(b, body)
	if not b.is_empty():
		_mesh(b.build(_mats))
	parts.append(body)

## Posts of traffic lights. The lenses are switched by signal.gdshader.
func _signals(b: MeshBuilder, body: StaticBody3D) -> void:
	var s := _floats("signals")
	for i in range(0, s.size(), 9):
		var o := Vector3(s[i], s[i + 1], s[i + 2])
		var turn := Basis(Vector3.UP, s[i + 3])                # looks at the cars that come
		var arm := s[i + 5]
		var man := s[i + 6]
		var clock := Color(0, s[i + 7], s[i + 8] / 255.0)
		var high := 6.0 if arm > 0.0 else 3.5
		b.tube("post", o + Vector3.DOWN * 0.3, o + Vector3.UP * high, 0.085 if arm > 0.0 else 0.06, 0.06, 8)
		if s[i + 4] > 0.5:
			_signal_head(b, o + turn * Vector3(0, 2.95, 0.18), turn, 3, 0, 0.3, clock)
			if arm > 0.0:
				# The post is to the right of the road, the cars see the arm go to the left of it.
				var to := Vector3(-arm, 5.9, 0)
				b.tube("post", o + Vector3.UP * 5.7, o + turn * to, 0.05, 0.035, 6)
				_signal_head(b, o + turn * (to + Vector3(0.1, -0.25, 0.14)), turn, 3, 0, 0.3, clock)
		if man != 0.0:
			_signal_head(b, o + turn * Vector3(-0.18 * man, 2.35 if s[i + 4] < 0.5 else 2.15, 0), turn * Basis(Vector3.UP, -PI / 2 * man), 2, 3, 0.25, clock)
		_solid(body, o + Vector3.UP * 1.7, Vector3(0.16, 3.4, 0.16))

## A black box with lenses, one under another. `first` is the number of the upper lens in the shader.
func _signal_head(b: MeshBuilder, at: Vector3, turn: Basis, count: int, first: int, step: float, clock: Color) -> void:
	var w := step * 1.12
	b.box("signal_box", at, Vector3(w, step * count + 0.06, 0.16), Color.WHITE, turn)
	for k in count:
		var c := at + turn * Vector3(0, step * ((count - 1) / 2.0 - k), 0.085)
		var x := turn.x * step * 0.42
		var y := Vector3.UP * step * 0.42
		b.quad("signal", c - x - y, c + x - y, c + x + y, c - x + y, Color((first + k) / 8.0, clock.g, clock.b), Rect2(0, 0, 1, 1))
		# A visor above the lens.
		var z := turn.z * step * 0.55
		var l := c - x * 1.12 + y * 0.35
		var r := c + x * 1.12 + y * 0.35
		var tl := c - x * 0.75 + y * 1.12
		var tr := c + x * 0.75 + y * 1.12
		for q: Array in [[tl, tr], [l, tl], [tr, r]]:
			b.quad("signal_box", q[0], q[1], q[1] + z, q[0] + z)
			b.quad("signal_box", q[1], q[0], q[0] + z, q[1] + z)

## Words that are made only when the tile is already in the game: a label can not be made in another thread.
class Words extends Node3D:
	var text := ""
	var wide := 1.0                   # m, the letters get smaller if the text does not fit
	var high := 0.2
	var color := Color.WHITE

	func _ready() -> void:
		var l := Label3D.new()
		l.text = text
		l.font_size = 48
		l.outline_size = 0
		l.modulate = color
		l.shaded = true
		l.double_sided = false
		var size := ThemeDB.fallback_font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 48)
		l.pixel_size = minf(wide / maxf(size.x, 1.0), high / maxf(size.y, 1.0))
		l.visibility_range_end = 60.0
		add_child(l)

func _words(text: String, at: Vector3, turn: Basis, wide: float, high: float, color: Color) -> void:
	if text == "":
		return
	var w := Words.new()
	w.text = text
	w.wide = wide
	w.high = high
	w.color = color
	w.transform = Transform3D(turn, at)
	parts.append(w)

## Bus and tram stops: a sign with the routes and, where the map has it, a shelter. The local Z looks at the road.
func _stops(b: MeshBuilder, body: StaticBody3D) -> void:
	for d: Dictionary in info.get("stops", []):         # a map built before the stops has none
		var o := Vector3(d["at"][0], d["at"][1], d["at"][2])
		var yaw: float = d["yaw"]
		var turn := Basis(Vector3.UP, yaw)
		var p := func(x: float, y: float, z: float) -> Vector3: return o + turn * Vector3(x, y, z)
		var name_: String = d["name"]
		# The sign stands across the road, the same on both sides.
		var s := Vector3(d["sign"][0], d["sign"][1], d["sign"][2])
		b.tube("post", s + Vector3.DOWN * 0.3, s + Vector3.UP * 3.05, 0.035, 0.035, 6)
		_solid(body, s + Vector3.UP * 1.5, Vector3(0.1, 3.0, 0.1))
		var refs := ", ".join(d["refs"])
		for k: float in [-1.0, 1.0]:
			var face := turn * Basis(Vector3.UP, k * PI / 2)
			var c := s + face.z * 0.05
			var x := face.x * 0.3
			b.quad("stop", c - x + Vector3.UP * 2.1, c + x + Vector3.UP * 2.1, c + x + Vector3.UP * 3.0, c - x + Vector3.UP * 3.0, Color.WHITE, Rect2(0.25 if d["tram"] else 0.0, 0, 0.25, 0.75))
			b.quad("plain", c - x + Vector3.UP * 1.62, c + x + Vector3.UP * 1.62, c + x + Vector3.UP * 2.06, c - x + Vector3.UP * 2.06, Color(0.8, 0.8, 0.78))
			_words(name_, c + face.z * 0.006 + Vector3.UP * 1.96, face, 0.54, 0.11, Color(0.04, 0.05, 0.08))
			_words(refs, c + face.z * 0.006 + Vector3.UP * 1.76, face, 0.5, 0.2, Color(0.03, 0.12, 0.45))
		var ahead: float = d["ahead"]
		if not d["roof"]:
			if d["bench"]:
				_bench(b, body, p.call(ahead * -0.3, 0, -0.35), turn, 1.4)
			continue
		var town := World.city == "chekhov"
		var steel := "plain" if town else "metal"
		var paint := Color(0.07, 0.17, 0.36) if town else Color(0.6, 0.62, 0.64)
		for x: float in [-2.0, 2.0]:
			for z: float in [-0.68, 0.62]:
				b.box(steel, p.call(x, 1.1, z), Vector3(0.07, 2.9, 0.07), paint, turn)
		b.box(steel, p.call(0, 2.56, 0.02), Vector3(4.5, 0.1, 1.85), paint, turn)
		b.box("frame", p.call(0, 2.5, 0.02), Vector3(4.3, 0.03, 1.65), Color(0.75, 0.75, 0.75), turn)
		# The board with the name along the edge of the roof.
		b.box("plain", p.call(0, 2.72, 0.93), Vector3(3.6, 0.34, 0.05), Color(0.02, 0.09, 0.33), turn)
		_words(name_ if name_ != "" else "Остановка" if World.style == "soviet" else "Bus stop", p.call(0, 2.72, 0.962), turn, 3.3, 0.25, Color(0.95, 0.95, 0.95))
		var walls := [[Vector3(-2, 0, -0.68), Vector3(2, 0, -0.68)], [Vector3(-2, 0, 0.3), Vector3(-2, 0, -0.68)], [Vector3(2, 0, -0.68), Vector3(2, 0, 0.3)]]
		for i in walls.size():
			var e: Vector3 = o + turn * walls[i][0]
			var f: Vector3 = o + turn * walls[i][1]
			var side := (f - e).normalized().cross(Vector3.UP) * 0.02
			if town:
				b.quad("ribbed", e - side + Vector3.UP * 0.12, f - side + Vector3.UP * 0.12, f - side + Vector3.UP * 2.45, e - side + Vector3.UP * 2.45, Color(0.5, 0.6, 0.75))
				b.quad("ribbed", f + side + Vector3.UP * 0.12, e + side + Vector3.UP * 0.12, e + side + Vector3.UP * 2.45, f + side + Vector3.UP * 2.45, Color(0.3, 0.42, 0.62))
			else:
				b.quad("clear", e + Vector3.UP * 0.2, f + Vector3.UP * 0.2, f + Vector3.UP * 2.35, e + Vector3.UP * 2.35)
				for h: float in [0.17, 2.38]:
					b.box(steel, (e + f) / 2 + Vector3.UP * h, Vector3(e.distance_to(f), 0.06, 0.05), paint, turn * Basis(Vector3.UP, 0.0 if i == 0 else PI / 2))
			_solid(body, (e + f) / 2 + Vector3.UP * 1.25, Vector3(e.distance_to(f), 2.5, 0.08), yaw + (0.0 if i == 0 else PI / 2))
		_solid(body, p.call(0, 2.6, 0), Vector3(4.5, 0.2, 1.85), yaw)
		_bench(b, body, p.call(-0.35, 0, -0.38), turn, 2.4)
		# A map of the routes on the back wall, a poster at the end away from the bus that comes, a bin.
		var m: Vector3 = p.call(1.45, 1.55, -0.64)
		var q := turn.x * 0.33
		b.quad("stop", m - q - Vector3.UP * 0.44, m + q - Vector3.UP * 0.44, m + q + Vector3.UP * 0.44, m - q + Vector3.UP * 0.44, Color.WHITE, Rect2(0.5, 0, 0.25, 0.75))
		if not town:
			for k: float in [-1.0, 1.0]:
				var c: Vector3 = p.call(ahead * -2.0 + k * 0.07, 1.3, -0.19)
				var z := turn.z * -0.45 * k
				b.quad("stop", c - z - Vector3.UP * 0.8, c + z - Vector3.UP * 0.8, c + z + Vector3.UP * 0.8, c - z + Vector3.UP * 0.8, Color.WHITE, Rect2(0.75, 0, 0.25, 1))
			b.box(steel, p.call(ahead * -2.0, 1.3, -0.19), Vector3(0.12, 1.72, 1.0), paint * 0.6, turn)
			b.box("lamp", p.call(0, 2.475, 0.1), Vector3(2.4, 0.03, 0.08), Color.WHITE, turn)
			_lamp_light(p.call(0, 2.45, 0.15), 4.5, 1.6)
		var bin: Vector3 = p.call(ahead * 2.55, 0, 0.35)
		b.tube("dark", bin, bin + Vector3.UP * 0.75, 0.17, 0.2, 10)
		b.tube("dark", bin + Vector3.UP * 0.6, bin + Vector3.UP * 0.601, 0.0, 0.19, 10)
		_solid(body, bin + Vector3.UP * 0.37, Vector3(0.34, 0.75, 0.34))

func _bench(b: MeshBuilder, body: StaticBody3D, at: Vector3, turn: Basis, long: float) -> void:
	for z: float in [-0.13, 0.0, 0.13]:
		b.box("wood", at + turn * Vector3(0, 0.45, z), Vector3(long, 0.04, 0.11), Color.WHITE, turn)
	for x: float in [-0.4, 0.4]:
		b.box("dark", at + turn * Vector3(x * long, 0.21, 0), Vector3(0.06, 0.44, 0.34), Color.WHITE, turn)
	_solid(body, at + Vector3.UP * 0.235, Vector3(long, 0.47, 0.38), turn.get_euler().y)

func _decks() -> void:
	var holds := _floats("holds")
	var slabs := _floats("slabs")
	if info["decks"].is_empty() and holds.is_empty() and slabs.is_empty():
		return
	var b := MeshBuilder.new()
	var faces := PackedVector3Array()
	for d: Dictionary in info["decks"]:
		var p: Array = d["pts"]
		var hw: float = d["hw"]
		for i in p.size() - 1:
			var e := []
			for q: Array in [p[i], p[i + 1]]:
				var side := Vector3(q[4], 0, q[3]) * hw      # right of the direction of travel
				var o := Vector3(q[0], q[1], q[2])
				e.append([o - side, o + side])
			var a: Vector3 = e[0][0]
			var c: Vector3 = e[0][1]
			var g: Vector3 = e[1][1]
			var h: Vector3 = e[1][0]
			var down := Vector3.DOWN * 0.9
			var rail := Vector3.UP * 0.85
			b.quad("ground_ballast" if d.has("rail") else "ground_street", a, c, g, h)
			b.quad("plinth", a + down, h + down, g + down, c + down)
			for w: Array in [[c, g], [h, a]] if not d.has("bare") and not d.has("walls") else []:
				b.quad("plinth", w[0] + down, w[1] + down, w[1] + rail, w[0] + rail)
				b.quad("panel", w[1] - Vector3.UP * 0.05, w[0] - Vector3.UP * 0.05, w[0] + rail, w[1] + rail)
				faces.append_array([w[0] + down, w[1] + down, w[1] + rail, w[0] + down, w[1] + rail, w[0] + rail])
			faces.append_array([a, g, c, a, h, g])
			if i % 2 == 1 and not d.has("piers"):
				var mid := (a + c) / 2
				var ground := base_y(clampf(mid.x, 0, SIZE), clampf(SIZE + mid.z, 0, SIZE))
				if mid.y - ground > 3.5:
					b.box("plinth", Vector3(mid.x, (mid.y + ground) / 2 - 0.9, mid.z), Vector3(1.1, mid.y - ground, 1.1))
		for line: Array in d.get("walls", []):
			# On the right of the traffic when the line goes with it. Open where another road joins.
			for i in line.size() - 1:
				var e := Vector3(line[i][0], line[i][1], line[i][2])
				var f := Vector3(line[i + 1][0], line[i + 1][1], line[i + 1][2])
				var down := Vector3.DOWN * 0.9
				var rail := Vector3.UP * 0.85
				b.quad("plinth", e + down, f + down, f + rail, e + rail)
				b.quad("panel", f - Vector3.UP * 0.05, e - Vector3.UP * 0.05, e + rail, f + rail)
				faces.append_array([e + down, f + down, f + rail, e + down, f + rail, e + rail])
		for t: Array in d.get("patch", []):          # asphalt between bridges that split
			var k := Vector3(t[0][0], t[0][1], t[0][2])
			var m := Vector3(t[1][0], t[1][1], t[1][2])
			var n := Vector3(t[2][0], t[2][1], t[2][2])
			b.quad("ground_street", k, m, n, n)
			b.quad("plinth", k + Vector3.DOWN * 0.9, n + Vector3.DOWN * 0.9, m + Vector3.DOWN * 0.9, m + Vector3.DOWN * 0.9)
			faces.append_array([k, n, m])
		for q: Array in d.get("piers", []):
			b.box("plinth", Vector3(q[0], (q[1] + q[3]) / 2 - 0.9, q[2]), Vector3(1.1, q[1] - q[3], 1.1))
	# Pylons, cables, trusses and arches: what it is made of and four corners.
	for i in range(0, holds.size(), 13):
		var q: Array[Vector3] = []
		for k in 4:
			q.append(Vector3(holds[i + 1 + k * 3], holds[i + 2 + k * 3], holds[i + 3 + k * 3]))
		var kind := int(holds[i])
		b.quad(["panel_light", "steel", "frame"][kind], q[0], q[1], q[2], q[3])
		if kind == 0:
			faces.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])
	# The deck between the roads of a bridge.
	for i in range(0, slabs.size(), 9):
		var k := Vector3(slabs[i], slabs[i + 1], slabs[i + 2])
		var m := Vector3(slabs[i + 3], slabs[i + 4], slabs[i + 5])
		var n := Vector3(slabs[i + 6], slabs[i + 7], slabs[i + 8])
		var down := Vector3.DOWN * 1.0
		b.tri("panel", k, m, n)
		b.tri("plinth", k + down, n + down, m + down)
		faces.append_array([k, n, m])
	_mesh(b.build(_mats))
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var body := StaticBody3D.new()
	body.add_child(cs)
	parts.append(body)

## Two rails, sleepers and the plates of crossings. How the wheels feel them is in the array "extra".
func _rails() -> void:
	var s := _floats("rails")
	if not s.is_empty():
		var b := MeshBuilder.new()
		for i in range(0, s.size(), 11):
			var a := Vector3(s[i], s[i + 1], s[i + 2])
			var e := Vector3(s[i + 3], s[i + 4], s[i + 5])
			var ra := Vector3(-s[i + 7], 0, s[i + 6])          # to the right of the track
			var re := Vector3(-s[i + 9], 0, s[i + 8])
			var kind := int(s[i + 10])
			var deep := Vector3.DOWN * (0.17 if kind in [0, 2] else 0.06)
			for x: float in [-0.76, 0.76]:
				var al := a + ra * (x - 0.037)
				var ar := a + ra * (x + 0.037)
				var el := e + re * (x - 0.037)
				var er := e + re * (x + 0.037)
				b.quad("rail", al, ar, er, el)
				b.quad("rust", ar + deep, er + deep, er, ar)
				b.quad("rust", el + deep, al + deep, al, el)
			if kind == 1 or kind == 2:
				# Between the rails and beside them, a little lower than the rails. The outer plates go down to the ground.
				var mat := "plinth" if kind == 1 else "planks"
				var low := Vector3.DOWN * 0.012
				var out := 2.0 if kind == 1 else 2.5
				var down := Vector3.DOWN * (0.045 if kind == 1 else 0.29)
				var parts_ := maxi(1, roundi(a.distance_to(e) / 1.0))
				for k in parts_:
					var p := a.lerp(e, float(k) / parts_) + low
					var q := a.lerp(e, (k + 0.97) / parts_) + low
					var rp := ra.lerp(re, float(k) / parts_)
					var rq := ra.lerp(re, float(k + 1) / parts_)
					var tint := Color.WHITE * _rng_tint(k + i)
					b.quad(mat, p - rp * 0.68, p + rp * 0.68, q + rq * 0.68, q - rq * 0.68, tint)
					b.quad(mat, p + rp * 0.82, p + rp * out + down, q + rq * out + down, q + rq * 0.82, tint)
					b.quad(mat, p - rp * out + down, p - rp * 0.82, q - rq * 0.82, q - rq * out + down, tint)
		_mesh(b.build(_mats), Transform3D.IDENTITY, false)
	s = _floats("sleepers")
	var groups := {}
	for i in range(0, s.size(), 7):
		var z := Vector3(s[i + 3], s[i + 4], s[i + 5]).normalized()
		var x := Vector3.UP.cross(z).normalized()
		var g := Vector3i(int(s[i] / 67.0), int(s[i + 2] / 67.0), int(s[i + 6]))
		if not groups.has(g):
			groups[g] = []
		groups[g].append(Transform3D(Basis(x, z.cross(x), z), Vector3(s[i], s[i + 1], s[i + 2])))
	for g: Vector3i in groups:
		var b := MeshBuilder.new()
		b.box("sleeper" if g.z == 1 else "plinth", Vector3(0, -0.08, 0), Vector3(2.7, 0.16, 0.26), Color.WHITE if g.z == 1 else Color(1.25, 1.22, 1.16))
		_scatter(b.build(_mats), groups[g], 170.0, false)

static func _rng_tint(i: int) -> float:
	return 0.82 + 0.18 * fposmod(sin(i * 12.9898) * 43758.5453, 1.0)

func _scatter(mesh: Mesh, list: Array, reach := 0.0, shadow := true, from := 0.0) -> void:
	if list.is_empty():
		return
	var center := Vector3.ZERO
	for t: Transform3D in list:
		center += t.origin / list.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = list.size()
	for i in list.size():
		mm.set_instance_transform(i, Transform3D(list[i].basis, list[i].origin - center))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.position = center
	if reach > 0:
		node.visibility_range_end = reach
		node.visibility_range_end_margin = 6.0
	if from > 0:
		node.visibility_range_begin = from
		node.visibility_range_begin_margin = 6.0
	if not shadow:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.append(node)

func _cars() -> void:
	var s := _floats("cars")
	var ground := _floats("car_y")
	if s.is_empty():
		return
	var body := StaticBody3D.new()
	var kinds: Array = _shared["cars"]
	var cover_at: Transform3D = _shared["cover_at"]
	var groups := {}
	for i in range(0, s.size(), 3):
		var turn := Basis(Vector3.UP, s[i + 2])
		var o := Vector3(s[i], 0, s[i + 1])
		# The car follows the slope under its wheels.
		var v: Array[Vector3] = []
		for w: Vector3 in [Vector3(0, 0, 1.35), Vector3(0, 0, -1.35), Vector3(0.8, 0, 0), Vector3(-0.8, 0, 0)]:
			var q := o + turn * w
			v.append(Vector3(q.x, ground[i / 3 * 4 + v.size()], q.z))
		var ahead := (v[0] - v[1]).normalized()
		var up := ahead.cross(v[2] - v[3]).normalized()
		o.y = (v[0].y + v[1].y) / 2
		var t := Transform3D(Basis(up.cross(ahead), up, ahead), o)
		var cover := _rng.randf() < 0.04
		var kind := kinds.size() - 1 if cover else _rng.randi() % (kinds.size() - 1)
		var k := Vector3i(kind, int(o.x / 100), int(-o.z / 100))
		if not groups.has(k):
			groups[k] = []
		groups[k].append(t * cover_at if cover else t)
		var c := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.8, 1.4, 4.4)
		c.shape = b
		c.transform = t.translated_local(Vector3.UP * 0.75)
		body.add_child(c)
	for k: Vector3i in groups:
		_scatter(kinds[k.x], groups[k], 260.0)
	parts.append(body)

func _plants() -> void:
	var trees := _vectors("trees")
	var near: Array = _shared["trees"]
	var far: Array = _shared["trees_far"]
	var body := StaticBody3D.new()
	var lists := {}
	var trunk := CylinderShape3D.new()
	trunk.radius = 0.18
	trunk.height = 3.0
	for o in trees:
		var k := Vector3i(_rng.randi() % near.size(), int(o.x / 40), int(-o.z / 40))
		if not lists.has(k):
			lists[k] = []
		lists[k].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.2)), o))
		var c := CollisionShape3D.new()
		c.shape = trunk
		c.position = o + Vector3.UP * 1.5
		body.add_child(c)
	for k: Vector3i in lists:
		_scatter(near[k.x], lists[k], TREE_NEAR)
		_scatter(far[k.x], lists[k], 0.0, true, TREE_NEAR)
	parts.append(body)
	# Grass tufts, only on free ground and only close to the camera.
	var cells := {}
	for i in 26000 if World.style != "desert" else 1500:
		var x := _rng.randf() * SIZE
		var z := _rng.randf() * SIZE
		if mask[mini(int(z * 2.0), 399) * 400 + mini(int(x * 2.0), 399)] != 0:
			continue
		var k := Vector2i(int(x / 20), int(z / 20))
		if not cells.has(k):
			cells[k] = []
		cells[k].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.6, 1.25)), Vector3(x, height(x, z), z - SIZE)))
	for k: Vector2i in cells:
		_scatter(_shared["tuft"], cells[k], 34.0, false)
