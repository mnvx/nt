class_name Lift
extends Node3D
## The passenger lift of an entrance: a cabin in a shaft behind the back wall of the landings with doors.
## E at the button by the doors calls it, E in the cabin shows the buttons of the floors.
## Stairs makes it with the staircase and frees it with the staircase. The axes are those of Stairs.

const X := 0.1                         # the middle of the doors
const WIDE := 0.84                     # of the opening
const HIGH := 2.0
const IN := Vector4(-0.62, 0.82, -1.72, -0.24)      # the cabin inside: x0, x1, z0, z1 behind the wall at Stairs.BACK
const TALL := 2.2
const SPEED := 1.4
const DOORS := 1.1                     # how fast the doors move, of their whole way per second

static var all: Array[Lift] = []
static var _ding: AudioStreamWAV
static var _hum: AudioStreamWAV

var floors := PackedFloat32Array()     # heights of the landings with doors
var names := PackedStringArray()       # what the buttons say
var side := 1.0
var mats := {}

var y := 0.0                           # of the cabin floor
var at := 0                            # the floor where the cabin is or was the last time
var goal := -1                         # where it goes
var open := 0.0
var want_open := false
var wait := 0.0                        # the doors stay open so long
var cabin := AnimatableBody3D.new()
var _leaves: Array[Node3D] = []        # two of the cabin, then two for every landing
var _blocks: Array[CollisionShape3D] = []        # the closed doors of the landings, and of the cabin last
var _shows: Array[Label3D] = []
var _hum_player := AudioStreamPlayer3D.new()
var _ding_player := AudioStreamPlayer3D.new()
var _panel: CanvasLayer

