class_name Shop
extends Node3D
## The inside of the shop at Vilisa Latsisa 44 and its sliding doors. A worker thread makes it with its tile.
## Local axes: X goes right along the street wall, Z looks out to the street, Y is up from the floor.

const DOOR := Vector2(13.6, 15.8)      # the doors along the street wall
const WIDE := 17.6
const LONG := 38.9                     # the whole building
const HALL := 30.0                     # the part for people
const TALL := 4.7
const FLOOR := 1.5                     # above the ground outside
const DOOR_Z := -1.6
const STEEL := Color(0.36, 0.38, 0.4)
const PINE := Color(0.72, 0.53, 0.33)
const LAYER := 2                       # the lamps of the shop light only this layer, not the street

var open := 0.0                        # 0 is shut, 1 is open
var _leaves: Array[StaticBody3D] = []
var _b := MeshBuilder.new()
var _body := StaticBody3D.new()
var _rng := RandomNumberGenerator.new()

static func make(mats: Dictionary, d: Dictionary) -> Shop:
	var w: Dictionary = d["walls"][0]
	var a := Vector3(w["a"][0], d["y"] + FLOOR, -w["a"][1])
	var u := (Vector3(w["b"][0], d["y"] + FLOOR, -w["b"][1]) - a).normalized()
	var s := Shop.new()
	s.transform = Transform3D(Basis(u, Vector3.UP, u.cross(Vector3.UP)), a)
	s._make(mats)
	return s

func _physics_process(delta: float) -> void:
	var want := 0.0
	if is_instance_valid(Walker.me) and Walker.me.active:
		var p := to_local(Walker.me.global_position)
		if absf(p.x - (DOOR.x + DOOR.y) / 2) < 2.6 and absf(p.z - DOOR_Z) < 2.8 and absf(p.y) < 2.0:
			want = 1.0
	if open == want:
		return
	open = move_toward(open, want, delta * 1.7)
	for i in 2:
		_leaves[i].position.x = _leaf_x(i)

func _leaf_x(i: int) -> float:
	var half := (DOOR.y - DOOR.x) / 4
	return (DOOR.x + DOOR.y) / 2 + (half + smoothstep(0.0, 1.0, open) * half * 1.9) * (1.0 if i else -1.0)

