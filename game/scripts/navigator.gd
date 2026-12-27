extends CanvasLayer
## The navigator: a round map in the corner that turns under the player, and with the key N a map of the whole
## city on the full screen. The game stands still meanwhile, and a click moves the player there, with the car or on foot.
## The map is drawn from the far tiles, so it needs no files of its own. x is east, y is south, in meters.

enum {LAND, WOOD, WATER, RAIL, ROAD, HOUSE, DECK}

const SEES := [510.0, 1290.0]          # m from top to bottom of the small map: at a standstill and at speed
const FAST := 28.0                     # m/s
const LOWER := 0.17                    # how much lower than the middle the player is, more is seen ahead
const CLOSEST := 0.08                  # m in one pixel of the big map
const ME := Color(1.0, 0.76, 0.18)
const CARS := Color(0.45, 0.8, 1.0)
const EDGE := Color(0.05, 0.06, 0.08, 0.85)
const CIRCLE := "shader_type canvas_item;
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float w = fwidth(r);
	COLOR = vec4(texture(TEXTURE, UV).rgb, 0.92 * (1.0 - smoothstep(1.0 - w, 1.0, r)));
}"

var yard: Yard
var is_open := false
var moving := false                    # the player is on the way to a new place
var ready_share := 0.0                 # of the tiles of the big map
var center := Vector2.ZERO             # of the big map
var mpp := 5.0                         # m in one pixel of the big map
var view := SubViewport.new()
var small := Control.new()
var big := Control.new()
var _eye := Camera3D.new()
var _mat := ShaderMaterial.new()
var _picture := TextureRect.new()
var _whole := TextureRect.new()
var _tiles := {}                       # Vector2i -> MeshInstance3D on the map
var _screen := Vector2.ZERO             # the size that everything is laid out for
var _sync := 0.0                       # s, until the next look for new tiles
var _sees := SEES[0] as float
var _group := -1
var _todo: Array[Vector2i] = []
var _made := []                        # [Vector2i, ArrayMesh] from the worker threads
var _lock := Mutex.new()
var _stop := false
var _press := Vector2.INF              # where the mouse button went down
var _dragged := false
var _captured := false                 # the mouse belonged to the game before the map opened
var _shapes := {}                      # Vector2i -> [Rect2, levels, corners] of a tile, to know what is where

func _ready() -> void:
	yard = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 2
	_mat.shader = load("res://shaders/map.gdshader")
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.positional_shadow_atlas_size = 0
	view.gui_disable_input = true
	add_child(view)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.09, 0.1, 0.12)
	_eye.environment = env
	_eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	_eye.near = 1.0
	_eye.far = 1000.0
	_eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.add_child(_eye)
	_eye.make_current()
	for p: Array in [[small, _picture, _draw_small], [big, _whole, _draw_big]]:
		var over := Control.new()              # signs over the picture
		p[0].add_child(p[1])
		p[0].add_child(over)
		p[1].texture = view.get_texture()
		p[1].expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		over.draw.connect(p[2].bind(over))
		for c: Control in [p[1], over]:
			c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(p[0])
	small.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var circle := ShaderMaterial.new()
	circle.shader = Shader.new()
	circle.shader.code = CIRCLE
	_picture.material = circle
	big.gui_input.connect(_big_input)
	big.visible = false
	_fit()

func _fit() -> void:
	var s := get_viewport().get_visible_rect().size
	_screen = s
	var d := roundf(clampf(minf(s.x, s.y) * 0.27, 150.0, 520.0))
	small.size = Vector2(d, d)
	small.position = Vector2(24.0, s.y - d - 24.0)
	big.size = s
	view.size = Vector2i(s) if is_open else Vector2i(small.size)
	_dirty()

## The big map is drawn only when something changes on it.
func _dirty() -> void:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE if is_open else SubViewport.UPDATE_ALWAYS
	if is_open:
		_look(center, Vector2(0, -1), mpp * view.size.y)
		big.get_child(1).queue_redraw()

## `up`: what direction is at the top of the picture.
func _look(at: Vector2, up: Vector2, height: float) -> void:
	_eye.global_transform = Transform3D(Basis(Vector3(-up.y, 0, up.x), Vector3(up.x, 0, up.y), Vector3.UP), Vector3(at.x, 500, at.y))
	_eye.size = height

# --- The player ----------------------------------------------------------

func _me() -> Vector2:
	var p := (yard.car if yard.in_car else yard.walker as Node3D).get_global_transform_interpolated().origin
	return Vector2(p.x, p.z)

