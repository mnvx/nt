extends Node
## Finds what the frame time is spent on. The car drives the same 5 s for each variant,
## and each variant switches one thing off. Start: godot --path game -- --bench
## The result goes to res://bench.log.

const RUN := 5.0
const WARM := 1.5
var yard: Yard
var file: FileAccess

func _ready() -> void:
	yard = get_parent()
	file = FileAccess.open("res://bench.log", FileAccess.WRITE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	yard.show_help = false
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_say("%s, %s, window %s, screen %s, %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name(), get_window().size, DisplayServer.screen_get_size(), Time.get_datetime_string_from_system()])
	var vp := get_viewport()
	var none := func() -> void: pass
	# Every variant starts from quality 2, evening.
	var variants := [
		["base", none],
		["pixels_1.1M", func() -> void: _pixels(1.1)],
		["pixels_2.2M", func() -> void: _pixels(2.2)],
		["no_sun_shadow", func() -> void: yard.sun.shadow_enabled = false],
		["no_ssao", func() -> void: yard.env.ssao_enabled = false],
		["no_glow", func() -> void: yard.env.glow_enabled = false],
		["no_plants", func() -> void: _plants(false)],
		["no_lamps", func() -> void: _lamps(false)],
		["no_far_tiles", func() -> void: _far(false)],
		["no_metalfx", func() -> void: vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR],
		["day", func() -> void: yard.set_time(1)],
		["quality_1", func() -> void: yard.set_quality(1)],
		["quality_3", func() -> void: yard.set_quality(3)],
		["base_again", none],
	]
	yard.walker.global_position = yard.car.global_position + yard.car.global_basis.x * 1.8
	yard.toggle_car()
	for v: Array in variants:
		_reset()
		v[1].call()
		Engine.max_fps = 0
		await _run(v[0])
	_say("done")
	get_tree().quit()

func _say(line: String) -> void:
	print(line)
	file.store_line(line)
	file.flush()

func _reset() -> void:
	_car_visible(true)
	_plants(true)
	_far(true)
	yard.env.glow_enabled = true
	yard.sun.shadow_enabled = true
	yard.car.head_lights[1].shadow_enabled = true
	yard.set_time(2)
	yard.set_quality(2)

func _pixels(millions: float) -> void:
	var s := get_window().content_scale_size
	get_viewport().scaling_3d_scale = clampf(sqrt(millions * 1e6 / (s.x * s.y)), 0.34, 1.0)

func _car_visible(on: bool) -> void:
	for m: MeshInstance3D in yard.car.find_children("*", "MeshInstance3D", true, false):
		m.visible = on

func _plants(on: bool) -> void:
	for t: Tile in World.tiles.values():
		for n in t.get_children():
			if n is MultiMeshInstance3D:
				n.visible = on

func _far(on: bool) -> void:
	for m: MeshInstance3D in yard.world._far.values():
		m.layers = 1 if on else 0

func _lamps(on: bool) -> void:
	for t: Tile in World.tiles.values():
		for l in t.lamps:
			l.visible = on

func _run(title: String) -> void:
	var car := yard.car
	car.global_transform = Yard.street_start()
	car.linear_velocity = car.global_basis.z * 8.0
	car.angular_velocity = Vector3.ZERO
	car.reset_physics_interpolation()
	_gas(true)
	var times: Array[float] = []
	var gpu := 0.0
	var cpu := 0.0
	var draws := 0.0
	var t := 0.0
	var rid := get_viewport().get_viewport_rid()
	while t < WARM + RUN:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		if t > WARM:
			times.append(d * 1000.0)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
			draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	_gas(false)
	var n := times.size()
	var total := 0.0
	for x in times:
		total += x
	times.sort()
	_say("%-24s avg %5.1f ms  p99 %5.1f ms  fps %5.1f  gpu %5.1f ms  cpu %4.1f ms  draws %d  end x %.0f" % [title, total / n, times[int(n * 0.99)], 1000.0 * n / total, gpu / n, cpu / n, int(draws / n), car.global_position.x])

func _gas(on: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_W
	e.keycode = KEY_W
	e.pressed = on
	Input.parse_input_event(e)
