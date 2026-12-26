class_name MeshBuilder
extends RefCounted
## Collects quads by material name and makes one ArrayMesh with one surface per material.

var _data := {}

## Corners go counter-clockwise for a viewer who looks at the front side.
## With `part` the quad shows this part of the picture, in shares of its size.
func quad(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col := Color.WHITE, part := Rect2()) -> void:
	if not _data.has(mat):
		_data[mat] = [PackedVector3Array(), PackedVector3Array(), PackedFloat32Array(),
			PackedColorArray(), PackedVector2Array(), PackedInt32Array()]
	var s: Array = _data[mat]
	var u := (b - a).normalized()
	var n := (b - a).cross(c - a).normalized()
	var up := n.cross(u)
	var i: int = s[0].size()
	for p: Vector3 in [a, b, c, d]:
		s[0].append(p)
		s[1].append(n)
		s[2].append_array([u.x, u.y, u.z, 1.0])
		s[3].append(col)
		if not part.has_area():
			s[4].append(Vector2(p.dot(u), -p.dot(up)))
	if part.has_area():
		s[4].append_array([Vector2(part.position.x, part.end.y), part.end, Vector2(part.end.x, part.position.y), part.position])
	s[5].append_array([i, i + 2, i + 1, i, i + 3, i + 2])

## A quad that shows a whole picture.
func picture(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	quad(mat, a, b, c, d)
	var uv: PackedVector2Array = _data[mat][4]
	var n := uv.size()
	uv[n - 4] = Vector2(0, 1)
	uv[n - 3] = Vector2(1, 1)
	uv[n - 2] = Vector2(1, 0)
	uv[n - 1] = Vector2(0, 0)
	_data[mat][4] = uv

func tri(mat: String, a: Vector3, b: Vector3, c: Vector3, col := Color.WHITE) -> void:
	quad(mat, a, b, c, c, col)

func is_empty() -> bool:
	return _data.is_empty()

## A thin vertical bar without caps.
func post(mat: String, foot: Vector3, height: float, side: float, turn: Basis, col := Color.WHITE) -> void:
	var up := Vector3.UP * height
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var o := foot + turn * (n * side / 2)
		var u := turn * (Vector3.UP.cross(n) * side / 2)
		quad(mat, o - u, o + u, o + u + up, o - u + up, col)

func tube(mat: String, a: Vector3, c: Vector3, r0: float, r1: float, sides: int) -> void:
	var d := (c - a).normalized()
	var u := d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT).normalized()
	var w := d.cross(u)
	for i in sides:
		var p := u * cos(TAU * i / sides) + w * sin(TAU * i / sides)
		var q := u * cos(TAU * (i + 1) / sides) + w * sin(TAU * (i + 1) / sides)
		quad(mat, a + p * r0, a + q * r0, c + q * r1, c + p * r1)

func box(mat: String, center: Vector3, size: Vector3, col := Color.WHITE, basis := Basis.IDENTITY) -> void:
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var up := Vector3.UP if absf(n.y) < 0.5 else Vector3.BACK
		var u := up.cross(n)
		var o := n * size * 0.5
		var du := u * size * 0.5
		var dv := up * size * 0.5
		quad(mat, center + basis * (o - du - dv), center + basis * (o + du - dv),
			center + basis * (o + du + dv), center + basis * (o - du + dv), col)

func build(materials: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for mat: String in _data:
		assert(materials.has(mat), "no material " + mat)
		var s: Array = _data[mat]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = s[0]
		arr[Mesh.ARRAY_NORMAL] = s[1]
		arr[Mesh.ARRAY_TANGENT] = s[2]
		arr[Mesh.ARRAY_COLOR] = s[3]
		arr[Mesh.ARRAY_TEX_UV] = s[4]
		arr[Mesh.ARRAY_INDEX] = s[5]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, materials[mat])
	return mesh