func _heading() -> Vector2:
	var b := (yard.car if yard.in_car else yard.walker as Node3D).get_global_transform_interpolated().basis
	var f := Vector2(b.z.x, b.z.z) * (1.0 if yard.in_car else -1.0)
	return f.normalized() if f.length() > 0.05 else Vector2(0, -1)      # a car on its nose has no heading

func _process(delta: float) -> void:
	_take()
	if get_viewport().get_visible_rect().size != _screen:     # another window or another quality
		_fit()
	if is_open:
		return
	_sync -= delta
	if _sync < 0.0:
		_sync = 0.3
		var c := World.key_of(Vector3(_me().x, 0, _me().y))
		for i in range(-3, 4):
			for j in range(-3, 4):
				_borrow(c + Vector2i(i, j))
	_sees = lerpf(_sees, lerpf(SEES[0], SEES[1], clampf(absf(yard.car.speed) / FAST, 0.0, 1.0) if yard.in_car else 0.0), minf(1.0, delta * 1.5))
	var up := _heading()
	_look(_me() + up * _sees * LOWER, up, _sees)
	small.get_child(1).queue_redraw()

func _arrow(on: Control, at: Vector2, dir: Vector2, size: float) -> void:
	var side := dir.orthogonal()
	var p := PackedVector2Array([at + dir * size, at - dir * size * 0.75 + side * size * 0.72, at - dir * size * 0.35, at - dir * size * 0.75 - side * size * 0.72])
	on.draw_colored_polygon(p, ME)
	p.append(p[0])
	on.draw_polyline(p, EDGE, maxf(size * 0.14, 1.5), true)

func _dot(on: Control, at: Vector2, size: float) -> void:
	on.draw_circle(at, size * 1.35, EDGE, true, -1.0, true)
	on.draw_circle(at, size, CARS, true, -1.0, true)

func _text(on: Control, at: Vector2, text: String, size: int, color := Color.WHITE) -> void:
	var font := ThemeDB.fallback_font
	var p := at + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 2, font.get_ascent(size) / 2 - font.get_descent(size) / 2)
	on.draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(size / 4, 4), EDGE)
	on.draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func _draw_small(on: Control) -> void:
	var r := on.size.x / 2
	var mid := on.size / 2
	var me := mid + Vector2(0, on.size.y * LOWER)
	var up := _heading()
	var turn := -up.angle() - PI / 2                   # from the directions of the world to the picture
	for c in yard.cars:
		if yard.in_car and c == yard.car:
			continue
		var p := me + (Vector2(c.global_position.x, c.global_position.z) - _me()).rotated(turn) * on.size.y / _sees
		if p.distance_to(mid) < r * 0.93:
			_dot(on, p, r * 0.035)
	on.draw_arc(mid, r, 0, TAU, 96, EDGE, r * 0.05, true)
	_arrow(on, me, Vector2(0, -1), r * 0.12)
	_text(on, mid + Vector2(0, -1).rotated(turn) * r * 0.88, "С", int(r * 0.17))

# --- Tiles ---------------------------------------------------------------

func _put(k: Vector2i, mesh: Mesh) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	mi.position = Tile.origin(k)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_child(mi)
	_tiles[k] = mi

## The world around the player has these meshes already.
func _borrow(k: Vector2i) -> void:
	var far: MeshInstance3D = yard.world._far.get(k)
	if far and not _tiles.has(k):
		_put(k, far.mesh)

func _load_all() -> void:
	for k: Vector2i in yard.world.known:
		_borrow(k)
	if _group >= 0:
		return
	_todo.clear()
	for k: Vector2i in yard.world.known:
		if not _tiles.has(k):
			_todo.append(k)
	if _todo.is_empty():
		return
	var c := center / Tile.SIZE
	_todo.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return c.distance_squared_to(Vector2(a.x, -a.y)) < c.distance_squared_to(Vector2(b.x, -b.y)))
	_stop = false
	_group = WorkerThreadPool.add_group_task(_make, _todo.size())

func _make(i: int) -> void:
	if _stop:
		return
	var out := [_todo[i], yard.world._far_mesh("%d_%d" % [_todo[i].x, _todo[i].y])]
	_lock.lock()
	_made.append(out)
	_lock.unlock()

func _take() -> void:
	if _group < 0:
		return
	var done := WorkerThreadPool.is_group_task_completed(_group)
	_lock.lock()
	var got := _made
	_made = []
	_lock.unlock()
	for m: Array in got:
		if not _tiles.has(m[0]):
			_put(m[0], m[1])
	if done:
		WorkerThreadPool.wait_for_group_task_completion(_group)
		_group = -1
	ready_share = float(_tiles.size()) / maxi(yard.world.known.size(), 1)
	if is_open and (done or not got.is_empty()):
		_dirty()