## Runs in the worker thread of Stairs, before the lift is in the scene.
func setup(materials: Dictionary, heights: PackedFloat32Array, labels: PackedStringArray, mirrored: bool) -> void:
	mats = materials
	floors = heights
	names = labels
	side = -1.0 if mirrored else 1.0
	y = floors[0]
	var back := Stairs.BACK
	# The cabin: brown plastic walls, dark floor, a lamp, the buttons right of the doors.
	var b := MeshBuilder.new()
	var w := IN.y - IN.x
	var d := IN.w - IN.z
	var mid := Vector3((IN.x + IN.y) / 2, 0, back + (IN.z + IN.w) / 2)
	var wood := Color(0.42, 0.27, 0.17)
	b.box("plain", _v(mid + Vector3(0, -0.05, 0)), Vector3(w, 0.1, d), Color(0.16, 0.15, 0.14))
	b.box("plain", _v(mid + Vector3(0, TALL + 0.05, 0)), Vector3(w, 0.1, d), Color(0.8, 0.8, 0.78))
	b.box("shine", _v(mid + Vector3(0, TALL - 0.01, 0)), Vector3(0.5, 0.03, 0.5))
	for s: float in [-1.0, 1.0]:
		var x := IN.x - 0.03 if s < 0 else IN.y + 0.03
		b.box("plain", _v(Vector3(x, TALL / 2, mid.z)), Vector3(0.06, TALL, d), wood)
		b.box("metal", _v(Vector3(x - s * 0.05, 0.95, mid.z)), Vector3(0.03, 0.04, d - 0.3), Color(1.4, 1.4, 1.4))
	b.box("plain", _v(Vector3(mid.x, TALL / 2, back + IN.z - 0.03)), Vector3(w, TALL, 0.06), wood)
	b.box("plain", _v(Vector3(mid.x, TALL / 2, back + IN.z + 0.005)), Vector3(0.7, 1.3, 0.01), Color(0.55, 0.6, 0.62))       # a mirror
	var front := back + IN.w + 0.03
	for q: Vector2 in [Vector2(IN.x, X - WIDE / 2), Vector2(X + WIDE / 2, IN.y)]:
		b.box("plain", _v(Vector3((q.x + q.y) / 2, TALL / 2, front)), Vector3(q.y - q.x, TALL, 0.06), wood)
	b.box("plain", _v(Vector3(X, (HIGH + TALL) / 2, front)), Vector3(WIDE, TALL - HIGH, 0.06), wood)
	var plate := Vector3(X + WIDE / 2 + 0.14, 1.25, front - 0.035)
	b.box("metal", _v(plate), Vector3(0.12, 0.62, 0.01), Color(1.3, 1.3, 1.3))
	for k in mini(names.size(), 12):
		b.box("plain", _v(plate + Vector3(-0.025 + (k % 2) * 0.05, -0.26 + (k / 2) * 0.09, -0.008)), Vector3(0.03, 0.03, 0.012), Color(0.9, 0.88, 0.8))
	var shell := MeshInstance3D.new()
	shell.mesh = b.build(mats)
	shell.layers = Stairs.LAYER
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cabin.add_child(shell)
	cabin.sync_to_physics = true
	cabin.position.y = y
	for e: Array in [[mid + Vector3(0, -0.1, 0), Vector3(w + 0.2, 0.2, d + 0.2)], [mid + Vector3(0, TALL + 0.1, 0), Vector3(w + 0.2, 0.2, d + 0.2)],
			[Vector3(IN.x - 0.1, TALL / 2, mid.z), Vector3(0.2, TALL, d)], [Vector3(IN.y + 0.1, TALL / 2, mid.z), Vector3(0.2, TALL, d)],
			[Vector3(mid.x, TALL / 2, back + IN.z - 0.1), Vector3(w, TALL, 0.2)],
			[Vector3((IN.x + X - WIDE / 2) / 2, TALL / 2, front), Vector3(X - WIDE / 2 - IN.x, TALL, 0.06)],
			[Vector3((X + WIDE / 2 + IN.y) / 2, TALL / 2, front), Vector3(IN.y - X - WIDE / 2, TALL, 0.06)],
			[Vector3(X, (HIGH + TALL) / 2, front), Vector3(WIDE, TALL - HIGH, 0.06)]]:
		_box(cabin, e[0], e[1])
	var light := OmniLight3D.new()
	light.position = _v(mid + Vector3(0, TALL - 0.3, 0))
	light.omni_range = 3.0
	light.light_energy = 0.6
	light.light_color = Color(1, 0.95, 0.85)
	light.light_cull_mask = Stairs.LAYER
	cabin.add_child(light)
	_hum_player.stream = _sound(false)
	_hum_player.volume_db = -14.0
	_hum_player.unit_size = 3.0
	_hum_player.position = light.position
	cabin.add_child(_hum_player)
	_ding_player.stream = _sound(true)
	_ding_player.volume_db = -8.0
	_ding_player.unit_size = 4.0
	_ding_player.position = light.position
	cabin.add_child(_ding_player)
	add_child(cabin)
	_leaves.append_array(_pair(cabin, front - 0.05, 0.0))
	# The doors of the landings, their closed openings and the numbers over them.
	var walls := StaticBody3D.new()
	for i in floors.size():
		_leaves.append_array(_pair(self, back - 0.08, floors[i]))
		_blocks.append(_box(walls, Vector3(X, floors[i] + HIGH / 2, back - 0.1), Vector3(WIDE, HIGH, 0.2)))
		_box(walls, Vector3(X, floors[i] - 0.05, back - 0.12), Vector3(WIDE, 0.1, 0.24))        # the sill
		var t := Label3D.new()
		t.font_size = 64
		t.pixel_size = 0.003
		t.modulate = Color(1, 0.45, 0.25)
		t.outline_size = 0
		t.layers = Stairs.LAYER
		t.position = _v(Vector3(X, floors[i] + HIGH + 0.22, back + 0.03))
		t.rotation.y = 0.0
		add_child(t)
		_shows.append(t)
	_blocks.append(_box(cabin, Vector3(X, HIGH / 2, front), Vector3(WIDE, HIGH, 0.06)))
	add_child(walls)
	_place()

