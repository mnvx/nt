extends Node
## Runs in the container only: saves pictures from fixed places and checks driving and walking.
## Start: godot --path game -- --shot [--drive] [--out=<folder>] [--only=<name>]

func _ready() -> void:
	var yard: Yard = get_parent()
	var out := "/tmp"
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		if a.begins_with("--only="):
			only = a.substr(7)
	if OS.get_cmdline_user_args().has("--places"):
		await _places(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--bridge"):
		await _bridge(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--stream"):
		await _stream(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--arches"):
		await _arches(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--roll"):
		await _roll(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--wild"):
		await _wild(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--drive"):
		await _drive(yard)
		get_tree().quit()
		return
	# Name, camera [east, north, height above the ground], target, time, quality.
	for s: Array in [
		["home_evening", [22, 13, 1.7], [-20, 4, 6], 2, 2],
		["home_day", [-34, 36, 5.0], [10, 2, 12], 1, 2],
		["entrance_morning", [2, 15, 1.7], [-6, 3, 2.0], 0, 2],
		["parking_day", [-37, 24, 1.8], [-8, 38, 1.0], 1, 2],
		["street_day", [-95, -32, 1.8], [-30, 42, 2.0], 1, 2],
		["garage_day", [-43, 29, 1.8], [-85, 40, 4.0], 1, 2],
		["street_night", [-60, 7, 1.8], [-10, 64, 2.0], 3, 2],
		["back_day", [-20, -40, 1.8], [30, -4, 10], 1, 2],
		["above_day", [-120, -130, 95.0], [0, 10, 0], 1, 2],
		["wall_day", [-73, -12, 1.8], [-50, 14, 1.5], 1, 2],
		["car_front", [2.6, 7.6, 1.5], [-2, 12.4, 0.6], 1, 2],
		["car_back", [-7.6, 15.2, 1.6], [-2, 12.4, 0.6], 1, 2],
		["car_night", [-7.6, 8.6, 1.4], [-2, 12.4, 0.6], 2, 2],
		["car_side", [-1.0, 6.4, 0.9], [-2, 12.4, 0.7], 1, 3],
		["slow_spot", [1100, 515, 2.5], [1200, 545, 2], 2, 2],
		["h15_a", [1046, 398, 1.8], [990, 362, 16], 1, 2],
		["h15_b", [1003, 418, 1.8], [1000, 366, 19], 1, 2],
		["h15_c", [1000, 470, 45], [998, 362, 14], 1, 2],
		["h15_d", [1080, 300, 30], [1000, 355, 14], 1, 2],
		["h15_far", [850, 560, 30], [1000, 362, 14], 1, 2],
		["h224", [55, -285, 1.8], [35, -240, 13], 1, 2],
		["h224_front", [40, -205, 9], [30, -238, 14], 1, 2],
		["h221_photo", [156, -231, 1.8], [168, -251, 3.2], 1, 2],
		["h221_door", [171, -230, 1.8], [175.5, -240.5, 1.6], 1, 2],
		["h221_yard", [84, -289, 1.8], [94.5, -307, 2.2], 1, 2],
		["h224_niche", [47, -258, 1.8], [38, -246, 17], 1, 2],
		["h221_back", [120, -345, 2.5], [101, -312, 5], 1, 2],
		["h221_above", [60, -150, 90], [140, -280, 5], 1, 2],
		["h221_night", [156, -231, 1.8], [168, -251, 3.2], 2, 2],
		["h312", [95, 45, 4], [103, 6, 14], 1, 2],
		["wall_close", [-66, 0, 1.7], [-50, 6, 1.0], 1, 2],
		["wall_yard", [-38, -6, 1.7], [-56, 8, 0.5], 1, 2],
		["bridge_day", [-935, -905, 9], [-1080, -893, 2], 1, 2],
		["bridge_road", [-960, -893, 3], [-1100, -911, 6], 0, 2],
		["mkad_day", [160, 1290, 12], [166, 1150, 2], 1, 2],
		["far_day", [30, -30, 60], [900, -700, 0], 1, 2],
		["far_night", [30, -30, 60], [900, -700, 0], 3, 2],
		["home_max", [22, 13, 1.7], [-20, 4, 6], 2, 3],
	]:
		if only != "" and not only.split(",").has(s[0]):
			continue
		yard.set_time(s[3])
		yard.set_quality(s[4])
		yard.world.load_now(Vector3(s[1][0], 0, -s[1][1]))
		yard.cam.global_position = Yard.at(s[1][0], s[1][1], s[1][2])
		yard.cam.look_at(Vector3(s[2][0], maxf(Yard.ground_y(s[2][0], -s[2][1]), -30.0) + s[2][2], -s[2][1]))
		for i in (40 if s[4] == 3 else 5):
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, s[0]])
		print("saved ", s[0])
	get_tree().quit()

func _key(k: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = on
	Input.parse_input_event(e)

func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame

func _drive(yard: Yard) -> void:
	var car := yard.car
	await _wait(2.0)
	for n: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		print("part ", n.name, " ", (car.global_transform.affine_inverse() * n.global_transform).origin.snapped(Vector3.ONE * 0.01))
	print("rest: pos ", car.global_position, " up ", car.global_basis.y.y, " speed ", car.speed)
	var w0 := yard.walker.global_position
	_key(KEY_W, true)
	await _wait(2.0)
	_key(KEY_W, false)
	print("walk 2 s: ", w0.distance_to(yard.walker.global_position), " m, on floor ", yard.walker.is_on_floor())
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.8 + Vector3.UP * 0.4
	yard.toggle_car()
	print("in car: ", yard.in_car)
	# Put the car on the street, where it has room.
	car.global_transform = Yard.street_start()
	car.linear_velocity = Vector3.ZERO
	await _wait(1.0)
	_key(KEY_W, true)
	for i in 8:
		await _wait(1.0)
		print("gas %d s: %.0f km/h x=%.1f z=%.1f up=%.3f nose %.1f deg, road %.1f deg" % [i + 1, car.speed * 3.6, car.global_position.x, car.global_position.z, car.global_basis.y.y, rad_to_deg(asin(car.global_basis.z.y)), _slope(car)])
		if car.global_position.x > 0:
			break
		print("   heading %.1f deg" % rad_to_deg(car.global_rotation.y))
	var yaw0 := car.global_rotation.y
	_key(KEY_A, true)
	await _wait(0.5)
	_key(KEY_A, false)
	print("steer left 0.5 s: yaw change %.1f deg, up=%.3f, %.0f km/h" % [rad_to_deg(angle_difference(yaw0, car.global_rotation.y)), car.global_basis.y.y, car.speed * 3.6])
	_key(KEY_W, false)
	_key(KEY_S, true)
	var t := 0.0
	var from := car.global_position
	var v0 := car.speed
	while car.speed > 0.5 and t < 8.0:
		await _wait(0.1)
		t += 0.1
	print("brake from %.0f km/h: %.1f s, %.1f m" % [v0 * 3.6, t, from.distance_to(car.global_position)])
	_key(KEY_S, false)
	_key(KEY_SPACE, true)
	await _wait(0.5)
	var p := car.global_position
	await _wait(3.0)
	print("handbrake on slope: slid ", p.distance_to(car.global_position), " m")
	_key(KEY_SPACE, false)

## Flies over the map at 30 m/s and checks that the ground is always ready and frames stay short.
func _stream(yard: Yard) -> void:
	var p := Vector3(0, 0, 0)
	var late := 0
	var worst := 0.0
	var t := 0.0
	var frames := 0
	var over := 0
	yard.world.slowest = 0.0
	while t < 40.0:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		p += Vector3(0.6, 0, 0.8) * 30.0 * d
		var from := Time.get_ticks_usec()
		yard.world.update(p)
		var cost := (Time.get_ticks_usec() - from) / 1000.0 + yard.world.slowest
		yard.world.slowest = 0.0
		worst = maxf(worst, cost)
		over += int(cost > 6.0)
		frames += 1
		if not yard.world.ready_at(p):
			late += 1
	print("stream %d m: frames %d, ground missing %d, longest work %.1f ms, over 6 ms %d, tiles %d, far %d, memory %d MB" % [int(p.length()), frames, late, worst, over, World.tiles.size(), yard.world._far.size(), OS.get_static_memory_usage() / 1000000])

## Loads 40 random places and compares the ground numbers with what a ray hits.
func _places(yard: Yard) -> void:
	seed(5)
	var bad := 0
	var empty := 0
	var longest := 0
	yard.set_physics_process(false)
	for i in 40:
		var a := randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * sqrt(randf()) * 4800.0
		var t := Time.get_ticks_msec()
		yard.world.load_now(p)
		longest = maxi(longest, Time.get_ticks_msec() - t)
		await get_tree().physics_frame
		await get_tree().physics_frame
		if not World.tiles.has(World.key_of(p)):
			empty += 1
			continue
		for k in 25:
			var q := p + Vector3(randf_range(-90, 90), 0, randf_range(-90, 90))
			var y := Yard.ground_y(q.x, q.z)
			if y < -1000.0:
				continue
			var hit := yard.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x, y + 0.4, q.z), Vector3(q.x, y - 3.0, q.z)))
			if hit.is_empty() or absf(hit.position.y - y) > 0.3:
				bad += 1
	print("places: 40, not loaded %d, bad ground points %d of 1000, longest full load %d ms, memory %d MB" % [empty, bad, longest, OS.get_static_memory_usage() / 1000000])

## Drives over a real bridge (Salomei Neris street) and prints the height profile.
func _bridge(yard: Yard) -> void:
	var line := [Vector2(-880, -893), Vector2(-934, -894), Vector2(-992, -895), Vector2(-1021, -899), Vector2(-1107, -910), Vector2(-1150, -916)]
	yard.world.load_now(Vector3(-880, 0, 893))
	yard.set_physics_process(false)
	var car := yard.car
	car.global_transform = Transform3D(Basis(Vector3.UP, -PI / 2), Yard.at(-880, -893, 0.6))
	car.linear_velocity = Vector3(-12, 0, 0)
	car.driven = false
	car.set_physics_process(false)
	var text := ""
	var drop := 0.0
	for f in 120 * 24:
		await get_tree().physics_frame
		var p := car.global_position
		if f % 30 == 0:
			yard.world.load_now(p)
		var i := 0
		while i < line.size() - 1 and line[i].x > p.x - 9.0:
			i += 1
		var to: Vector2 = line[i] - Vector2(p.x, -p.z)
		var want := atan2(to.x, -to.y)
		car.steering = clampf(wrapf(want - atan2(car.global_basis.z.x, car.global_basis.z.z), -PI, PI) * 1.2, -0.4, 0.4)
		car.brake = 0.0
		car.engine_force = 900.0 if car.linear_velocity.length() < 13.0 else 0.0
		drop = minf(drop, car.linear_velocity.y)
		if f % 120 == 0:
			text += "(%d,%d) y=%.1f ground=%.1f; " % [p.x, -p.z, p.y, Yard.ground_y(p.x, p.z)]
		if p.x < -1140:
			break
	print("bridge: ", text, " fastest fall %.1f m/s, up %.2f" % [drop, car.global_basis.y.y])

func _slope(car: Car) -> float:
	var a := car.global_position + car.global_basis.z * 1.3
	var b := car.global_position - car.global_basis.z * 1.3
	return rad_to_deg(atan((Yard.ground_y(a.x, a.z) - Yard.ground_y(b.x, b.z)) / 2.6))

func _lean(car: Car) -> float:
	return rad_to_deg(acos(clampf(car.global_basis.y.y, -1.0, 1.0)))

## Turns at different speeds on a flat plate high above the city, then slides sideways into a curb.
func _roll(yard: Yard) -> void:
	yard.set_physics_process(false)
	yard.car.set_physics_process(false)
	var plate := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	plate.add_child(shape)
	plate.position.y = 500.0
	yard.add_child(plate)
	for kmh: int in [20, 40, 60, 80, 100, 120]:
		for how: String in ["straight", "hold", "tap", "snake", "handbrake", "curb"]:
			var car := Car.new()
			yard.add_child(car)
			car.global_position = Vector3(0, 500.1, 0)
			car.driven = true
			await _wait(1.0)
			car.linear_velocity = Vector3(0, 0, kmh / 3.6)
			var curb: StaticBody3D = null
			if how == "curb":
				curb = StaticBody3D.new()
				var c := CollisionShape3D.new()
				var b := BoxShape3D.new()
				b.size = Vector3(100, 0.3, 2000)
				c.shape = b
				curb.add_child(c)
				yard.add_child(curb)
				curb.global_position = Vector3(51.0, 500.0, 0)
				car.linear_velocity = Vector3(kmh / 3.6 * 0.4, 0, kmh / 3.6 * 0.9)
			var worst := 0.0
			var side := 0.0
			var up_wheels := 0
			var yaw := 0.0
			var last := car.global_rotation.y
			_key(KEY_W, true)
			for i in 60 * 4:
				var k := i / 60.0
				var left := how == "hold" or (how == "tap" and k < 0.3) or (how == "snake" and int(k / 0.6) % 2 == 0) or how == "handbrake"
				var right := how == "snake" and not left
				_key(KEY_A, left)
				_key(KEY_D, right)
				_key(KEY_SPACE, how == "handbrake" and k > 0.5 and k < 1.5)
				var v := car.linear_velocity
				await get_tree().physics_frame
				await get_tree().physics_frame
				side = maxf(side, absf((car.linear_velocity - v).dot(car.global_basis.x)) * 60.0 / 9.8)
				worst = maxf(worst, _lean(car))
				yaw += absf(angle_difference(last, car.global_rotation.y))
				last = car.global_rotation.y
				var air := 0
				for w in car._wheels:
					air += int(not w.is_in_contact())
				up_wheels += int(air >= 2)
			for key: Key in [KEY_W, KEY_A, KEY_D, KEY_SPACE]:
				_key(key, false)
			print("roll %3d km/h %-9s lean %5.1f deg, at the end %4.1f, side %.2f g, turned %4.0f deg, end %3.0f km/h, two wheels up %3.0f%%%s" % [kmh, how, worst, _lean(car), side, rad_to_deg(yaw), car.speed * 3.6, up_wheels / 2.4, "  ROLLED OVER" if worst > 60.0 else ""])
			car.queue_free()
			if curb:
				curb.queue_free()
			await get_tree().physics_frame

## Presses random driving keys on the real streets. --seed=N gives another drive.
func _wild(yard: Yard) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))
	var car := yard.car
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.8 + Vector3.UP * 0.4
	yard.toggle_car()
	car.global_transform = Yard.street_start()
	var over := 0
	var worst := 0.0
	var fastest := 0.0
	var stuck := 0.0
	var turn := 0
	for i in 360:
		if i % 2 == 0:
			turn = randi_range(-1, 1)
		_key(KEY_W, randf() < 0.85)
		_key(KEY_A, turn > 0)
		_key(KEY_D, turn < 0)
		_key(KEY_SPACE, randf() < 0.05)
		var before := car.speed
		var top := 0.0
		for k in 30:
			await get_tree().physics_frame
			top = maxf(top, _lean(car))
		yard.world.load_now(car.global_position)
		worst = maxf(worst, top)
		fastest = maxf(fastest, car.speed)
		stuck = stuck + 0.25 if absf(car.speed) < 1.0 else 0.0
		if top > 60.0:
			over += 1
			print("wild ROLLED OVER at %d,%d, %.0f km/h, turn %d" % [car.global_position.x, -car.global_position.z, before * 3.6, turn])
		if top > 60.0 or stuck > 2.0:
			car.global_transform = Yard.street_start()
			car.linear_velocity = Vector3.ZERO
			car.angular_velocity = Vector3.ZERO
			yard.world.load_now(car.global_position)
			stuck = 0.0
	print("wild 90 s: rolled over %d, worst lean %.1f deg, fastest %.0f km/h" % [over, worst, fastest * 3.6])

