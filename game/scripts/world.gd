class_name World
extends Node3D
## Loads the city around the player. Near tiles are full, far tiles are one cheap mesh each,
## and one mesh of the whole map closes the horizon.

const CURB := 0.15
const NEAR_IN := 130.0          # a tile closer than this gets loaded in full
const NEAR_OUT := 210.0         # and stays until it is farther than this
const FAR := 2400.0
const BUDGET_US := 2500         # main thread time per frame for adding things

static var tiles := {}          # Vector2i -> Tile in the scene

static var city := "moscow"     # game/cities/<name>.json and game/data/<name>
static var wanted := ""         # the choice in the menu, it is stronger than the command line
static var spec := {}           # what is in the first of them
static var style := "soviet"    # soviet, desert or world: what the houses, the ground and the trees look like
static var time := 1            # 0 morning, 1 day, 2 evening, 3 night, Yard.set_time keeps it

var radius := 5000.0
var known := {}
var mats := {}
var shared := {}
var slowest := 0.0              # ms, longest work of this node in one frame
var _jobs := {}                 # Vector2i -> [task id, Tile]
var _adding: Array[Tile] = []
var _far := {}                  # Vector2i -> MeshInstance3D
var _far_jobs := {}             # Vector2i -> [task id, result array]
var _far_mat: Material
var _horizon_mat: ShaderMaterial
var _focus := Vector3.INF
var _want_far: Array[Vector2i] = []

## Chooses the city: --city=<name> after "--" in the command line.
static func choose_city() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--city="):
			city = a.substr(7)
	if wanted != "":
		city = wanted
	if not FileAccess.file_exists("res://cities/%s.json" % city):
		push_error("No such city: " + city)
		city = "moscow"
	spec = JSON.parse_string(FileAccess.get_file_as_string("res://cities/%s.json" % city))
	style = spec.get("style", "soviet")

static func path(file: String) -> String:
	return "res://data/%s/%s" % [city, file]

static func key_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / Tile.SIZE), floori(-p.z / Tile.SIZE))

static func ground_y(x: float, z: float) -> float:
	var k := key_of(Vector3(x, 0, z))
	var t: Tile = tiles.get(k)
	return t.height(x - k.x * Tile.SIZE, z + (k.y + 1) * Tile.SIZE) if t else -INF

static func _distance(k: Vector2i, p: Vector3) -> float:
	var dx := maxf(maxf(k.x * Tile.SIZE - p.x, p.x - (k.x + 1) * Tile.SIZE), 0.0)
	var dn := maxf(maxf(k.y * Tile.SIZE + p.z, -p.z - (k.y + 1) * Tile.SIZE), 0.0)
	return sqrt(dx * dx + dn * dn)

func setup(materials: Dictionary, things: Dictionary) -> void:
	mats = materials
	shared = things
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path("world.json")))
	radius = d["radius"]
	for k: Array in d["tiles"]:
		known[Vector2i(int(k[0]), int(k[1]))] = true
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/far.gdshader")
	_far_mat = m
	mats["far"] = m
	var h := MeshInstance3D.new()
	h.mesh = _far_mesh("horizon")
	_horizon_mat = m.duplicate()
	_horizon_mat.set_shader_parameter("hide_near", FAR - 600.0)     # the far tiles cover this circle
	h.material_override = _horizon_mat
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(h)

func ready_at(p: Vector3) -> bool:
	return tiles.has(key_of(p)) or not known.has(key_of(p))

## Loads everything near a place at once. Only for the start, for pictures and for tests.
func load_now(p: Vector3) -> void:
	update(p)
	for k: Vector2i in _jobs.keys():
		WorkerThreadPool.wait_for_task_completion(_jobs[k][0])
		_adding.append(_jobs[k][1])
	_jobs.clear()
	while not _adding.is_empty():
		_add_some(1000000)
	while not _want_far.is_empty() or not _far_jobs.is_empty():
		_start_far()
		for k: Vector2i in _far_jobs.keys():
			WorkerThreadPool.wait_for_task_completion(_far_jobs[k][0])
			_put_far(k, _far_jobs[k][1])
		_far_jobs.clear()
	_show_far()