func _exit_tree() -> void:
	_stop = true
	if _group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_group)
		_group = -1

# --- The big map ---------------------------------------------------------

func open() -> void:
	if is_open or moving:
		return
	is_open = true
	get_tree().paused = true
	_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	small.visible = false
	yard.hud.visible = false
	big.visible = true
	get_viewport().disable_3d = true   # nobody sees the city behind the map
	_press = Vector2.INF
	center = _me()
	_fit()
	mpp = minf(2.5, _widest())
	_load_all()
	_dirty()

func close() -> void:
	is_open = false
	_stop = true                       # what is not loaded yet waits for the next time
	big.visible = false
	get_viewport().disable_3d = false
	small.visible = true
	yard.hud.visible = not yard.shot
	if _captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_fit()
	get_tree().paused = false

func _widest() -> float:
	return (yard.world.radius * 2.0 + 400.0) / minf(view.size.x, view.size.y)

func to_map(p: Vector2) -> Vector2:
	return big.size / 2 + (p - center) / mpp

func from_map(p: Vector2) -> Vector2:
	return center + (p - big.size / 2) * mpp

## The place under the mouse stays where it is.
func zoom(by: float, at: Vector2) -> void:
	var keep := from_map(at)
	mpp = clampf(mpp * by, CLOSEST, _widest())
	_shift(keep - from_map(at))

func _shift(d: Vector2) -> void:
	center = (center + d).limit_length(yard.world.radius)
	_dirty()

## The game is paused and does not hear the keys, so the same press does not open the map again.
func _input(ev: InputEvent) -> void:
	if not is_open or not ev is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if not ev.pressed or moving:
		return
	match ev.physical_keycode:
		KEY_N, KEY_ESCAPE:
			if not ev.echo:
				close()
		KEY_EQUAL, KEY_KP_ADD: zoom(0.8, big.size / 2)
		KEY_MINUS, KEY_KP_SUBTRACT: zoom(1.25, big.size / 2)
		KEY_A, KEY_LEFT: _shift(Vector2(-80, 0) * mpp)
		KEY_D, KEY_RIGHT: _shift(Vector2(80, 0) * mpp)
		KEY_W, KEY_UP: _shift(Vector2(0, -80) * mpp)
		KEY_S, KEY_DOWN: _shift(Vector2(0, 80) * mpp)

func _big_input(ev: InputEvent) -> void:
	if moving:
		return
	if ev is InputEventMouseButton:
		if ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(pow(0.87, maxf(ev.factor, 0.3)), ev.position)
		elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(pow(1.15, maxf(ev.factor, 0.3)), ev.position)
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				_press = ev.position
				_dragged = false
			elif _press != Vector2.INF:
				_press = Vector2.INF
				if not _dragged:
					go(from_map(ev.position))
	elif ev is InputEventMouseMotion:
		if _press != Vector2.INF:
			if not _dragged and ev.position.distance_to(_press) > 8.0:
				_dragged = true
				_shift((_press - ev.position) * mpp)
			elif _dragged:
				_shift(-ev.relative * mpp)
		big.get_child(1).queue_redraw()
	elif ev is InputEventMagnifyGesture:
		zoom(1.0 / clampf(ev.factor, 0.5, 2.0), ev.position)
	elif ev is InputEventPanGesture:
		_shift(ev.delta * 12.0 * mpp)

func _draw_big(on: Control) -> void:
	var unit := clampf(on.size.y / 1000.0, 0.7, 2.2)
	for c in yard.cars:
		if not yard.in_car or c != yard.car:
			_dot(on, to_map(Vector2(c.global_position.x, c.global_position.z)), 6.0 * unit)
	_arrow(on, to_map(_me()), _heading(), 17.0 * unit)
	var hint := "Клик — перенестись туда %s      Колесо — масштаб      Потянуть — сдвинуть карту      N — вернуться в игру" % ("на машине" if yard.in_car else "пешком")
	if moving:
		hint = "Переношу…"
	elif _group >= 0:
		hint = "Рисую карту… %d%%" % int(ready_share * 100)
	_text(on, Vector2(on.size.x / 2, on.size.y - 32 * unit), hint, int(20 * unit))
	# The scale: a round number of meters, about a tenth of the screen.
	var m := on.size.x * 0.1 * mpp
	var ten := pow(10.0, floorf(log(m) / log(10.0)))
	m = ten * (5.0 if m / ten >= 5.0 else 2.0 if m / ten >= 2.0 else 1.0)
	var e := Vector2(on.size.x - 40 * unit, on.size.y - 32 * unit)
	var s := e - Vector2(m / mpp, 0)
	on.draw_line(s, e, EDGE, 7 * unit)
	on.draw_line(s, e, Color.WHITE, 3 * unit)
	_text(on, (s + e) / 2 - Vector2(0, 18 * unit), "%d м" % roundi(m) if m < 1000 else "%d км" % roundi(m / 1000), int(17 * unit))