## Drives through both passages of 22 k1 in both directions, and checks that the wall next to them is solid.
func _arches(yard: Yard) -> void:
	yard.set_physics_process(false)
	var car := yard.car
	car.set_physics_process(false)
	for e: Array in [["east", Vector2(167.3, -246.7), Vector2(176.05, -258.7), 0.0], ["west", Vector2(88.9, -301.1), Vector2(99.75, -311.8), 0.0], ["wall", Vector2(161.0, -251.1), Vector2(169.8, -263.1), 0.0]]:
		for back: bool in [false, true]:
			var a: Vector2 = e[2] if back else e[1]
			var b: Vector2 = e[1] if back else e[2]
			var dir := (b - a).normalized()
			var from := a - dir * 6.0
			yard.world.load_now(Vector3(from.x, 0, -from.y))
			await _wait(0.1)
			car.global_transform = Transform3D(Basis.looking_at(Vector3(-dir.x, 0, dir.y)), Yard.at(from.x, from.y, 0.4))
			car.linear_velocity = Vector3.ZERO
			car.angular_velocity = Vector3.ZERO
			car.reset_physics_interpolation()
			await _wait(0.5)
			var text := ""
			for i in 60 * 7:
				car.engine_force = 1200.0 if car.linear_velocity.length() < 5.0 else 0.0
				await get_tree().physics_frame
				await get_tree().physics_frame
				if i % 60 == 0:
					text += " %.2f" % (car.global_position.y - Yard.ground_y(car.global_position.x, car.global_position.z))
			var went := (Vector2(car.global_position.x, -car.global_position.z) - from).dot(dir)
			print("arch %s%s: went %.1f m of %.1f, height over ground%s, up %.2f" % [e[0], " back" if back else "", went, a.distance_to(b) + 6.0, text, car.global_basis.y.y])