func update(p: Vector3) -> void:
	if _focus.distance_to(p) < 8.0:
		return
	_focus = p
	var c := key_of(p)
	var wanted: Array[Vector2i] = []
	for i in range(-2, 3):
		for j in range(-2, 3):
			var k := c + Vector2i(i, j)
			if known.has(k) and _distance(k, p) < NEAR_IN and not tiles.has(k) and not _jobs.has(k) and not _adding.any(func(t: Tile) -> bool: return t.key == k):
				wanted.append(k)
	wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distance(a, p) < _distance(b, p))
	for k in wanted:
		var t := Tile.new()
		_jobs[k] = [WorkerThreadPool.add_task(t.prepare.bind(k, mats, shared), _distance(k, p) < 60.0), t]
	for k: Vector2i in tiles.keys():
		if _distance(k, p) > NEAR_OUT:
			tiles[k].queue_free()
			tiles.erase(k)
	_want_far.clear()
	var n := int(FAR / Tile.SIZE) + 1
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var k := c + Vector2i(i, j)
			if known.has(k) and not _far.has(k) and not _far_jobs.has(k) and _distance(k, p) < FAR:
				_want_far.append(k)
	_want_far.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distance(a, p) > _distance(b, p))
	for k: Vector2i in _far.keys():
		if _distance(k, p) > FAR + 300.0:
			_far[k].queue_free()
			_far.erase(k)
	_show_far()

func _process(_delta: float) -> void:
	var from := Time.get_ticks_usec()
	for k: Vector2i in _jobs.keys():
		if WorkerThreadPool.is_task_completed(_jobs[k][0]):
			WorkerThreadPool.wait_for_task_completion(_jobs[k][0])
			_adding.append(_jobs[k][1])
			_jobs.erase(k)
	if not _adding.is_empty():
		_add_some(BUDGET_US)
	else:
		for k: Vector2i in _far_jobs.keys():
			if Time.get_ticks_usec() - from > BUDGET_US:
				break
			if WorkerThreadPool.is_task_completed(_far_jobs[k][0]):
				WorkerThreadPool.wait_for_task_completion(_far_jobs[k][0])
				_put_far(k, _far_jobs[k][1])
				_far_jobs.erase(k)
		_start_far()
	slowest = maxf(slowest, (Time.get_ticks_usec() - from) / 1000.0)

func _add_some(budget: int) -> void:
	var from := Time.get_ticks_usec()
	while not _adding.is_empty():
		var t := _adding[0]
		if not t.is_inside_tree():
			add_child(t)
		while not t.parts.is_empty():
			t.add_child(t.parts.pop_front())
			if Time.get_ticks_usec() - from > budget:
				return
		_adding.pop_front()
		tiles[t.key] = t
		for l in t.lamps:
			l.visible = shared["night"]
		_show_far()

func _show_far() -> void:
	for k: Vector2i in _far:
		_far[k].visible = not tiles.has(k)

func _start_far() -> void:
	while _far_jobs.size() < 6 and not _want_far.is_empty():
		var k: Vector2i = _want_far.pop_back()
		var out := []
		_far_jobs[k] = [WorkerThreadPool.add_task(func() -> void: out.append(_far_mesh("%d_%d" % [k.x, k.y]))), out]

func _put_far(k: Vector2i, out: Array) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = out[0]
	mi.position = Tile.origin(k)
	mi.visible = not tiles.has(k)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_far[k] = mi

## The corners of the triangles and their colors, 4 bytes for each corner. Empty if there is no such tile.
static func far_arrays(name: String) -> Array:
	var f := Tile.open(path("tiles/%s.far" % name))
	if f.is_empty():
		return []
	var a: Dictionary = f[0]["arrays"]
	var raw: PackedByteArray = f[1]
	var cut := func(n: String) -> PackedByteArray: return raw.slice(f[2] + int(a[n][0]), f[2] + int(a[n][0]) + int(a[n][1]))
	return [cut.call("v").to_vector3_array(), cut.call("c")]

func _far_mesh(name: String) -> ArrayMesh:
	var f := far_arrays(name)
	var mesh := ArrayMesh.new()
	if f.is_empty() or f[0].is_empty():
		return mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = f[0]
	arr[Mesh.ARRAY_CUSTOM0] = f[1]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, _far_mat)
	return mesh

func set_night(on: bool, windows: float) -> void:
	shared["night"] = on
	for k: Vector2i in tiles:
		for l: Light3D in tiles[k].lamps:
			l.visible = on
	(_far_mat as ShaderMaterial).set_shader_parameter("windows", windows)
	_horizon_mat.set_shader_parameter("windows", windows)
	(mats["facade"] as ShaderMaterial).set_shader_parameter("windows", windows)

func _exit_tree() -> void:
	for j: Array in _jobs.values() + _far_jobs.values():
		WorkerThreadPool.wait_for_task_completion(j[0])
	for j: Array in _jobs.values():
		_adding.append(j[1])
	for t in _adding:
		for p in t.parts:
			p.free()
		if not t.is_inside_tree():
			t.free()
	tiles.clear()
