class_name Monument
extends RefCounted
## Monuments and other single things from data/corrections: a stele, an obelisk, a water tower, a fountain.
## Local axes: X right for a person who looks at the front, Y up, Z to that person.

static func make(tile: Tile, body: StaticBody3D, m: Dictionary) -> void:
	var b := MeshBuilder.new()
	var at := Transform3D(Basis(Vector3.UP, m["turn"]), Vector3(m["x"], m["y"], m["z"]))
	var solids: Array = []         # [center, size]
	match m["kind"]:
		"stele": solids = _stele(b)
		"obelisk": solids = _obelisk(b)
		"water_tower": solids = _water_tower(b)
		"fountain": solids = _fountain(b)
	for s: Array in solids:
		tile._solid(body, at * (s[0] as Vector3), s[1], m["turn"])
	tile._mesh(b.build(tile._mats), at)

## "The deed of the Soviet people is immortal", 1975. By the photo on the page of the museum: three steel pillars
## hold a shield with a round bottom, an order hangs between their tops.
static func _stele(b: MeshBuilder) -> Array:
	var r := 2.0                    # half of the width of the shield
	var mid := 4.5                  # where its round part begins
	var top := 7.6
	var deep := 0.55
	b.box("curb", Vector3(0, 0.05, 0), Vector3(7.0, 0.7, 3.4))
	b.box("plinth", Vector3(0, 0.45, 0), Vector3(5.4, 0.3, 2.2))
	for p: Array in [[-1.25, 13.4], [-0.1, 12.6], [1.3, 15.6]]:
		b.box("steel", Vector3(p[0], p[1] / 2, 0), Vector3(0.34, p[1], 0.34), Color(0.92, 0.92, 0.92))
	# The outline of the shield, counter-clockwise from the upper right corner.
	var rim: Array[Vector2] = [Vector2(r, top), Vector2(-r, top), Vector2(-r, mid)]
	for i in range(1, 16):
		rim.append(Vector2(-r * cos(PI * i / 16), mid - r * sin(PI * i / 16)))
	rim.append(Vector2(r, mid))
	for i in rim.size():
		var p := rim[i]
		var q := rim[(i + 1) % rim.size()]
		var front := Vector3(0, 0, deep / 2)
		var a := Vector3(p.x, p.y, 0)
		var c := Vector3(q.x, q.y, 0)
		var o := Vector3(0, mid, 0)
		b.tri("steel", o + front, a + front, c + front)
		b.tri("steel", o - front, c - front, a - front)
		b.quad("steel", a + front, a - front, c - front, c + front, Color(0.8, 0.8, 0.8))
	# Seams between the sheets, then the letters: a few layers make them thick.
	for y: float in [3.5, 4.5, 5.5, 6.5]:
		var w := r if y >= mid else sqrt(r * r - (mid - y) * (mid - y))
		b.box("steel", Vector3(0, y, 0), Vector3(w * 2 - 0.02, 0.015, deep + 0.012), Color(0.55, 0.55, 0.55))
	for side: float in [1.0, -1.0]:
		var x := Vector3(side, 0, 0)
		for k in 5:
			var z := Vector3(0, 0, side * (deep / 2 + 0.015 + k * 0.012))
			b.quad("stele", x * -1.85 + z + Vector3.UP * 4.15, x * 1.85 + z + Vector3.UP * 4.15, x * 1.85 + z + Vector3.UP * 7.35, x * -1.85 + z + Vector3.UP * 7.35, Color.WHITE if k == 4 else Color(0.5, 0.5, 0.5), Rect2(0, 0, 1, 1))
		for k in 5:
			var z := Vector3(0, 0, side * (0.2 + k * 0.03))
			var o := Vector3(-0.35, 12.6, 0)
			b.quad("order", o - x * 1.35 + z - Vector3.UP * 1.35, o + x * 1.35 + z - Vector3.UP * 1.35, o + x * 1.35 + z + Vector3.UP * 1.35, o - x * 1.35 + z + Vector3.UP * 1.35, Color.WHITE if k == 4 else Color(0.5, 0.5, 0.5), Rect2(0, 0, 1, 1))
	return [[Vector3(0, 3.8, 0), Vector3(4.0, 7.6, 0.6)], [Vector3(0, 0.05, 0), Vector3(7.0, 0.7, 3.4)]]