func _make(mats: Dictionary) -> void:
	_rng.seed = 44
	add_child(_body)
	_shell()
	_ceiling()
	_fridges()
	_bread()
	for x: float in [2.6, 5.8, 9.0, 12.2]:
		_rack(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(x + 0.02, 0, -21.5)), 9.6)
		_rack(Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(x - 0.02, 0, -21.5)), 9.6)
		_block(Vector3(x, 1, -21.5), Vector3(1.0, 2, 9.6))
	_rack(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 0, -18.0)), 16.0)
	_block(Vector3(0.35, 1, -18), Vector3(0.6, 2, 16))
	_dairy()
	_tills()
	_piles()
	var inside := _show(_b.build(mats), 75.0)
	inside.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# From afar the shop is not drawn, a dark plate closes the hole of the doors.
	_b = MeshBuilder.new()
	_wall_quad("dark", Vector3(DOOR.x, 0, DOOR_Z - 0.12), Vector3(DOOR.y, 2.5, DOOR_Z - 0.12), Vector3.BACK)
	for q: Array in [[Vector3(0.8, 0.7, -0.05), Vector3(11.6, 2.9, -0.05), Vector3.BACK], [Vector3(WIDE - 0.05, 0.7, -2.5), Vector3(WIDE - 0.05, 2.9, -16), Vector3.RIGHT]]:
		_wall_quad("glass", q[0], q[1], q[2])
	_show(_b.build(mats), 0.0).visibility_range_begin = 75.0
	_b = MeshBuilder.new()
	_wall_quad("clear", Vector3(0.8, 0.7, -0.03), Vector3(11.6, 2.9, -0.03), Vector3.BACK)
	_wall_quad("clear", Vector3(WIDE - 0.03, 0.7, -2.5), Vector3(WIDE - 0.03, 2.9, -16), Vector3.RIGHT)
	_show(_b.build(mats), 75.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_doors(mats)
	for z: float in [-5.0, -13.0, -21.0, -27.0]:
		for x: float in [4.5, 13.5]:
			var l := OmniLight3D.new()
			l.position = Vector3(x, 3.5, z)
			l.omni_range = 9.0
			l.light_energy = 0.9
			l.light_color = Color(1, 0.96, 0.88)
			l.light_cull_mask = LAYER
			l.distance_fade_enabled = true
			l.distance_fade_begin = 45.0
			l.distance_fade_length = 15.0
			add_child(l)
	# The sky must not light the hall: this box has its own even light and its own reflections.
	var probe := ReflectionProbe.new()
	probe.position = Vector3(WIDE / 2, TALL / 2, -HALL / 2)
	probe.size = Vector3(WIDE + 16, TALL + 16, HALL + 16)       # its effect fades at the edges of the box, so the box is bigger
	probe.reflection_mask = LAYER
	probe.origin_offset = Vector3(0, -0.6, 0)
	probe.interior = true
	probe.cull_mask = LAYER
	probe.max_distance = 40.0
	probe.intensity = 0.35
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(1, 0.97, 0.92)
	probe.ambient_color_energy = 0.95
	add_child(probe)

func _show(mesh: Mesh, until: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.layers = LAYER
	mi.visibility_range_end = until
	add_child(mi)
	return mi

func _block(center: Vector3, size: Vector3, body := _body) -> void:
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	c.position = center
	body.add_child(c)

func _box(at: Vector3, size: Vector3, col: Color, mat := "plain", turn := Basis.IDENTITY) -> void:
	_b.box(mat, at, size, col, turn)

## An upright rectangle between two corners that looks along `n` (one of the axes).
func _wall_quad(mat: String, a: Vector3, c: Vector3, n: Vector3, col := Color.WHITE) -> void:
	var u := Vector3.UP.cross(n)
	if (c - a).dot(u) < 0.0:
		var t := a
		a = Vector3(c.x, a.y, c.z)
		c = Vector3(t.x, c.y, t.z)
	_b.quad(mat, a, Vector3(c.x, a.y, c.z), c, Vector3(a.x, c.y, a.z), col)

## A sign from the picture tex/shop.png, `r` in pixels. It looks along +Z of `t`.
func _sign(t: Transform3D, w: float, h: float, r: Rect2, mat := "goods") -> void:
	_b.quad(mat, t * Vector3(-w / 2, -h / 2, 0), t * Vector3(w / 2, -h / 2, 0), t * Vector3(w / 2, h / 2, 0), t * Vector3(-w / 2, h / 2, 0), Color.WHITE, Rect2(r.position / 2048.0, r.size / 2048.0))

func _both_sides(at: Vector3, w: float, h: float, r: Rect2) -> void:
	_box(at, Vector3(w + 0.04, h + 0.04, 0.03), Color(0.2, 0.2, 0.2))
	_sign(Transform3D(Basis.IDENTITY, at + Vector3(0, 0, 0.02)), w, h, r)
	_sign(Transform3D(Basis(Vector3.UP, PI), at - Vector3(0, 0, 0.02)), w, h, r)
	for s: float in [-0.4, 0.4]:
		_box(Vector3(at.x + w * s, (at.y + h / 2 + 4.1) / 2, at.z), Vector3(0.012, 4.1 - at.y - h / 2, 0.012), STEEL)

func _shell() -> void:
	var grey := Color(0.4, 0.41, 0.42)
	# In front of the doors lies the floor of the porch from house.gd. Two floors at one height would flicker.
	for q: Array in [[0.0, 12.1, 0.0], [12.1, WIDE, DOOR_Z]]:
		_b.quad("shop_floor", Vector3(q[0], 0, q[2]), Vector3(q[1], 0, q[2]), Vector3(q[1], 0, -HALL), Vector3(q[0], 0, -HALL))
	for z: float in [-4.6, -9.0, -15.0]:
		_b.quad("shop_line", Vector3(12.8, 0.01, z + 0.32), Vector3(16.3, 0.01, z + 0.32), Vector3(16.3, 0.01, z - 0.32), Vector3(12.8, 0.01, z - 0.32), Color.WHITE, Rect2(0, 0, 1, 1))
	_wall_quad("plain", Vector3(0.02, 0, 0), Vector3(0.02, TALL, -HALL), Vector3.RIGHT, grey)
	_wall_quad("plain", Vector3(0, 0, -HALL), Vector3(WIDE, TALL, -HALL), Vector3.BACK, grey)
	# The street wall and the right wall have the same windows as outside: [along, from, to].
	_windows(func(x: float, y: float) -> Vector3: return Vector3(x, y, -0.16), Vector3.FORWARD, 12.1, 0.8, 11.6, 6)
	_windows(func(x: float, y: float) -> Vector3: return Vector3(WIDE - 0.18, y, -x), Vector3.LEFT, HALL, 2.5, 16.0, 8)
	# The box of the entrance stands out into the hall.
	_wall_quad("plain", Vector3(12.1, 0, 0), Vector3(12.1, TALL, DOOR_Z - 0.1), Vector3.LEFT, grey)
	var z := DOOR_Z - 0.1
	_wall_quad("plain", Vector3(12.1, 0, z), Vector3(DOOR.x, TALL, z), Vector3.FORWARD, grey)
	_wall_quad("plain", Vector3(DOOR.y, 0, z), Vector3(WIDE, TALL, z), Vector3.FORWARD, grey)
	_wall_quad("plain", Vector3(DOOR.x, 2.5, z), Vector3(DOOR.y, TALL, z), Vector3.FORWARD, grey)
	_sign(Transform3D(Basis(Vector3.UP, PI), Vector3(14.7, 3.0, z - 0.02)), 2.8, 0.35, Rect2(1024, 1152, 1024, 128))
	# Solid parts. The walls go high above the roof, like those of the other houses.
	_block(Vector3(WIDE / 2, -0.75, -LONG / 2), Vector3(WIDE, 1.5, LONG))
	_block(Vector3(0.0, 50, -LONG / 2), Vector3(0.3, 110, LONG))
	_block(Vector3(WIDE, 50, -LONG / 2), Vector3(0.3, 110, LONG))
	_block(Vector3(WIDE / 2, 50, -LONG), Vector3(WIDE, 110, 0.3))
	_block(Vector3(WIDE / 2, 50, -HALL - 0.1), Vector3(WIDE, 110, 0.3))
	_block(Vector3(6.1, 50, -0.15), Vector3(12.2, 110, 0.3))
	_block(Vector3(12.15, 50, DOOR_Z / 2), Vector3(0.12, 110, -DOOR_Z))
	_block(Vector3(17.25, 50, DOOR_Z / 2), Vector3(0.7, 110, -DOOR_Z))
	_block(Vector3((12.1 + DOOR.x) / 2, 50, DOOR_Z), Vector3(DOOR.x - 12.1, 110, 0.16))
	_block(Vector3((DOOR.y + WIDE) / 2, 50, DOOR_Z), Vector3(WIDE - DOOR.y, 110, 0.16))
	# The landing outside with the two stairs is one smooth hill, so that people can walk up.
	var points := PackedVector3Array()
	for q: Vector2 in [Vector2(House.PORCH.x - 3.3, -FLOOR), Vector2(House.PORCH.x, 0), Vector2(House.PORCH.y, 0), Vector2(House.PORCH.y + 3.3, -FLOOR)]:
		for out: float in [0.0, 2.2]:
			for y: float in [q.y, -FLOOR - 1.0]:
				points.append(Vector3(q.x, y, out))
	var hill := ConvexPolygonShape3D.new()
	hill.points = points
	var cs := CollisionShape3D.new()
	cs.shape = hill
	_body.add_child(cs)

## A wall with a band of windows from `a` to `b`. `at` turns (along, up) into a point.
func _windows(at: Callable, n: Vector3, length: float, a: float, b: float, panes: int) -> void:
	var grey := Color(0.4, 0.41, 0.42)
	for q: Array in [[0.0, 0.0, length, 0.7], [0.0, 2.9, length, TALL], [0.0, 0.7, a, 2.9], [b, 0.7, length, 2.9]]:
		_wall_quad("plain", at.call(q[0], q[1]), at.call(q[2], q[3]), n, grey)
	for i in panes + 1:
		var p: Vector3 = at.call(lerpf(a, b, float(i) / panes), 1.8)
		_box(p, Vector3(0.09, 2.2, 0.09), Color(0.16, 0.17, 0.19))
	for y: float in [0.7, 2.3, 2.9]:
		var p: Vector3 = (at.call(a, y) + at.call(b, y)) / 2
		var s: Vector3 = (at.call(b, y) - at.call(a, y)).abs()
		_box(p, s + Vector3.ONE * 0.08, Color(0.16, 0.17, 0.19))

func _ceiling() -> void:
	_b.quad("ribbed", Vector3(0, TALL, -HALL), Vector3(WIDE, TALL, -HALL), Vector3(WIDE, TALL, 0), Vector3(0, TALL, 0), Color(0.27, 0.28, 0.29))
	var dark := Color(0.3, 0.32, 0.33)
	for i in 6:
		# Trusses across the hall: two beams with slanted bars between them.
		var z := -2.5 - i * 5.0
		_box(Vector3(WIDE / 2, TALL - 0.08, z), Vector3(WIDE, 0.12, 0.12), dark)
		_box(Vector3(WIDE / 2, 4.05, z), Vector3(WIDE, 0.1, 0.1), dark)
		for k in 12:
			var x := WIDE * (k + 0.5) / 12
			_box(Vector3(x, 4.35, z), Vector3(1.6, 0.06, 0.06), dark, "plain", Basis(Vector3.BACK, 0.4 if k % 2 else -0.4))
	for x: float in [1.2, 6.0, 11.0, 16.2]:
		_box(Vector3(x, 4.2, -HALL / 2), Vector3(0.1, 0.1, HALL - 0.5), dark)
	_b.tube("post", Vector3(8.3, 4.3, -0.3), Vector3(8.3, 4.3, -HALL), 0.19, 0.19, 10)     # an air pipe
	for x: float in [2.6, 7.4, 14.0]:
		_box(Vector3(x, 3.95, -HALL / 2), Vector3(0.07, 0.05, HALL - 1), Color(0.75, 0.76, 0.76))
		for i in 11:
			_box(Vector3(x, 3.9, -2.0 - i * 2.6), Vector3(0.16, 0.05, 1.3), Color.WHITE, "shine")
	_both_sides(Vector3(11.4, 3.15, -6.2), 2.2, 1.35, Rect2(0, 1280, 1024, 640))
	_both_sides(Vector3(15.4, 3.2, -13.5), 0.8, 0.8, Rect2(1024, 1280, 256, 256))

## One thing on a shelf: a box with a picture in front and its edge on the sides.
func _item(t: Transform3D, x: float, y: float, z: float, s: Vector3, cell: int) -> void:
	var p := Vector2(cell % 8, cell / 8) / 8.0
	var e := 1.0 / 8.0
	var l0 := t * Vector3(x, y, z)
	var r0 := t * Vector3(x + s.x, y, z)
	var up := t.basis * Vector3(0, s.y, 0)
	var back := t.basis * Vector3(0, 0, -s.z)
	var edge := Rect2(p + Vector2(0.002, 0.002), Vector2(0.001, e * 0.95))
	_b.quad("goods", l0, r0, r0 + up, l0 + up, Color.WHITE, Rect2(p + Vector2(0.001, 0.001), Vector2(e - 0.002, e - 0.002)))
	_b.quad("goods", l0 + back, l0, l0 + up, l0 + back + up, Color.WHITE, edge)
	_b.quad("goods", r0, r0 + back, r0 + back + up, r0 + up, Color.WHITE, edge)
	_b.quad("goods", l0 + up, r0 + up, r0 + back + up, l0 + back + up, Color.WHITE, edge)

## Fills a shelf from x0 to x1 with small groups of equal things.
func _fill(t: Transform3D, x0: float, x1: float, y: float, z: float, high: float, first: int, count: int, wide := 0.17) -> void:
	var x := x0
	while x < x1 - 0.1:
		var cell := first + _rng.randi() % count
		var s := Vector3(_rng.randf_range(0.75, 1.3) * wide, high * _rng.randf_range(0.66, 0.95), 0.22)
		for i in _rng.randi_range(2, 5):
			if x + s.x > x1:
				return
			if _rng.randf() < 0.95:
				_item(t, x, y, z - _rng.randf() * 0.03, s, cell)
			x += s.x + 0.012
		x += 0.02

## The edge of a shelf with price labels.
func _prices(t: Transform3D, x0: float, x1: float, y: float, z: float) -> void:
	var x := x0
	while x < x1 - 0.05:
		var w := minf(2.0, x1 - x)
		_sign(t * Transform3D(Basis.IDENTITY, Vector3(x + w / 2, y, z)), w, 0.06, Rect2(0, 1922, 1024 * w, 60))
		x += w

## Shelves with goods on one side, the front looks along +Z of `t`.
func _rack(t: Transform3D, length: float) -> void:
	var a := -length / 2
	var b := length / 2
	_box(t * Vector3(0, 0.07, 0.24), Vector3(length, 0.14, 0.46), Color(0.24, 0.25, 0.26), "plain", t.basis)
	_b.quad("plain", t * Vector3(a, 0, 0.015), t * Vector3(b, 0, 0.015), t * Vector3(b, 2.0, 0.015), t * Vector3(a, 2.0, 0.015), Color(0.55, 0.56, 0.57))
	for x: float in [a, b]:
		_box(t * Vector3(x, 1.0, 0.22), Vector3(0.04, 2.0, 0.44), Color(0.3, 0.31, 0.32), "plain", t.basis)
	for i in 5:
		var y := 0.15 + i * 0.37
		var deep := 0.46 if i == 0 else 0.4
		_box(t * Vector3(0, y, deep / 2), Vector3(length, 0.025, deep), Color(0.62, 0.63, 0.64), "plain", t.basis)
		_prices(t, a, b, y - 0.01, deep + 0.015)
		_fill(t, a + 0.04, b - 0.04, y + 0.013, deep - 0.03, 0.32, 8, 16)

## The long fridge with sausages under the windows.
func _fridges() -> void:
	var length := 20.0
	var t := Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(17.36, 0, -15.0))
	var a := -length / 2
	var b := length / 2
	var white := Color(0.85, 0.86, 0.86)
	_box(t * Vector3(0, 0.17, 0.55), Vector3(length, 0.34, 1.1), Color(0.35, 0.36, 0.37), "plain", t.basis)
	_box(t * Vector3(0, 0.38, 1.06), Vector3(length, 0.16, 0.08), white, "plain", t.basis)
	_b.quad("plain", t * Vector3(a, 0.3, 0.12), t * Vector3(b, 0.3, 0.12), t * Vector3(b, 1.6, 0.12), t * Vector3(a, 1.6, 0.12), Color(0.7, 0.71, 0.71))
	_box(t * Vector3(0, 1.62, 0.36), Vector3(length, 0.09, 0.72), white, "plain", t.basis)
	_box(t * Vector3(0, 1.56, 0.62), Vector3(length, 0.03, 0.06), Color.WHITE, "shine", t.basis)
	for x: float in [a, -5.0, 0.0, 5.0, b]:
		_b.quad("plain", t * Vector3(x + 0.03, 0.3, 1.08), t * Vector3(x + 0.03, 0.3, 0.1), t * Vector3(x + 0.03, 1.6, 0.1), t * Vector3(x + 0.03, 1.6, 0.7), white)
		_b.quad("plain", t * Vector3(x - 0.03, 0.3, 0.1), t * Vector3(x - 0.03, 0.3, 1.08), t * Vector3(x - 0.03, 1.6, 0.7), t * Vector3(x - 0.03, 1.6, 0.1), white)
	# Lower shelves stand out more, the goods lean back.
	for q: Array in [[0.42, 1.02], [0.74, 0.86], [1.02, 0.74], [1.28, 0.62]]:
		var y: float = q[0]
		var z: float = q[1]
		_box(t * Vector3(0, y, z / 2 + 0.06), Vector3(length, 0.02, z - 0.1), Color(0.75, 0.76, 0.76), "plain", t.basis)
		_prices(t, a, b, y, z + 0.02)
		for row in (2 if y < 1.0 else 1):
			var lean := t * Transform3D(Basis(Vector3.RIGHT, -0.6), Vector3(0, y + 0.02 + row * 0.03, z - 0.02 - row * 0.24))
			_fill(lean, a + 0.06, b - 0.06, 0, 0, 0.25, 0, 8, 0.2)
	_box(t * Vector3(0, 0.9, 0.05), Vector3(length, 1.4, 0.04), Color(0.7, 0.71, 0.71), "plain", t.basis)     # its back is seen from the street
	_block(Vector3(16.9, 0.85, -15), Vector3(1.1, 1.7, length))
	_box(Vector3(17.0, 1.95, -6.6), Vector3(0.5, 0.5, 0.03), PINE)
	_sign(Transform3D(Basis.IDENTITY, Vector3(17.0, 1.95, -6.58)), 0.48, 0.48, Rect2(1280, 1280, 256, 256))

func _bread() -> void:
	var white := Color(0.8, 0.8, 0.79)
	for i in 3:
		var t := Transform3D(Basis.IDENTITY, Vector3(5.6 + i * 2.5, 0, -14.6))
		_box(t * Vector3(0, 0.35, 0.45), Vector3(2.4, 0.7, 0.9), PINE)
		for s: float in [-0.6, 0.6]:
			_box(t * Vector3(s, 0.36, 0.905), Vector3(1.14, 0.56, 0.02), PINE * 0.86)
		_box(t * Vector3(0, 1.1, 0.03), Vector3(2.4, 1.6, 0.05), Color(0.25, 0.26, 0.27))
		for x: float in [-1.18, 1.18]:
			_box(t * Vector3(x, 1.25, 0.35), Vector3(0.03, 1.15, 0.65), STEEL)
		for level in 3:
			var y := 0.76 + level * 0.38
			var deep := 0.78 - level * 0.1
			_box(t * Vector3(0, y, deep / 2), Vector3(2.36, 0.025, deep), white)
			_prices(t, -1.18, 1.18, y - 0.01, deep + 0.015)
			var x := -1.08
			while x < 1.05:
				for row in 2:
					_loaf(t * Vector3(x, y + 0.07, deep - 0.18 - row * 0.28), level)
				x += 0.145 if level else 0.17
			_box(t * Vector3(0, y + 0.31, deep - 0.3), Vector3(2.3, 0.02, 0.05), Color.WHITE, "shine")
		_block(t * Vector3(0, 0.95, 0.42), Vector3(2.5, 1.9, 0.95))
		# Green lamps above the bread.
		for s: float in [-0.6, 0.6]:
			var o := t * Vector3(s, 2.35, 0.8)
			_b.tube("plain", o, o + Vector3.UP * 0.26, 0.15, 0.07, 12)
			_recolor("plain", 48, Color(0.35, 0.72, 0.1))
			_box(o + Vector3.UP * 0.02, Vector3(0.16, 0.03, 0.16), Color.WHITE, "shine")
			_box(o + Vector3.UP * 0.95, Vector3(0.012, 1.4, 0.012), STEEL)
	_sign(Transform3D(Basis.IDENTITY, Vector3(6.0, 2.95, -14.3)), 3.4, 0.42, Rect2(0, 1024, 1024, 128))
	_box(Vector3(6.0, 2.95, -14.33), Vector3(3.44, 0.46, 0.04), Color(0.13, 0.14, 0.15))
	for x: float in [4.6, 7.4]:
		_box(Vector3(x, 3.6, -14.33), Vector3(0.03, 0.9, 0.03), STEEL)
	# Boxes with fruit to the left of the bread.
	for i in 3:
		var o := Vector3(1.5 + (i % 2) * 1.5, 0, -8.6 - (i / 2) * 1.6)
		_crate(o, Vector3(1.2, 0.75, 0.9), [Color(0.9, 0.45, 0.08), Color(0.62, 0.1, 0.08), Color(0.5, 0.68, 0.15)][i])
	_both_sides(Vector3(2.3, 2.6, -8.6), 1.6, 0.4, Rect2(512, 1152, 512, 128))

## Paints the last points of a material, for tubes, which have no color of their own.
func _recolor(mat: String, points: int, col: Color) -> void:
	var c: PackedColorArray = _b._data[mat][3]
	for i in range(c.size() - points, c.size()):
		c[i] = col
	_b._data[mat][3] = c

func _loaf(o: Vector3, kind: int) -> void:
	var k := _rng.randf_range(0.8, 1.1)
	var col: Color = [Color(0.45, 0.25, 0.12), Color(0.74, 0.48, 0.22), Color(0.82, 0.58, 0.3)][kind] * k
	var half := Vector3(0.062, 0.055, 0.125)
	# A low brick with a narrower top.
	var top: Array[Vector3] = []
	var low: Array[Vector3] = []
	for q: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		low.append(o + Vector3(q.x * half.x, -half.y, q.y * half.z))
		top.append(o + Vector3(q.x * half.x * 0.62, half.y, q.y * half.z * 0.8))
	for i in 4:
		var j := (i + 1) % 4
		_b.quad("plain", low[i], low[j], top[j], top[i], col * 0.85)
	_b.quad("plain", top[0], top[1], top[2], top[3], col)

## A wooden box full of round fruit.
func _crate(o: Vector3, size: Vector3, col: Color) -> void:
	for i in 5:
		var y := size.y * (i + 0.5) / 5
		_box(o + Vector3(0, y, 0), Vector3(size.x, size.y / 5 - 0.025, size.z), PINE * _rng.randf_range(0.85, 1.0))
	_box(o + Vector3(0, size.y - 0.01, 0), Vector3(size.x - 0.06, 0.03, size.z - 0.06), col * 0.5)
	for x in int(size.x / 0.095):
		for z in int(size.z / 0.095):
			_ball(o + Vector3((x + 0.6) * 0.095 - size.x / 2, size.y + 0.015 + _rng.randf() * 0.03, (z + 0.6) * 0.095 - size.z / 2), 0.052, col * _rng.randf_range(0.82, 1.1))
	_block(o + Vector3.UP * size.y / 2, size)

func _ball(o: Vector3, r: float, col: Color) -> void:
	for i in 6:
		var a := Vector3(cos(TAU * i / 6), 0, -sin(TAU * i / 6)) * r
		var b := Vector3(cos(TAU * (i + 1) / 6), 0, -sin(TAU * (i + 1) / 6)) * r
		var up := Vector3.UP * r * 0.72
		_b.quad("plain", o + a, o + b, o + b * 0.62 + up, o + a * 0.62 + up, col * 0.9)
		_b.tri("plain", o + a * 0.62 + up, o + b * 0.62 + up, o + Vector3.UP * r, col)

## Tall fridges with milk along the far wall.
func _dairy() -> void:
	for i in 6:
		var t := Transform3D(Basis.IDENTITY, Vector3(1.7 + i * 2.5, 0, -HALL + 0.05))
		_box(t * Vector3(0, 0.12, 0.4), Vector3(2.46, 0.24, 0.8), Color(0.2, 0.21, 0.22))
		_box(t * Vector3(0, 2.2, 0.4), Vector3(2.46, 0.3, 0.8), Color(0.2, 0.21, 0.22))
		_box(t * Vector3(0, 1.15, 0.03), Vector3(2.4, 1.9, 0.04), Color(0.85, 0.87, 0.88))
		_box(t * Vector3(0, 2.02, 0.7), Vector3(2.3, 0.04, 0.05), Color.WHITE, "shine")
		for x: float in [-1.21, 0.0, 1.21]:
			_box(t * Vector3(x, 1.15, 0.78), Vector3(0.05, 1.85, 0.05), Color(0.2, 0.21, 0.22))
		for level in 5:
			var y := 0.27 + level * 0.35
			_box(t * Vector3(0, y, 0.36), Vector3(2.4, 0.02, 0.6), Color(0.8, 0.81, 0.82))
			_prices(t, -1.2, 1.2, y, 0.675)
			_fill(t, -1.17, 1.17, y + 0.01, 0.6, 0.3, 24, 8, 0.12)
		_b.quad("clear", t * Vector3(-1.2, 0.24, 0.8), t * Vector3(1.2, 0.24, 0.8), t * Vector3(1.2, 2.05, 0.8), t * Vector3(-1.2, 2.05, 0.8))
		_block(t * Vector3(0, 1.15, 0.4), Vector3(2.5, 2.3, 0.85))
	_sign(Transform3D(Basis.IDENTITY, Vector3(8.0, 2.75, -HALL + 0.5)), 4.0, 0.5, Rect2(1024, 1024, 1024, 128))
	_box(Vector3(8.0, 2.75, -HALL + 0.47), Vector3(4.04, 0.54, 0.05), Color(0.13, 0.14, 0.15))
	_box(Vector3(16.6, 1.05, -HALL + 0.03), Vector3(1.0, 2.1, 0.05), Color(0.62, 0.63, 0.63))       # the door for the staff

func _tills() -> void:
	for i in 3:
		var x := 2.6 + i * 3.2
		_box(Vector3(x, 0.43, -4.0), Vector3(0.75, 0.86, 2.9), Color(0.68, 0.69, 0.69))
		_box(Vector3(x, 0.2, -4.0), Vector3(0.79, 0.12, 2.94), Color(0.3, 0.6, 0.15))
		_box(Vector3(x, 0.875, -4.4), Vector3(0.5, 0.02, 1.9), Color(0.06, 0.06, 0.065))
		_box(Vector3(x - 0.2, 1.2, -2.9), Vector3(0.36, 0.28, 0.04), Color(0.08, 0.08, 0.09), "plain", Basis(Vector3.UP, 0.5))
		_box(Vector3(x - 0.2, 0.97, -2.9), Vector3(0.05, 0.22, 0.05), STEEL)
		_box(Vector3(x + 0.2, 1.0, -3.0), Vector3(0.09, 0.16, 0.12), Color(0.1, 0.1, 0.11))
		# Small things by the belt.
		var t := Transform3D(Basis(Vector3.UP, PI), Vector3(x, 0, -5.52))
		_box(t * Vector3(0, 0.6, 0.12), Vector3(0.75, 1.2, 0.2), Color(0.3, 0.31, 0.32))
		for level in 3:
			_fill(t, -0.34, 0.34, 0.3 + level * 0.3, 0.42, 0.2, 8, 16, 0.09)
			_box(t * Vector3(0, 0.29 + level * 0.3, 0.3), Vector3(0.74, 0.02, 0.26), Color(0.7, 0.7, 0.7))
		_block(Vector3(x, 0.6, -4.2), Vector3(0.8, 1.2, 3.4))
		_both_sides(Vector3(x, 2.5, -4.6), 1.1, 0.28, Rect2(0, 1152, 512, 128))

## A pallet of boards.
func _pallet(o: Vector3) -> void:
	for i in 5:
		_box(o + Vector3(0, 0.13, -0.48 + i * 0.24), Vector3(1.2, 0.022, 0.13), PINE * _rng.randf_range(0.8, 1.0))
	for x: float in [-0.54, 0.0, 0.54]:
		_box(o + Vector3(x, 0.06, 0), Vector3(0.1, 0.11, 1.1), PINE * 0.8)

## Things in the middle of the floor near the entrance.
func _piles() -> void:
	# Bottles in packs on a pallet, three layers.
	var o := Vector3(10.9, 0, -7.6)
	_pallet(o)
	for layer in 3:
		var y := 0.15 + layer * 0.37
		for i in 12:
			for k in 10:
				if i > 0 and i < 11 and k > 0 and k < 9 and layer < 2:
					continue           # nobody sees the bottles in the middle
				var p := o + Vector3(-0.54 + i * 0.098, y, -0.45 + k * 0.1)
				var orange := i > 8
				_b.tube("plain", p, p + Vector3.UP * 0.24, 0.044, 0.044, 6)
				_recolor("plain", 24, Color(0.85, 0.4, 0.05) if orange else Color(0.09, 0.05, 0.04))
				_b.tube("plain", p + Vector3.UP * 0.24, p + Vector3.UP * 0.32, 0.044, 0.014, 6)
				_recolor("plain", 24, Color(0.85, 0.45, 0.08) if orange else Color(0.12, 0.07, 0.05))
				_b.tube("plain", p + Vector3.UP * 0.1, p + Vector3.UP * 0.19, 0.0455, 0.0455, 6)
				_recolor("plain", 24, Color(0.15, 0.3, 0.65) if orange else Color(0.72, 0.06, 0.08))
				_box(p + Vector3.UP * 0.33, Vector3(0.028, 0.025, 0.028), Color(0.9, 0.5, 0.1) if orange else Color(0.75, 0.08, 0.1))
		_box(o + Vector3(0, y - 0.008, 0), Vector3(1.18, 0.012, 1.0), Color(0.6, 0.48, 0.33))
	_block(o + Vector3(0, 0.65, 0), Vector3(1.2, 1.3, 1.1))
	_both_sides(o + Vector3(0, 1.75, 0), 0.42, 0.42, Rect2(1536, 1280, 256, 256))
	# A pallet with oranges in a black box and a table with wooden boxes.
	o = Vector3(12.9, 0, -9.6)
	_pallet(o)
	_box(o + Vector3(0.1, 0.24, 0), Vector3(0.6, 0.2, 0.4), Color(0.05, 0.05, 0.055))
	for i in 5:
		for k in 3:
			_ball(o + Vector3(-0.12 + i * 0.11, 0.36 + _rng.randf() * 0.02, -0.11 + k * 0.11), 0.055, Color(0.92, 0.5, 0.1))
	_block(o + Vector3(0, 0.2, 0), Vector3(1.2, 0.4, 1.1))
	o = Vector3(13.3, 0, -11.6)
	_box(o + Vector3(0, 0.78, 0), Vector3(1.5, 0.04, 0.75), PINE * 1.1)
	for x: float in [-0.7, 0.7]:
		for z: float in [-0.33, 0.33]:
			_box(o + Vector3(x, 0.39, z), Vector3(0.035, 0.78, 0.035), Color(0.85, 0.85, 0.85))
	for x: float in [-0.35, 0.35]:
		var turn := Basis(Vector3.RIGHT, 0.25)
		_box(o + Vector3(x, 0.32, 0.1), Vector3(0.62, 0.03, 0.55), PINE * 0.8, "plain", turn)
		for s: float in [-0.3, 0.3]:
			_box(o + Vector3(x + s, 0.38, 0.1), Vector3(0.02, 0.13, 0.55), PINE, "plain", turn)
		_box(o + Vector3(x, 0.31, 0.38), Vector3(0.62, 0.13, 0.02), PINE, "plain", turn)
	_fill(Transform3D(Basis.IDENTITY, o + Vector3(0, 0.8, 0)), -0.6, 0.2, 0, 0.2, 0.2, 8, 16)
	_block(o + Vector3(0, 0.4, 0), Vector3(1.5, 0.8, 0.75))

## Two glass leaves. They slide apart in front of a walker.
func _doors(mats: Dictionary) -> void:
	var w := (DOOR.y - DOOR.x) / 2
	for i in 2:
		_b = MeshBuilder.new()
		_box(Vector3(0, 1.25, 0), Vector3(w - 0.08, 2.4, 0.015), Color.WHITE, "clear")
		for x: float in [-w / 2 + 0.03, w / 2 - 0.03]:
			_box(Vector3(x, 1.25, 0), Vector3(0.06, 2.5, 0.05), Color(0.2, 0.21, 0.23))
		for y: float in [0.05, 2.46]:
			_box(Vector3(0, y, 0), Vector3(w, 0.09, 0.05), Color(0.2, 0.21, 0.23))
		_sign(Transform3D(Basis.IDENTITY, Vector3(0, 1.45, 0.03)), 0.24, 0.24, Rect2(30, 1300, 150, 150))
		var leaf := StaticBody3D.new()
		leaf.position = Vector3(_leaf_x(i), 0, DOOR_Z - 0.03)
		_block(Vector3(0, 1.25, 0), Vector3(w, 2.5, 0.06), leaf)
		var mi := MeshInstance3D.new()
		mi.mesh = _b.build(mats)
		mi.layers = 1 | LAYER
		mi.visibility_range_end = 120.0
		leaf.add_child(mi)
		add_child(leaf)
		_leaves.append(leaf)