# --- A new place ---------------------------------------------------------

## Moves the player to the place of the map, or to the nearest one with room, and the game goes on.
func go(to: Vector2) -> void:
	if moving:
		return
	moving = true
	big.get_child(1).queue_redraw()
	_stop = true                       # the threads are needed for the new place
	for i in 2:                        # the words have to be seen before the long work
		await get_tree().process_frame
	var done := jump(to)
	moving = false
	if done:
		close()
	else:
		_load_all()
		_dirty()

func jump(to: Vector2) -> bool:
	var body: Node3D = yard.car if yard.in_car else yard.walker
	to = _dry(to.limit_length(yard.world.radius - 80.0))
	if to == Vector2.INF:
		return false
	yard.world.load_now(Vector3(to.x, 0, to.y))
	var place = _room(to)
	if place == null:
		yard.world.load_now(body.global_position)
		return false
	for c in yard.cars:                # the ground under the cars that stay here goes away
		if not yard.in_car or c != yard.car:
			c.freeze = true
	if yard.in_car:
		var car := yard.car
		car.freeze = false
		car.global_transform = place
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		car.steering = 0.0
		car.speed = 0.0
		car.reset_physics_interpolation()
		yard.look = Vector2.ZERO
		yard.cam_slope = 0.0
		yard.cam.global_position = Vector3(0, 9999, 0)      # so the camera does not fly over the city
		if yard.sound:
			yard.sound._since_hit = 0.0        # a sudden stop is not a crash here
	else:
		yard.walker.global_position = place.origin
		yard.walker.velocity = Vector3.ZERO
		yard.walker.reset_physics_interpolation()
	return true

static func level_of(r: int, g: int, b: int) -> int:
	match r << 16 | g << 8 | b:
		0x546232, 0xac9674: return LAND
		0x3a4a22, 0x344e1c: return WOOD
		0x263a4a: return WATER
		0x5c5752: return RAIL
		0x343436, 0x685c46, 0x767064, 0x70706c, 0x58504c: return ROAD
		0x3c3c3e, 0x787875: return DECK
	return HOUSE

## Triangles of a tile that are seen from above.
func _shape(k: Vector2i) -> Array:
	if _shapes.has(k):
		return _shapes[k]
	var levels := PackedInt32Array()
	var corners := PackedVector2Array()
	var a := World.far_arrays("%d_%d" % [k.x, k.y])
	var o := Vector2(k.x, -k.y) * Tile.SIZE
	var all := Rect2(o, Vector2.ZERO)
	for i in range(0, a[0].size() if a else 0, 3):
		var p := Vector2(a[0][i].x, a[0][i].z) + o
		var q := Vector2(a[0][i + 1].x, a[0][i + 1].z) + o
		var r := Vector2(a[0][i + 2].x, a[0][i + 2].z) + o
		if absf((q - p).cross(r - p)) < 0.01:
			continue
		levels.append(level_of(a[1][i * 4], a[1][i * 4 + 1], a[1][i * 4 + 2]))
		corners.append_array([p, q, r])
		all = all.expand(p).expand(q).expand(r)
	if _shapes.size() > 200:
		_shapes.clear()
	_shapes[k] = [all, levels, corners]
	return _shapes[k]

## What the map shows at this place: LAND, WATER and so on, -1 outside of the map.
func what(p: Vector2) -> int:
	var out := -1
	var c := World.key_of(Vector3(p.x, 0, p.y))
	for i in range(-1, 2):
		for j in range(-1, 2):               # a bridge can reach over the side of its tile
			var k := c + Vector2i(i, j)
			if not yard.world.known.has(k):
				continue
			var s := _shape(k)
			if not (s[0] as Rect2).has_point(p):
				continue
			var levels: PackedInt32Array = s[1]
			var corners: PackedVector2Array = s[2]
			for t in levels.size():
				if levels[t] > out and Geometry2D.point_is_inside_triangle(p, corners[t * 3], corners[t * 3 + 1], corners[t * 3 + 2]):
					out = levels[t]
	return out