## To the workers of the factory who fell in the war, 1969: a white needle on red steps, a slab with names on each side.
static func _obelisk(b: MeshBuilder) -> Array:
	var red := Color(0.62, 0.3, 0.27)
	b.box("curb", Vector3(0, 0.0, 1.0), Vector3(16, 0.16, 11))
	b.box("granite", Vector3(0, 0.15, 0), Vector3(8.4, 0.5, 4.4), red)
	b.box("granite", Vector3(0, 0.5, 0), Vector3(5.0, 0.4, 2.8), red)
	for i in 4:
		var turn := Basis(Vector3.UP, TAU * i / 4)
		b.quad("white", turn * Vector3(-0.55, 0.7, 0.55), turn * Vector3(0.55, 0.7, 0.55), turn * Vector3(0.32, 10.5, 0.32), turn * Vector3(-0.32, 10.5, 0.32), Color(1.1, 1.1, 1.1))
		b.tri("white", turn * Vector3(-0.32, 10.5, 0.32), turn * Vector3(0.32, 10.5, 0.32), Vector3(0, 10.9, 0))
	b.quad("order", Vector3(-0.42, 7.8, 0.5), Vector3(0.42, 7.8, 0.5), Vector3(0.42, 8.64, 0.5), Vector3(-0.42, 8.64, 0.5), Color(0.45, 0.45, 0.45), Rect2(0, 0, 1, 1))
	for x: float in [-3.1, 3.1]:
		b.box("granite", Vector3(x, 1.4, 0.4), Vector3(1.4, 2.1, 0.35), Color(0.62, 0.56, 0.5))
		for i in 12:
			b.box("granite", Vector3(x, 0.75 + i * 0.12, 0.58), Vector3(1.0, 0.03, 0.01), Color(0.3, 0.27, 0.24))
	return [[Vector3(0, 0.15, 0), Vector3(8.4, 0.5, 4.4)], [Vector3(0, 5, 0), Vector3(1.1, 10, 1.1)], [Vector3(-3.1, 1.2, 0.4), Vector3(1.4, 2.4, 0.4)], [Vector3(3.1, 1.2, 0.4), Vector3(1.4, 2.4, 0.4)]]

## Brick, with a wider tank on the top.
static func _water_tower(b: MeshBuilder) -> Array:
	b.tube("old_brick", Vector3(0, -1, 0), Vector3(0, 16, 0), 2.7, 2.4, 20)
	b.tube("old_brick", Vector3(0, 16, 0), Vector3(0, 17.2, 0), 2.4, 3.4, 20)
	b.tube("old_brick", Vector3(0, 17.2, 0), Vector3(0, 21.6, 0), 3.4, 3.4, 20)
	b.tube("plinth", Vector3(0, 21.6, 0), Vector3(0, 21.9, 0), 3.65, 3.65, 20)
	b.tube("roof", Vector3(0, 21.9, 0), Vector3(0, 23.0, 0), 3.7, 0.05, 20)
	for i in 4:
		for y: float in [4.0, 9.0, 13.5]:
			var a := TAU * (i + y * 0.1) / 4
			b.box("dark", Vector3(sin(a), 0, cos(a)) * (2.62 - y * 0.0176) + Vector3.UP * y, Vector3(0.6, 1.1, 0.12), Color.WHITE, Basis(Vector3.UP, a))
	b.box("metal", Vector3(0, 0.9, 2.62), Vector3(1.0, 2.1, 0.2))
	return [[Vector3(0, 8, 0), Vector3(4.4, 18, 4.4)], [Vector3(0, 8, 0), Vector3(5.2, 18, 2.4)], [Vector3(0, 8, 0), Vector3(2.4, 18, 5.2)]]

## A round basin. The water is still.
static func _fountain(b: MeshBuilder) -> Array:
	var solids := []
	for i in 16:
		var a := TAU * i / 16
		var turn := Basis(Vector3.UP, a)
		var o := turn * Vector3(0, 0.2, 3.4)
		b.box("curb", o, Vector3(1.4, 0.75, 0.35), Color.WHITE, turn)
		b.tri("ground_water", Vector3(0, 0.38, 0), turn * Vector3(-0.68, 0.38, 3.3), turn * Vector3(0.68, 0.38, 3.3))
	for s: Array in [[0.0, 6.8, 2.8], [0.0, 2.8, 6.8], [0.0, 5.0, 5.0]]:
		solids.append([Vector3(0, 0.2, 0), Vector3(s[1], 0.75, s[2])])
	b.tube("curb", Vector3(0, 0, 0), Vector3(0, 1.0, 0), 0.35, 0.25, 10)
	b.tube("curb", Vector3(0, 1.0, 0), Vector3(0, 1.15, 0), 0.3, 0.8, 10)
	return solids