func _enter_tree() -> void:
	all.append(self)

func _exit_tree() -> void:
	all.erase(self)
	if _panel:
		_close_panel()

func _v(p: Vector3) -> Vector3:
	return Vector3(p.x * side, p.y, p.z)

func _box(body: Node3D, center: Vector3, size: Vector3) -> CollisionShape3D:
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	c.position = _v(center)
	body.add_child(c)
	return c

## Two grey leaves that go apart into the walls.
func _pair(owner_: Node3D, z: float, floor_y: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var b := MeshBuilder.new()
	b.box("metal", Vector3.ZERO, Vector3(WIDE / 2, HIGH, 0.04), Color(1.15, 1.15, 1.12))
	b.box("post", Vector3(0, 0, 0.022), Vector3(WIDE / 2 - 0.06, HIGH - 0.1, 0.004), Color(1.2, 1.2, 1.2))
	var mesh := b.build(mats)
	for s in 2:
		var leaf := MeshInstance3D.new()
		leaf.mesh = mesh
		leaf.layers = Stairs.LAYER
		leaf.position = Vector3(0, floor_y + HIGH / 2, z)
		leaf.set_meta("left", s == 0)
		owner_.add_child(leaf)
		out.append(leaf)
	return out

## Where the cabin is, and how far its doors and the doors of its landing are open.
func _place() -> void:
	cabin.position.y = y
	for k in _leaves.size():
		var leaf := _leaves[k]
		var floor_k := k / 2 - 1                 # -1: the cabin
		var o := open if floor_k == -1 or floor_k == at and goal < 0 else 0.0
		var left: bool = leaf.get_meta("left")
		var x := X + (-1.0 if left else 1.0) * (WIDE / 4 + o * WIDE * 0.46)
		leaf.position.x = x * side
	for i in floors.size():
		_blocks[i].disabled = i == at and goal < 0 and open > 0.6
	_blocks[-1].disabled = open > 0.6
	var n := names[_nearest()]
	for t in _shows:
		t.text = n

func _nearest() -> int:
	var best := 0
	for i in floors.size():
		if absf(floors[i] - y) < absf(floors[best] - y):
			best = i
	return best

func _physics_process(delta: float) -> void:
	if goal >= 0:
		if open > 0.0:
			open = move_toward(open, 0.0, delta * DOORS)
		else:
			if not _hum_player.playing:
				_hum_player.play()
			var to := floors[goal]
			var left := absf(to - y)
			var v := minf(SPEED, maxf(0.25, left * 1.2))       # slows down before the floor
			y = move_toward(y, to, v * delta)
			at = _nearest()
			if is_equal_approx(y, to):
				y = to
				at = goal
				goal = -1
				want_open = true
				wait = 5.0
				_hum_player.stop()
				_ding_player.play()
	else:
		if want_open:
			open = move_toward(open, 1.0, delta * DOORS)
			if open >= 1.0:
				wait -= delta
				if wait <= 0.0 and not _in_door():
					want_open = false
		else:
			open = move_toward(open, 0.0, delta * DOORS)
	_place()

## Somebody stands in the doors, they must not close.
func _in_door() -> bool:
	if not is_instance_valid(Walker.me):
		return false
	var q := to_local(Walker.me.global_position)
	q.x *= side
	return absf(q.x - X) < WIDE / 2 + 0.2 and q.z > Stairs.BACK - 0.5 and q.z < Stairs.BACK + 0.4 and absf(q.y - y) < 1.0

func _inside(p: Vector3) -> bool:
	var q := to_local(p)
	q.x *= side
	return q.x > IN.x - 0.1 and q.x < IN.y + 0.1 and q.z > Stairs.BACK + IN.z - 0.1 and q.z < Stairs.BACK + IN.w + 0.05 and q.y > y - 0.5 and q.y < y + TALL

## The landing whose call button is within reach, or -1.
func _button_near(p: Vector3) -> int:
	var q := to_local(p)
	q.x *= side
	for i in floors.size():
		if absf(q.y - floors[i]) < 0.8 and Vector2(q.x - (X + 0.62), q.z - Stairs.BACK).length() < 1.3:
			return i
	return -1

## The lift that the player can use from this place: in its cabin or at a button.
static func near(p: Vector3) -> Lift:
	for l in all:
		if l.is_visible_in_tree() and (l._inside(p) or l._button_near(p) >= 0):
			return l
	return null

## The key E.
func press(p: Vector3) -> void:
	if _inside(p):
		_open_panel()
		return
	call_to(_button_near(p))

func call_to(i: int) -> void:
	if i < 0:
		return
	if goal < 0 and at == i:
		want_open = true
		wait = 5.0
		return
	goal = i
	want_open = false

# --- The buttons in the cabin --------------------------------------------

func _open_panel() -> void:
	if _panel:
		return
	_panel = CanvasLayer.new()
	_panel.layer = 5
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.55, 0.56, 0.57, 0.95)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18)
	box.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.text = "Этаж" if World.style == "soviet" else "Floor"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1))
	rows.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2 if floors.size() <= 12 else 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	var order: Array[int] = []
	var cols := grid.columns
	var count := floors.size()
	for r in range(ceili(count / float(cols)) - 1, -1, -1):       # the first floor at the bottom, as in a lift
		for c in cols:
			order.append(r * cols + c)
	for i in order:
		if i >= count:
			grid.add_child(Control.new())
			continue
		var bt := Button.new()
		bt.text = names[i]
		bt.custom_minimum_size = Vector2(64, 64)
		bt.add_theme_font_size_override("font_size", 26)
		var round_ := StyleBoxFlat.new()
		round_.bg_color = Color(0.92, 0.9, 0.82) if i != at else Color(1, 0.75, 0.45)
		round_.set_corner_radius_all(32)
		bt.add_theme_stylebox_override("normal", round_)
		bt.add_theme_stylebox_override("hover", round_)
		bt.add_theme_color_override("font_color", Color(0.15, 0.15, 0.15))
		bt.add_theme_color_override("font_hover_color", Color(0, 0, 0))
		bt.pressed.connect(func() -> void:
			call_to(i)
			_close_panel())
		grid.add_child(bt)
	rows.add_child(grid)
	var shut := Button.new()
	shut.text = "Закрыть" if World.style == "soviet" else "Close"
	shut.pressed.connect(_close_panel)
	rows.add_child(shut)
	box.add_child(rows)
	center.add_child(box)
	_panel.add_child(center)
	add_child(_panel)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _close_panel() -> void:
	if _panel:
		_panel.queue_free()
		_panel = null
	if is_inside_tree():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _process(_delta: float) -> void:
	# The panel goes away when the player leaves the cabin or catches the mouse again.
	if _panel and (not is_instance_valid(Walker.me) or not _inside(Walker.me.global_position) or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		_panel.queue_free()
		_panel = null

# --- Sounds made here, not files -----------------------------------------

## A soft bell when the cabin comes, or the hum of the motor in a loop of one second.
static func _sound(ding: bool) -> AudioStreamWAV:
	if ding and _ding:
		return _ding
	if not ding and _hum:
		return _hum
	var rate := 22050
	var n := int(rate * (1.2 if ding else 1.0))
	var data := PackedByteArray()
	data.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 7
	var noise := 0.0
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		if ding:
			v = (sin(TAU * 880.0 * t) * 0.6 + sin(TAU * 1320.0 * t) * 0.25) * exp(-t * 3.5) * minf(1.0, t * 200.0)
		else:
			noise = lerpf(noise, r.randf_range(-1.0, 1.0), 0.05)
			v = sin(TAU * 100.0 * t) * 0.35 + sin(TAU * 200.0 * t) * 0.12 + noise * 0.5
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.data = data
	if not ding:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = n
		_hum = s
	else:
		_ding = s
	return s