## Not in water, not in a house, and not half over the side of a bridge.
func _fits(p: Vector2) -> bool:
	var here := what(p)
	if here in [-1, WATER, HOUSE]:
		return false
	var r := 2.3 if yard.in_car else 0.5
	for d: Vector2 in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		var there := what(p + d)
		if there in [-1, WATER, HOUSE] or here == DECK and there != DECK:
			return false
	return true

## The nearest place to stand by the map alone.
func _dry(p: Vector2) -> Vector2:
	if _fits(p):
		return p
	var r := 1.5
	while r < 2500.0:
		for i in 16:
			var q := p + Vector2.from_angle(TAU * i / 16 + r) * r
			if q.length() < yard.world.radius - 80.0 and _fits(q):
				return q
		r += maxf(1.5, r * 0.1)
	return Vector2.INF

## The nearest place where nothing is in the way. The tiles around it have to be loaded. Returns a Transform3D or null.
func _room(p: Vector2) -> Variant:
	var r := 0.0
	while r < 45.0:
		for i in (1 if r == 0.0 else 12):
			var q := p + Vector2.from_angle(TAU * i / 12 + r) * r
			if _fits(q):
				var t = _stand(q)
				if t != null:
					return t
		r += 1.5
	return null

## The height of the ground, or of the bridge if the map shows a bridge.
func _height(p: Vector2, deck: bool) -> float:
	var y := World.ground_y(p.x, p.y)
	if deck and y > -1000.0:
		var ask := PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 90.0, p.y), Vector3(p.x, y - 1.0, p.y))
		ask.exclude = _bodies()
		var hit := yard.get_world_3d().direct_space_state.intersect_ray(ask)
		if hit:
			y = maxf(y, hit.position.y)
	return y

func _bodies() -> Array[RID]:
	return [yard.car.get_rid(), yard.walker.get_rid()] if yard.in_car else [yard.walker.get_rid()]

func _stand(p: Vector2) -> Variant:
	var deck := what(p) == DECK
	var y := _height(p, deck)
	if y < -1000.0:
		return null
	var ask := PhysicsShapeQueryParameters3D.new()
	ask.exclude = _bodies()
	var out := Transform3D(yard.walker.global_basis, Vector3(p.x, y + 0.1, p.y))
	if yard.in_car:
		# The wheels stand on the slope of the road.
		var b := Basis(Vector3.UP, _along(p))
		var ends: Array[float] = []
		for d: Vector3 in [b.z * 1.3, -b.z * 1.3, b.x * 0.8, -b.x * 0.8]:
			ends.append(_height(p + Vector2(d.x, d.z), deck))
			if absf(ends[-1] - y) > 0.7:
				return null
		var z := (b.z * 2.6 + Vector3.UP * (ends[0] - ends[1])).normalized()
		var x := (b.x * 1.6 + Vector3.UP * (ends[2] - ends[3])).normalized()
		var up := z.cross(x).normalized()
		out = Transform3D(Basis(up.cross(z), up, z), Vector3(p.x, y, p.y) + up * 0.15)
		var box := BoxShape3D.new()
		box.size = Vector3(2.1, 1.1, 4.7)
		ask.shape = box
		ask.transform = out.translated_local(Vector3.UP * 0.95)
	else:
		var man := CapsuleShape3D.new()
		man.radius = 0.35
		man.height = 1.6
		ask.shape = man
		ask.transform = Transform3D(Basis.IDENTITY, out.origin + Vector3.UP * 1.1)
	return out if yard.get_world_3d().direct_space_state.intersect_shape(ask, 1).is_empty() else null

## On a road the car stands along it, and looks more or less where it looked before. Returns the angle of the car.
func _along(p: Vector2) -> float:
	var now := _heading()
	var best := now
	if what(p) in [ROAD, DECK]:
		var reach: Array[float] = []
		for i in 18:
			var d := Vector2.from_angle(PI * i / 18)
			var long := 0.0
			for s: float in [-1.0, 1.0]:
				var far := 2.0
				while far <= 40.0 and what(p + d * s * far) in [ROAD, DECK]:
					far += 2.0
				long += far
			reach.append(long)
		var k := reach.find(reach.max())
		if reach[k] > reach[(k + 9) % 18] * 1.7:          # else it is a square or a crossing
			best = Vector2.from_angle(PI * k / 18)
			if best.dot(now) < 0.0:
				best = -best
	return atan2(best.x, best.y)
