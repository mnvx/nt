class_name Tile
extends Node3D
## One 200 x 200 m piece of the city. `prepare` runs in a worker thread and only makes objects
## outside the scene. `World` then adds them to the scene little by little.

const SIZE := 200.0
const SUB := 401                       # height points per side, every 0.5 m
const TREE_NEAR := 60.0

static var _houses := {}               # ready meshes of long houses
static var _lock := Mutex.new()

var key := Vector2i.ZERO
var grid: PackedFloat32Array           # ground every 4 m, without curbs
var asphalt: PackedByteArray           # share of asphalt every 0.5 m
var extra: PackedByteArray             # ground behind retaining walls, 2 cm per step
var cut: PackedByteArray               # how deep a ravine is, 5 cm per step
var mask: PackedByteArray              # 0 is free grass
var lamps: Array[Light3D] = []
var parts: Array[Node] = []            # waiting for the scene
var info := {}
var _raw: PackedByteArray
var _base := 0
var _mats := {}
var _rng := RandomNumberGenerator.new()
var _shared := {}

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

# --- Making --------------------------------------------------------------

func prepare(k: Vector2i, mats: Dictionary, shared: Dictionary) -> bool:
	key = k
	position = origin(k)
	_mats = mats
	_shared = shared
	_rng.seed = hash(k)
	var f := Tile.open("res://data/tiles/%d_%d.near" % [k.x, k.y])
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
	_ground()
	_buildings()
	_street_things()
	_decks()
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
		var sections := maxi(1, roundi(length / 22.8))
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
		_solid(body, t.origin, Vector3(length, 120, depth), h["yaw"])
		for s in sections:
			var x := House.entrance_x(s, length, sections)
			_solid(body, t * Vector3(x, 0.2, depth / 2 + 1.3), Vector3(3.6, 0.5, 2.4), h["yaw"])
			_solid(body, t * Vector3(x, 0.05, depth / 2 + 2.7), Vector3(3.0, 0.3, 0.6), h["yaw"])
			_lamp_light(t * Vector3(x, 2.8, depth / 2 + 1.4), 7.0, 1.6)
	for d: Dictionary in info["buildings"]:
		_mesh(House.build_outline(_mats, d))
		for q: Array in d.get("solid", []):
			# The walls of a house with passages. The last number is where the wall starts above the ground.
			var a := Vector3(q[0], d["y"], -q[1])
			var u := Vector3(q[2], d["y"], -q[3]) - a
			var up := 60.0 + float(q[4]) if q[4] > 0 else 0.0
			_solid(body, a + u / 2 + u.normalized().cross(Vector3.DOWN) * 0.3 + Vector3.UP * up, Vector3(u.length(), 120, 0.6), atan2(-u.z, u.x))
		for q: Array in d.get("doors", []):
			var out := Vector3(q[2], 0, -q[3])
			var o := Vector3(q[0], d["y"], -q[1]) + Vector3.UP.cross(out) * 1.7 + out * 1.3
			_lamp_light(o + Vector3.UP * 2.7, 7.0, 1.6)
		for q: Array in d.get("passages", []):
			var mid := (Vector2(q[0][0], q[0][1]) + Vector2(q[2][0], q[2][1])) / 2
			_lamp_light(Vector3(mid.x, d["y"] + d["arch"][1] - 0.15, -mid.y), 9.0, 2.0)
		if d["style"] == "look":
			for q: Array in d["doors"]:
				var out := Vector3(q[2], 0, -q[3])
				_solid(body, Vector3(q[0], d["y"] + 0.05, -q[1]) + out * 1.1, Vector3(3.0, 0.5, 2.2), atan2(out.x, out.z))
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
				_solid(body, a + u / 2 + u.normalized().cross(Vector3.DOWN) * 0.3 + Vector3.UP * up, Vector3(u.length(), 120, 0.6), atan2(-u.z, u.x))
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
	if not b.is_empty():
		_mesh(b.build(_mats))
	parts.append(body)

func _decks() -> void:
	if info["decks"].is_empty():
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
			b.quad("ground_street", a, c, g, h)
			b.quad("plinth", a + down, h + down, g + down, c + down)
			for w: Array in [[c, g], [h, a]]:
				b.quad("plinth", w[0] + down, w[1] + down, w[1] + rail, w[0] + rail)
				b.quad("panel", w[1] - Vector3.UP * 0.05, w[0] - Vector3.UP * 0.05, w[0] + rail, w[1] + rail)
				faces.append_array([w[0] + down, w[1] + down, w[1] + rail, w[0] + down, w[1] + rail, w[0] + rail])
			faces.append_array([a, g, c, a, h, g])
			if i % 2 == 1:
				var mid := (a + c) / 2
				var ground := base_y(clampf(mid.x, 0, SIZE), clampf(SIZE + mid.z, 0, SIZE))
				if mid.y - ground > 3.5:
					b.box("plinth", Vector3(mid.x, (mid.y + ground) / 2 - 0.9, mid.z), Vector3(1.1, mid.y - ground, 1.1))
	_mesh(b.build(_mats))
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var body := StaticBody3D.new()
	body.add_child(cs)
	parts.append(body)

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
	for i in 26000:
		var x := _rng.randf() * SIZE
		var z := _rng.randf() * SIZE
		if mask[int(z * 2.0) * 400 + int(x * 2.0)] != 0:
			continue
		var k := Vector2i(int(x / 20), int(z / 20))
		if not cells.has(k):
			cells[k] = []
		cells[k].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.6, 1.25)), Vector3(x, height(x, z), z - SIZE)))
	for k: Vector2i in cells:
		_scatter(_shared["tuft"], cells[k], 34.0, false)
