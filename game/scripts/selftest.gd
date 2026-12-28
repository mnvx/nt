extends Node
## Runs in the container only: saves pictures from fixed places and checks driving and walking.
## Start: godot --path game -- --shot [--drive] [--out=<folder>] [--only=<name>]

## The same for Chekhov.
const CHEKHOV := [
	["c_start", [-30.5, -4.5, 2.2], [0, 0, 5.0], 1, 2],
	["c_car", [-20.5, -7.5, 1.7], [-22.8, -3.3, 0.7], 1, 2],
	["c_stele", [-9, -1.5, 1.7], [0, 0, 7.0], 1, 2],
	["c_stele_back", [12, 9, 1.7], [0, 0, 7.0], 0, 2],
	["c_above", [-60, -50, 45], [0, 10, 0], 1, 2],
	["c_night", [-30.5, -4.5, 2.2], [0, 0, 5.0], 3, 2],
	["c_52", [205, 215, 2.0], [185, 185, 7], 1, 2],
	["c_52_back", [165, 150, 3.0], [181, 180, 7], 1, 2],
	["c_52_above", [230, 250, 40], [185, 190, 3], 1, 2],
	["c_49", [-370, 165, 2.0], [-350, 180, 7], 1, 2],
	["c_49_back", [-310, 200, 2.0], [-338, 182, 7], 1, 2],
	["c_mud", [170, 163, 1.9], [178, 171, 0.0], 1, 2],
	["c_ruts", [177, 175.5, 1.5], [173, 178, 0.0], 1, 2],
	["c_hit", [92, -188, 2.0], [99, -202, 0.5], 1, 2],
	["c_lot", [-14, -22, 12], [-24, 2, 0], 1, 2],
	["c_ruts2", [172, 166, 5.0], [178, 175, 0.0], 1, 2],
	["c_order", [-9, -4, 9.5], [0, 0, 12.6], 1, 2],
	["c_36", [-60, 140, 2.0], [-86, 160, 6], 1, 2],
	["c_school8", [320, 185, 2.0], [280, 200, 6], 1, 2],
	["c_school8_above", [330, 150, 50], [265, 210, 3], 1, 2],
	["c_school9", [-130, 560, 2.0], [-170, 590, 5], 1, 2],
	["c_porch8", [300, 185, 1.8], [287, 204, 2], 1, 2],
	["c_porch9", [-147, 575, 1.8], [-170, 590, 2], 1, 2],
	["c_school9_above", [-260, 520, 60], [-190, 610, 3], 1, 2],
	["c_obelisk", [-448, 766, 1.7], [-439, 780, 5], 1, 2],
	["c_tower", [88, 192, 1.8], [61, 167, 12], 1, 2],
	["c_fountain", [28, 58, 2.2], [40, 64.5, 0.5], 1, 2],
	["c_street", [66, -143, 2.0], [130, -252, 3], 1, 2],
	["c_village", [-300, -250, 30], [-450, -350, 0], 1, 2],
	["b_town", [-15.8, 0.7, 1.7], [-14.5, 6.2, 1.6], 1, 2],
	["b_town2", [-78.0, 92.9, 1.7], [-83.2, 95.6, 1.6], 1, 2],
	["s_town", [2055, -850, 1.7], [2059, -833, 4.2], 1, 2],
	["s_town2", [-291, 490, 1.7], [-284, 478, 2.4], 1, 2],
	["s_simf", [2052, -862, 1.7], [2059, -825, 3.5], 2, 2],
	["r_cross", [240, -441, 2.2], [247, -463, 0.2], 1, 2],
	["r_close", [251, -458, 1.5], [245, -464, 0.0], 1, 2],
	["r_side", [228, -462, 1.7], [250, -464, 0.0], 1, 2],
	["r_track", [215, -462, 1.7], [190, -470, 0.3], 1, 2],
	["r_above", [225, -440, 22], [250, -466, 0], 1, 2],
	["r_cross2", [-645, -412, 2.0], [-650, -437, 0.2], 1, 2],
	["r_yard", [-240, -430, 14], [-265, -460, 0], 1, 2],
	["r_night", [240, -441, 2.2], [247, -463, 0.2], 2, 2],
	["c_far", [30, -30, 80], [-900, 700, 0], 1, 2],
]

var kind := "lada"

func _ready() -> void:
	var yard: Yard = get_parent()
	var out := "/tmp"
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		if a.begins_with("--only="):
			only = a.substr(7)
		if a.begins_with("--car="):      # the same checks for another car
			kind = a.substr(6)
	for c in yard.cars:
		if c.kind == kind:
			yard.car = c
	if OS.get_cmdline_user_args().has("--cars"):
		await _cars(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--shop"):
		await _shop(yard)
		get_tree().quit()
		return
	for a in OS.get_cmdline_user_args():
		if a == "--bells":
			await _bells(yard)
			get_tree().quit()
			return
		if a.begins_with("--home="):
			var q := a.get_slice("=", 1).split(",")
			await _home(yard, Vector2(float(q[0]), float(q[1])))
			get_tree().quit()
			return
		if a.begins_with("--flat"):
			var q := a.get_slice("=", 1).split(",") if a.contains("=") else PackedStringArray()
			if q.size() > 2:                  # --flat=<east>,<north>,<side>: the entrance nearest to this place
				ENTRANCES["here"] = [float(q[0]), float(q[1])]
				await _flat(yard, ENTRANCES.keys().find("here"), int(q[2]))
			else:
				await _flat(yard, int(q[0]) if q.size() > 0 else ENTRANCES.keys().find("c9"), int(q[1]) if q.size() > 1 else 0)
			get_tree().quit()
			return
		if a.begins_with("--lift"):
			await _lift(yard, int(a.get_slice("=", 1)) if a.contains("=") else ENTRANCES.keys().find("c9"))
			get_tree().quit()
			return
		if a.begins_with("--stairs"):
			await _stairs(yard, int(a.get_slice("=", 1)) if a.contains("=") else 0)
			get_tree().quit()
			return
	if only.begins_with("in_"):
		await _rooms(yard, out, only)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--places"):
		await _places(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--sound"):
		await _sound(yard)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--rails"):
		await _crossings(yard)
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
	if OS.get_cmdline_user_args().has("--park"):
		await _park(yard)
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
	if OS.get_cmdline_user_args().has("--map"):
		await _map(yard, out)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--roads"):
		await _roads(yard, out, only)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--look"):
		await _look(yard, out, only)
		get_tree().quit()
		return
	# Name, camera [east, north, height above the ground], target, time, quality.
	for s: Array in CHEKHOV if World.city == "chekhov" else _any_city() if World.city != "moscow" else [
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
		["start", [-15.4, 16.0, 1.7], [-18.5, 18.6, 0.8], 1, 2],
		["start_row", [-9, 8, 5], [-24, 17, 0.5], 1, 2],
		["cars_nose", [-17, 9.5, 2.0], [-21.5, 17.5, 0.6], 1, 2],
		["cars_tail", [-20, 27, 2.2], [-21.3, 18.6, 0.6], 1, 2],
		["cars_night", [-17, 9.5, 2.0], [-21.5, 17.5, 0.6], 2, 2],
		["car_front", [-14.6, 13.0, 1.5], [-18.5, 18.6, 0.6], 1, 2],
		["car_back", [-15.5, 24.4, 1.6], [-18.5, 18.6, 0.6], 1, 2],
		["car_night", [-20.0, 11.6, 1.4], [-18.5, 18.6, 0.6], 2, 2],
		["car_side", [-12.6, 17.3, 0.9], [-18.5, 18.6, 0.7], 1, 3],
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
		["vl35", [-38, -60, 1.7], [-54, -43, 17], 1, 2],
		["vl35_back", [-105, -62, 1.8], [-66, -42, 18], 1, 2],
		["vl31", [75, 40, 1.8], [55, 66, 18], 1, 2],
		["vl39", [-140, -190, 1.8], [-162, -170, 17], 1, 2],
		["vl42", [-172, -301, 1.9], [-222, -372, 15], 1, 2],
		["vl42_far", [-150, -270, 30], [-225, -370, 20], 1, 2],
		["vl42_yard", [-180, -425, 1.8], [-204, -382, 25], 1, 2],
		["vl44", [-104, -330, 1.9], [-109, -352, 3.6], 1, 2],
		["shop_door", [-107.5, -349, 3.0], [-113.0, -356.5, 2.6], 1, 2],
		["shop_step", [-109.6, -351.6, 3.0], [-112.3, -355.4, 1.35], 1, 2],
		["shop_in", [-112.9, -355.4, 3.1], [-121.0, -368.2, 2.6], 1, 2],
		["shop_far", [-126.6, -371.2, 3.1], [-113.0, -368.0, 2.6], 1, 2],
		["shop_bread", [-113.8, -363.0, 3.0], [-116.2, -369.6, 2.4], 1, 2],
		["shop_tills", [-114.0, -362.5, 3.2], [-103.8, -361.0, 2.6], 1, 2],
		["shop_night", [-112.9, -355.4, 3.1], [-121.0, -368.2, 2.6], 3, 2],
		["vl44_night", [-104, -334, 1.9], [-111, -352, 3.0], 3, 2],
		["vl44_side", [-131, -340, 1.8], [-118, -358, 2.8], 1, 2],
		["vl44_fence", [-70, -357, 1.8], [-94, -361, 2.4], 1, 2],
		["vl38", [-243, -350, 1.8], [-300, -365, 22], 1, 2],
		["vl38_back", [-330, -300, 25], [-280, -350, 18], 1, 2],
		["row_tail", [-29, 10, 0.9], [-32, 15.5, 0.6], 1, 2],
		["row_nose", [-29, 25, 1.0], [-32, 17, 0.6], 1, 2],
		["lot_east", [6, 46, 2.2], [13, 54, -2.5], 1, 2],
		["lot_above", [-5, 25, 22], [2, 52, -3], 1, 2],
		["path_33k1", [87.4, -17.6, 1.9], [92.6, -47, 1.9], 1, 2],
		["path_back", [101, -90, 1.8], [94, -52, 2.2], 1, 2],
		["path_above", [72, -20, 32], [100, -68, 0], 1, 2],
		["ravine", [-262, -95, 2.0], [-300, -115, 0], 1, 2],
		["ravine_in", [-296, -95, 1.8], [-330, -150, 4], 1, 2],
		["ravine_above", [-180, -60, 60], [-330, -130, -5], 1, 2],
		["wall_close", [-66, 0, 1.7], [-50, 6, 1.0], 1, 2],
		["wall_yard", [-38, -6, 1.7], [-56, 8, 0.5], 1, 2],
		["bridge_day", [-935, -905, 9], [-1080, -893, 2], 1, 2],
		["bridge_road", [-960, -893, 3], [-1100, -911, 6], 0, 2],
		["mkad_day", [160, 1290, 12], [166, 1150, 2], 1, 2],
		["far_day", [30, -30, 60], [900, -700, 0], 1, 2],
		["far_night", [30, -30, 60], [900, -700, 0], 3, 2],
		["b_one", [-50.0, 17.1, 1.7], [-43.5, 15.4, 1.6], 1, 2],
		["b_two", [-144.1, -78.7, 1.7], [-141.9, -71.2, 1.6], 1, 2],
		["b_sign", [163.7, -348.0, 1.7], [159.6, -348.4, 1.6], 1, 2],
		["b_eve", [209.0, -319.2, 1.7], [209.6, -327.2, 1.6], 2, 2],
		["s_near", [77, -417, 1.7], [68, -429, 2.6], 1, 2],
		["s_top", [74, -440, 1.7], [68.5, -429.5, 2.4], 1, 2],
		["s_wide", [693, -180, 1.7], [675, -180, 4], 1, 2],
		["s_eve", [700, -181, 1.7], [672, -183, 3.5], 2, 2],
		["t_cross", [1247, -3409, 2.2], [1255, -3392, 0.2], 1, 2],
		["t_above", [1235, -3400, 25], [1260, -3390, 0], 1, 2],
		["t_tram", [2787, -2660, 9], [2787, -2732, 2], 1, 2],
		["t_canal", [3300, 3215, 22], [3341, 3300, 6], 1, 2],
		["t_metro", [-268, -3090, 8], [-254, -3132, 4], 1, 2],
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

## Pictures of a city that make city has made: around its start, and any others from --view=name,east,north,up,east,north,up,time
func _any_city() -> Array:
	var c: Array = World.spec["cars"][0]["at"]
	var w: Array = World.spec["walker"]["at"]
	var a: Array = World.spec["street"]["at"]
	var e: Array = World.spec["street"]["to"]
	var list := [["start", [w[0], w[1], 2.0], [c[0], c[1], 1.0], 1, 2], ["street", [a[0], a[1], 1.7], [e[0], e[1], 3.0], 1, 2], ["street_eve", [a[0], a[1], 1.7], [e[0], e[1], 3.0], 2, 2], ["street_night", [e[0], e[1], 1.7], [a[0], a[1], 3.0], 3, 2], ["above", [w[0] - 60, w[1] - 60, 45], [w[0] + 40, w[1] + 40, 5], 1, 2]]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			var v := arg.substr(7).split(",")
			list.append([v[0], [float(v[1]), float(v[2]), float(v[3])], [float(v[4]), float(v[5]), float(v[6])], int(v[7]), 2])
	return list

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
	print("start: car north-east %.2f, %.2f, nose %.1f deg from the house wall, wheels on ground %d, walker %.1f m away" % [car.global_position.x, -car.global_position.z, rad_to_deg(absf(Vector3(89.8, 0, -17.8).normalized().angle_to(car.global_basis.z))), car._wheels.filter(func(w: VehicleWheel3D) -> bool: return w.is_in_contact()).size(), yard.walker.global_position.distance_to(car.global_position)])
	print("rest: pos ", car.global_position, " up ", car.global_basis.y.y, " speed ", car.speed)
	var w0 := yard.walker.global_position
	_key(KEY_W, true)
	await _wait(2.0)
	_key(KEY_W, false)
	print("walk 2 s: ", w0.distance_to(yard.walker.global_position), " m, on floor ", yard.walker.is_on_floor())
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.3 + Vector3.UP * 0.4
	yard.toggle_car()
	print("in car: ", yard.in_car)
	# Put the car on the street, where it has room.
	car.global_transform = Yard.street_start()
	car.linear_velocity = Vector3.ZERO
	await _wait(1.0)
	_key(KEY_W, true)
	for i in 8:
		await _wait(1.0)
		yard.world.load_now(car.global_position)      # the game itself does not load tiles in this mode
		print("gas %d s: %.0f km/h x=%.1f z=%.1f up=%.3f nose %.1f deg, road %.1f deg" % [i + 1, car.speed * 3.6, car.global_position.x, car.global_position.z, car.global_basis.y.y, rad_to_deg(asin(car.global_basis.z.y)), _slope(car)])
		if World.city == "moscow" and car.global_position.x > 0:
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

## Drives each car with the sound on and writes what is heard to user://sound_<kind>.wav. Start it without --fixed-fps.
func _sound(yard: Yard) -> void:
	yard.add_sound()
	var s: Node = yard.sound
	await _wait(1.0)
	var tape := AudioEffectRecord.new()
	AudioServer.add_bus_effect(0, tape)
	for c in yard.cars:
		yard.walker.global_position = c.global_position + c.global_basis.x * 1.3 + Vector3.UP * 0.4
		tape.set_recording_active(true)
		var zero := Time.get_ticks_msec()
		var note := func(what: String) -> void: print("sound %s %5.2f s %-9s %3.0f km/h gear %d rpm %4.0f shifts %d crashes %d squeal %.2f" % [c.kind, (Time.get_ticks_msec() - zero) / 1000.0, what, c.speed * 3.6, s.gear, s.rpm, s.shifts, s.crashes, db_to_linear(s._squeal.volume_db) if s._squeal.playing else 0.0])
		yard.toggle_car()
		note.call("sit")
		await _wait(2.5)
		note.call("idle")
		c.global_transform = Yard.street_start()
		c.linear_velocity = Vector3.ZERO
		s._last = Vector3.ZERO
		await _wait(0.8)
		_key(KEY_W, true)
		var gear: int = s.gear
		for i in 900:
			await get_tree().physics_frame
			if i % 60 == 0:
				yard.world.load_now(c.global_position)
			if s.gear != gear:
				gear = s.gear
				note.call("shift")
		_key(KEY_W, false)
		note.call("gas off")
		await _wait(0.5)
		note.call("coast")
		_key(KEY_S, true)
		await _wait(0.7)
		note.call("brake")
		while c.speed > 0.6:
			await get_tree().physics_frame
		_key(KEY_S, false)
		note.call("stands")
		await _wait(0.6)
		_key(KEY_G, true)
		note.call("horn")
		await _wait(0.8)
		_key(KEY_G, false)
		await _wait(0.4)
		# Into the nearest wall: slowly, then fast.
		for v: float in [2.0, 13.0]:
			var o := c.global_position + Vector3.UP * 0.6
			var best := {}
			for r: float in [40.0, 90.0]:
				for i in 24:
					var d := Vector3(sin(i * TAU / 24), 0, cos(i * TAU / 24))
					var ask := PhysicsRayQueryParameters3D.create(o, o + d * r)
					ask.exclude = [c.get_rid()]
					var hit := c.get_world_3d().direct_space_state.intersect_ray(ask)
					if hit and absf(hit.normal.y) < 0.2 and hit.normal.dot(d) < -0.7 and (best.is_empty() or hit.position.distance_to(o) < best.position.distance_to(o)):
						best = hit
				if best:
					break
			if best.is_empty():
				print("sound: no wall here")
				break
			var n: Vector3 = Vector3(best.normal.x, 0, best.normal.z).normalized()
			var from: Vector3 = best.position + n * (3.4 + v * 0.35)
			from.y = Yard.ground_y(from.x, from.z) + 0.05
			c.global_transform = Transform3D(Basis(Vector3.UP, atan2(-n.x, -n.z)), from)
			c.angular_velocity = Vector3.ZERO
			c.linear_velocity = -n * v
			s._last = c.linear_velocity
			var had: int = s.crashes
			for i in 240:
				await get_tree().physics_frame
				if s.crashes > had:
					note.call("crash")
					break
			await _wait(2.0)
		note.call("before out")
		c.linear_velocity = Vector3.ZERO
		await _wait(0.2)
		yard.toggle_car()
		note.call("out")
		await _wait(1.2)
		tape.set_recording_active(false)
		tape.get_recording().save_to_wav("user://sound_%s.wav" % c.kind)
		print("sound %s: got out %s, still sounding %s" % [c.kind, not yard.in_car, s.get_children().any(func(p: AudioStreamPlayer) -> bool: return p.playing)])

## Places where a road crosses rails: [east, north, direction of the road].
const CROSSINGS := {"chekhov": [[246.5, -462.6, 0.477, -0.879], [-649.2, -435.4, -0.166, -0.986]], "moscow": [[1254.2, -3393.7, 0.406, 0.914], [1872.4, -2772.2, -0.995, 0.103, -1]]}

## Drives over every crossing slowly and fast, and once along the open track to the side: over the rails without a road.
func _crossings(yard: Yard) -> void:
	var car := yard.car
	await _wait(1.0)
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.3 + Vector3.UP * 0.4
	yard.toggle_car()
	for q: Array in CROSSINGS.get(World.city, []):
		var d := Vector3(q[2], 0, -q[3]).normalized()
		var o := Vector3(q[0], 0, -q[1])
		yard.world.load_now(o)
		for run: Array in [[10.0, 0.0], [40.0, 0.0], [70.0, 0.0], [15.0, 16.0]]:
			var side := Vector3.UP.cross(d) * float(run[1]) * float(q[4] if q.size() > 4 else 1)
			var from := o - d * (22.0 if run[1] == 0.0 else 9.0) + side
			from.y = Yard.ground_y(from.x, from.z) + 0.45
			car.global_transform = Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)), from)
			car.angular_velocity = Vector3.ZERO
			car.linear_velocity = Vector3.ZERO
			await _wait(0.6)
			var v: float = run[0] / 3.6
			car.linear_velocity = car.global_basis.z * v
			var least := 999.0
			var lean := 1.0
			var jump := 0.0
			var tilt := 0.0
			var t := 0.0
			_key(KEY_W, true)
			while t < 12.0 and (car.global_position - from).dot(d) < (44.0 if run[1] == 0.0 else 18.0):
				_key(KEY_W, car.speed < v)
				await get_tree().physics_frame
				t += get_physics_process_delta_time()
				least = minf(least, car.speed)
				lean = minf(lean, car.global_basis.y.y)
				tilt = maxf(tilt, absf(car.angular_velocity.dot(car.global_basis.x)))
				jump = maxf(jump, car.global_position.y - Yard.ground_y(car.global_position.x, car.global_position.z))
			_key(KEY_W, false)
			var gone := (car.global_position - from).dot(d)
			print("rails (%.0f, %.0f) %s at %.0f km/h: %s, went %.0f m in %.1f s, slowest %.0f km/h, up %.3f, nods %.2f rad/s, highest over ground %.2f m" % [q[0], q[1], "crossing" if run[1] == 0.0 else "open track", run[0], "OK" if gone > 17.0 and lean > 0.85 else "ERROR", gone, t, least * 3.6, lean, tilt, jump])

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

## Walks up the stairs of the shop at Latsisa 44, through its doors and back.
func _shop(yard: Yard) -> void:
	yard.world.load_now(Vector3(-111, 0, 352))
	var shops := yard.world.find_children("*", "Shop", true, false)
	if shops.is_empty():
		print("shop ERROR: not found")
		return
	var s: Shop = shops[0]
	var w := yard.walker
	var from := Time.get_ticks_msec()
	var again := Shop.make(yard.mats, {"y": 0.0, "walls": [{"a": [0, 0], "b": [1, 0]}]})
	var corners := 0
	for mi: MeshInstance3D in again.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			corners += mi.mesh.surface_get_array_index_len(i)
	print("shop: takes %d ms to make, %d triangles" % [Time.get_ticks_msec() - from, corners / 3])
	again.free()
	print("shop: made in the scene, %d solid parts, doors %.2f" % [s._body.get_child_count(), s.open])
	w.global_position = s.to_global(Vector3(21.5, -1.2, 1.1))
	w.velocity = Vector3.ZERO
	for q: Array in [["landing", Vector3(14.7, 0, 1.1)], ["doors", Vector3(14.7, 0, -1.6)], ["hall", Vector3(14.9, 0, -4)], ["aisle", Vector3(15.3, 0, -14)], ["milk", Vector3(14.2, 0, -28.2)], ["left aisle", Vector3(1.4, 0, -28)], ["fruit", Vector3(4.2, 0, -12.5)], ["tills", Vector3(4.2, 0, -7)], ["around the bottles", Vector3(10.2, 0, -6.35)], ["back in the hall", Vector3(14.9, 0, -5.5)], ["out", Vector3(14.7, 0, 1.1)], ["down", Vector3(8.0, -1.4, 1.1)]]:
		var to: Vector3 = q[1]
		var t := 0.0
		var key := InputEventKey.new()
		key.physical_keycode = KEY_W
		key.pressed = true
		Input.parse_input_event(key)
		while t < 25.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			var d := s.to_global(to) - w.global_position
			d.y = 0.0
			if d.length() < 0.35:
				break
			w.rotation.y = atan2(-d.x, -d.z)
		var p := s.to_local(w.global_position)
		print("shop %s: %s after %.1f s at (%.1f, %.2f, %.1f), doors %.2f" % [q[0], "OK" if Vector2(p.x - to.x, p.z - to.z).length() < 0.5 else "ERROR stuck", t, p.x, p.y, p.z, s.open])
	print("shop doors after leaving: %.2f" % s.open)

## Places near entrances, [east, north]: 33 k1, 22 k4, 22 k1, 15 k1, 35, a tower, 38 k1, 42, a house with 5 floors, rare shapes.
var ENTRANCES := {"home": [-6, 9], "h224": [26, -236], "h221": [177, -240], "h15": [1019, 375], "vl35": [-57, -46], "tower": [265, -332], "vl38": [-231, -293], "vl42": [-225, -449],
	"five": [-572, -1830], "mirror": [-4004, -1001], "left": [-3807, -831], "right": [-2681, -2185], "mirror_right": [-4008, -1683],
	"c52": [185, 185], "c49": [-343, 181], "c36": [-86, 160], "c9": [185, 363]}         # the last ones are in Chekhov: 52, 49, 4 floors, 9 floors

func _entrance(yard: Yard, name: String) -> Stairs:
	var p := Vector3(ENTRANCES[name][0], 0, -ENTRANCES[name][1])
	yard.world.load_now(p)
	var best: Stairs = null
	for s in Stairs.all:
		var a := Vector2(s.global_position.x - p.x, s.global_position.z - p.z).length()
		if best == null or a < Vector2(best.global_position.x - p.x, best.global_position.z - p.z).length():
			best = s
	return best

## Opens a door with the key E, goes up to the last floor, down again and out.
func _stairs(yard: Yard, number: int) -> void:
	var name: String = ENTRANCES.keys()[number]
	var w := yard.walker
	var s := _entrance(yard, name)
	var side := -1.0 if s.flip else 1.0
	w.global_position = s.to_global(Vector3(0, 0.1, 2.0))
	w.velocity = Vector3.ZERO
	var fails := []
	var go := func(x: float, z: float) -> bool:
		if fails.size() > 4:
			return false
		var to := s.to_global(Vector3(x * side, 0, z))
		var t := 0.0
		for k: Key in [KEY_W, KEY_SHIFT]:
			_key(k, true)
		while t < 8.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			var d := to - w.global_position
			d.y = 0.0
			if d.length() < 0.25:
				return true
			w.rotation.y = atan2(-d.x, -d.z)
		var at := s.to_local(w.global_position)
		fails.append(z)
		print("stairs %s stopped at (%.2f, %.2f, %.2f) on the way to (%.2f, %.2f)" % [name, at.x, at.y, at.z, x * side, z])
		return false
	var used := OS.get_static_memory_usage()
	while not s.is_ready():
		await get_tree().physics_frame
	# A shut door must hold.
	await go.call(0.0, -1.5)
	var p := s.to_local(w.global_position)
	print("stairs %s: %s, door shut, z %.2f, y %.2f, floors %d, look %d" % [name, "OK" if p.z > 0.2 else "ERROR went through", p.z, p.y, s.levels, s.look])
	yard.use()
	for i in 150:
		_key(KEY_W, false)
		await get_tree().physics_frame
	print("stairs %s: door %.2f, ready %s, %d staircases, %.1f MB more, %d meshes" % [name, s.open, s.is_ready(), Stairs.all.filter(func(q: Stairs) -> bool: return q.inside != null).size(), (OS.get_static_memory_usage() - used) / 1e6, Stairs._meshes.size()])
	var bad := 0
	var n := s._f.size()
	for q: Array in [[0.0, -1.0], [0.0, -3.0], [0.0, -4.9]]:
		if not await go.call(q[0], q[1]):
			bad += 1
	var log := ""
	for i in range(0, n):
		p = s.to_local(w.global_position)
		log += "%.2f " % p.y
		if absf(p.y - s._f[i]) > 0.1:
			bad += 1
			log += "(must be %.2f) " % s._f[i]
		if i < n - 1:
			for q: Array in [[0.3, s._start(i) - 0.7], [1.44, s._start(i) - 0.6], [1.44, -1.05], [0.0, -1.05], [0.0, -4.9]]:
				if not await go.call(q[0], q[1]):
					bad += 1
	print("stairs %s up: %s, heights %s" % [name, "OK" if bad == 0 else "ERROR %d" % bad, log])
	bad = 0
	for i in range(n - 2, -1, -1):
		for q: Array in [[0.0, -1.05], [1.44, -1.05], [1.44, s._start(i) - 0.6], [0.3, s._start(i) - 0.7], [0.0, -4.7]]:
			if not await go.call(q[0], q[1]):
				bad += 1
	p = s.to_local(w.global_position)
	print("stairs %s down: %s, y %.2f, door %.2f" % [name, "OK" if bad == 0 and absf(p.y - s._f[0]) < 0.1 else "ERROR %d" % bad, p.y, s.open])
	await go.call(0.0, -0.9)
	yard.use()
	for i in 150:
		_key(KEY_W, false)
		await get_tree().physics_frame
	var ok: bool = await go.call(0.0, 2.0)
	ok = ok and await go.call(-0.3, 7.0)
	p = s.to_local(w.global_position)
	var back: bool = await go.call(0.0, 1.0)
	print("stairs %s back to the door: %s" % [name, "OK" if back else "ERROR"])
	await go.call(0.0, 7.0)
	for i in 200:
		await get_tree().physics_frame
	print("stairs %s out: %s at z %.1f, y %.2f, door after leaving %.2f, visible %s" % [name, "OK" if ok else "ERROR", p.z, p.y, s.open, s.inside.visible])

## All ten bells are made, and E at a door of a flat that does not open rings: in Chekhov 9 floors, the door in the back wall.
func _bells(yard: Yard) -> void:
	var lengths := []
	for k in Bell.KINDS:
		var snd := Bell.sound(k)
		lengths.append("%.1f" % snd.get_length())
	print("bells: ", ", ".join(lengths), " s")
	var s := _entrance(yard, "c9")
	var w := yard.walker
	w.global_position = s.to_global(Vector3(0, 0.1, 2.0))       # the staircase is made only for a player close by
	while not s.is_ready():
		await get_tree().physics_frame
	var doors := s._closed_doors(0)
	print("bells: closed doors on the first landing ", doors.size())
	if doors.is_empty():
		return
	var at: Vector3 = doors[0][0]
	w.global_position = s.to_global(Vector3(at.x, 0.7, at.z + (0.6 if at.z < -6.0 else 0.0)) + (Vector3(0.6, 0, 0) if at.z > -6.0 and at.x < 0.0 else Vector3(-0.6, 0, 0) if at.z > -6.0 else Vector3.ZERO))
	for i in 30:
		await get_tree().physics_frame
	var before := s.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer3D).size()
	yard.use()
	var after := s.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer3D).size()
	print("bells: E at a shut door rings: %s" % ("OK" if after > before else "ERROR"))

## The private house nearest to this place: opens its door, walks into every room of it and out again. --home=<east>,<north>
func _home(yard: Yard, at: Vector2) -> void:
	yard.world.load_now(Vector3(at.x, 0, -at.y))
	var h: Home = null
	for x in Home.all:
		if h == null or Vector2(x.global_position.x - at.x, x.global_position.z + at.y).length() < Vector2(h.global_position.x - at.x, h.global_position.z + at.y).length():
			h = x
	if h == null:
		print("home: no house that opens near ", at)
		return
	var spec: Dictionary = h.plan["spec"]
	print("home %d: %s, %.1f x %.1f m" % [h.number, "small" if spec.get("small", false) else "big", float(spec["x1"]) - float(spec["x0"]), absf(float(spec["front"]) - float(spec["back"]))])
	var w := yard.walker
	w.global_position = h.to_global(Vector3(0, 0.3, 2.2))
	w.velocity = Vector3.ZERO
	var go := func(p: Vector3) -> bool:              # a point in the axes of the door
		var to := h.to_global(p)
		var t := 0.0
		_key(KEY_W, true)
		while t < 10.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			var d := to - w.global_position
			d.y = 0.0
			if d.length() < 0.2:
				_key(KEY_W, false)
				return true
			w.rotation.y = atan2(-d.x, -d.z)
		_key(KEY_W, false)
		print("home %d: stopped at %s on the way to %s" % [h.number, h.to_local(w.global_position), p])
		return false
	await go.call(Vector3(0, 0, 1.0))
	yard.use()
	for i in 120:
		await get_tree().physics_frame
	print("home %d door: open %.2f, rooms made %s" % [h.number, h.open, h._flat != null])
	if h._flat == null:
		return
	var f := h._flat
	var into := func(p: Vector3) -> Vector3: return h.to_local(f.to_global(p))       # from the axes of the rooms
	var hall: Array = f.rooms.filter(func(r: Array) -> bool: return r[6] == "hall")[0]
	var hall_mid := Vector3((hall[0] + hall[1]) / 2, 0, (hall[2] + hall[3]) / 2)
	var reached := 0
	await go.call(Vector3(0, 0, -0.8))
	for di in f.ways.size():
		var d: Vector3 = f.ways[di][0]
		var through: Vector3 = f.ways[di][2]
		var before: Vector3 = d - through * 0.5
		var after: Vector3 = d + through * 0.7
		var ok: bool = await go.call(into.call(Vector3(before.x if absf(through.x) < 0.5 else hall_mid.x, 0, hall_mid.z if absf(through.x) < 0.5 else before.z)))
		ok = ok and await go.call(into.call(before))
		if not f._leaves[di][4]:
			var g := f.to_global(after) - f.to_global(before)
			w.rotation.y = atan2(-g.x, -g.z)
			yard.use()
			for i in 80:
				await get_tree().physics_frame
		ok = ok and await go.call(into.call(after))
		if ok:
			reached += 1
		await go.call(into.call(before))
	print("home %d rooms reached: %d of %d, %s, theme %s" % [h.number, reached, f.ways.size(), "OK" if reached == f.ways.size() else "ERROR", f.theme])
	var out: bool = await go.call(into.call(hall_mid)) and await go.call(Vector3(0, 0, -0.8)) and await go.call(Vector3(0, 0, 2.0))
	print("home %d out: %s" % [h.number, "OK" if out else "ERROR"])

## Goes into the entrance, opens a flat of the first landing (side: 0 left, 1 right, 2 and 3 in the back wall),
## walks into every room and out again. --flat=<entrance>,<side>
func _flat(yard: Yard, number: int, side: int) -> void:
	var name: String = ENTRANCES.keys()[number]
	var w := yard.walker
	var s := _entrance(yard, name)
	print("flat %s: plan %s, depth %.1f, flats %s, floors %d, ground %.1f, flip %s" % [name, not s.plan.is_empty(), s.plan.get("depth", 0.0), s._flats(), s.levels, s.ground, s.flip])
	if s._flats() and s.plan.has("depth"):
		print("flat %s: section %.1f .. %.1f, wings %s, front %s, back %s" % [name, s.plan["x0"], s.plan["x1"], s.wings, s.plan["front"], s.plan["back"]])
	if not s._flats():
		return
	w.global_position = s.to_global(Vector3(0, 0.1, 2.0))
	w.velocity = Vector3.ZERO
	var fails := []
	var sgn := -1.0 if s.flip else 1.0              # the flats work in the axes before mirroring
	var go := func(x: float, z: float) -> bool:
		var to := s.to_global(Vector3(x * sgn, 0, z))
		var t := 0.0
		_key(KEY_W, true)
		while t < 10.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			var d := to - w.global_position
			d.y = 0.0
			if d.length() < 0.2:
				_key(KEY_W, false)
				return true
			w.rotation.y = atan2(-d.x, -d.z)
		_key(KEY_W, false)
		var at := s.to_local(w.global_position)
		at.x *= sgn
		fails.append([x, z])
		print("flat %s: stopped at (%.2f, %.2f, %.2f) on the way to (%.2f, %.2f)" % [name, at.x, at.y, at.z, x, z])
		return false
	var settle := func(seconds: float) -> void:
		for i in int(seconds * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
	while not s.is_ready():
		await get_tree().physics_frame
	await go.call(0.0, 0.8)
	yard.use()
	await settle.call(1.5)
	for q: Array in [[0.0, -1.0], [0.0, -3.0], [0.0, -4.9]]:
		await go.call(q[0], q[1])
	var level := 0                                  # the first floor with this flat, up the stairs to it
	while level < s._f.size() and s._flat_spec(level * 4 + side).is_empty():
		level += 1
	if level >= s._f.size():
		# Without a flat the wall of the landing must stay whole on this side.
		var place0 := s._flat_place(side)
		var at0: Vector3 = place0[0]
		await go.call(at0.x + (place0[2] as Vector3).x * 0.6, at0.z)
		await go.call(at0.x - (place0[2] as Vector3).x * 1.0, at0.z)
		var stop := s.to_local(w.global_position)
		stop.x *= sgn
		print("flat %s: the wall without a flat holds: %s at x %.2f" % [name, "OK" if absf(stop.x - at0.x) < absf(at0.x) and (stop.x - at0.x) * (place0[2] as Vector3).x > 0.0 else "ERROR", stop.x])
		var o: PackedVector2Array = s.plan.get("outline", PackedVector2Array())
		var box := Rect2(o[0], Vector2.ZERO) if not o.is_empty() else Rect2()
		for v in o:
			box = box.expand(v)
		print("flat %s: no flat on the side %d, flip %s, outline %s, inner points %d, landing %.1f .. %.1f" % [name, side, s.flip, box, (s.plan.get("inner", PackedVector2Array()) as PackedVector2Array).size(), Stairs.X0 - s.wings.x, Stairs.X1 + s.wings.y])
		return
	for i in level:
		for q: Array in [[0.3, s._start(i) - 0.7], [1.44, s._start(i) - 0.6], [1.44, -1.05], [0.0, -1.05], [0.0, -4.9]]:
			await go.call(q[0], q[1])
	var key := level * 4 + side
	var place := s._flat_place(side)
	var at: Vector3 = place[0]
	var out_dir: Vector3 = place[2]
	await go.call(at.x + out_dir.x * 0.6, at.z + out_dir.z * 0.6)
	var shut := s.to_local(w.global_position)
	yard.use()
	await settle.call(2.5)
	print("flat %s door %d on the floor %d: open %.2f, made %s, flip %s" % [name, side, level, s._flat_open.get(key, 0.0), s._flat_made.has(key), s.flip])
	if not s._flat_made.has(key):
		return
	var f: Flat = s._flat_made[key]
	print("flat %s rooms: %s" % [name, ", ".join(f.rooms.map(func(r: Array) -> String: return "%s %.1fx%.1f" % [r[6], r[1] - r[0], absf(r[3] - r[2])]))])
	var entry := Vector2(at.x - out_dir.x * 0.8, at.z - out_dir.z * 0.8)
	await go.call(entry.x, entry.y)
	var hall: Array = f.rooms.filter(func(r: Array) -> bool: return r[6] == "hall")[0]
	var hall_mid := Vector2((hall[0] + hall[1]) / 2, (hall[2] + hall[3]) / 2)
	var reached := 0
	print("flat %s inner doors: %d, open %d, theme %s" % [name, f._leaves.size(), f._leaves.filter(func(l: Array) -> bool: return l[4]).size(), f.theme])
	for di in f.doors.size():
		var d: Vector3 = f.doors[di]
		# Every doorway is in a wall of the hall: stand in the hall before it, then go through to the other side.
		var along_x: bool = absf((f.ways[di][1] as Vector3).z) > 0.5          # the doorway is in a wall across X
		var before := Vector2(d.x, d.z)
		var after := Vector2(d.x, d.z)
		if along_x:                                     # a doorway in a wall across X
			var k := signf(hall_mid.x - d.x)
			before.x += k * 0.5
			after.x -= k * 0.6
		else:
			var k := signf(hall_mid.y - d.z)
			before.y += k * 0.5
			after.y -= k * 0.8
		var ok: bool = await go.call(before.x, before.y) if along_x else (await go.call(before.x, hall_mid.y) and await go.call(before.x, before.y))
		var g := s.to_global(Vector3(after.x, 0, after.y)) - s.to_global(Vector3(before.x, 0, before.y))
		w.rotation.y = atan2(-g.x, -g.z)                # look at the doorway
		if not f._leaves[di][4]:                        # a shut door: E opens it
			yard.use()
			await settle.call(1.2)
			if not f._leaves[di][4]:
				var near := Flat.door_near(w.global_position, -w.global_basis.z)
				print("flat %s: E did not open the door %d, the nearest is %s, the walker at %s" % [name, di, near[1] if not near.is_empty() else -1, s.to_local(w.global_position)])
		ok = ok and await go.call(after.x, after.y)
		var p := s.to_local(w.global_position)
		if ok and absf(p.y - s._f[level]) < 0.15:
			reached += 1
		await go.call(before.x, before.y)
	print("flat %s rooms reached: %d of %d, %s" % [name, reached, f.doors.size(), "OK" if reached == f.doors.size() else "ERROR"])
	var out: bool = await go.call(entry.x, entry.y) and await go.call(at.x + out_dir.x * 0.8, at.z + out_dir.z * 0.8) and await go.call(0.7, -4.9) and await go.call(0.0, -3.0)
	await settle.call(4.0)
	print("flat %s out: %s, door after leaving %.2f, the closed door held at %.2f, %.2f" % [name, "OK" if out else "ERROR", s._flat_open.get(key, 0.0), shut.x, shut.z])

## Goes into the entrance, calls the lift, rides it to the last floor, goes out there, comes back and rides down.
func _lift(yard: Yard, number: int) -> void:
	var name: String = ENTRANCES.keys()[number]
	var w := yard.walker
	var s := _entrance(yard, name)
	var side := -1.0 if s.flip else 1.0
	print("lift %s: floors %d, shaft fits %s" % [name, s.levels, s.lift])
	w.global_position = s.to_global(Vector3(0, 0.1, 2.0))
	w.velocity = Vector3.ZERO
	var go := func(x: float, z: float) -> bool:
		var to := s.to_global(Vector3(x * side, 0, z))
		var t := 0.0
		_key(KEY_W, true)
		while t < 10.0:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			var d := to - w.global_position
			d.y = 0.0
			if d.length() < 0.2:
				_key(KEY_W, false)
				return true
			w.rotation.y = atan2(-d.x, -d.z)
		_key(KEY_W, false)
		var at := s.to_local(w.global_position)
		print("lift %s: stopped at (%.2f, %.2f, %.2f) on the way to (%.2f, %.2f)" % [name, at.x, at.y, at.z, x * side, z])
		return false
	var settle := func(seconds: float) -> void:
		for i in int(seconds * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
	while not s.is_ready():
		await get_tree().physics_frame
	await go.call(0.0, 0.8)
	yard.use()
	await settle.call(1.5)
	var lift: Lift = null
	for n in s.inside.get_children():
		if n is Lift:
			lift = n
	if lift == null:
		print("lift %s: ERROR no lift" % name)
		return
	var n := lift.floors.size()
	var ok := true
	for q: Array in [[0.0, -1.0], [0.0, -3.0], [0.0, -4.9], [Lift.X + 0.62, Stairs.BACK + 0.6]]:
		ok = await go.call(q[0], q[1]) and ok
	yard.use()                                   # the button: the cabin waits here, the doors open
	await settle.call(2.0)
	print("lift %s call: doors %.2f, cabin at %d" % [name, lift.open, lift.at])
	ok = await go.call(Lift.X, Stairs.BACK + 0.3) and ok
	ok = await go.call(Lift.X, Stairs.BACK - 1.0) and ok
	var inside := lift._inside(w.global_position)
	yard.use()
	print("lift %s in the cabin: %s, panel %s" % [name, inside, lift._panel != null])
	lift._close_panel()
	lift.call_to(n - 1)
	var t := 0.0
	while (lift.goal >= 0 or lift.open < 1.0) and t < 60.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	var p := s.to_local(w.global_position)
	print("lift %s up: %.1f s, cabin %.2f, walker %.2f, must be %.2f, %s" % [name, t, lift.y, p.y, lift.floors[n - 1], "OK" if absf(p.y - lift.floors[n - 1]) < 0.15 and lift._inside(w.global_position) else "ERROR"])
	ok = await go.call(Lift.X, Stairs.BACK + 0.6) and ok
	ok = await go.call(0.0, -4.9) and ok
	p = s.to_local(w.global_position)
	print("lift %s out on the last floor: %s, y %.2f" % [name, "OK" if ok and absf(p.y - lift.floors[n - 1]) < 0.15 else "ERROR", p.y])
	await settle.call(7.0)
	print("lift %s doors closed by themselves: %s" % [name, "OK" if lift.open < 0.01 else "ERROR %.2f" % lift.open])
	ok = await go.call(Lift.X + 0.62, Stairs.BACK + 0.6)
	yard.use()
	await settle.call(2.0)
	ok = await go.call(Lift.X, Stairs.BACK - 1.0) and ok
	lift.call_to(0)
	t = 0.0
	while (lift.goal >= 0 or lift.open < 1.0) and t < 60.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	p = s.to_local(w.global_position)
	print("lift %s down: %s, walker %.2f, must be %.2f" % [name, "OK" if ok and absf(p.y - lift.floors[0]) < 0.15 else "ERROR", p.y, lift.floors[0]])
	ok = await go.call(Lift.X, Stairs.BACK + 0.6) and await go.call(0.0, -3.0)
	print("lift %s out at the bottom: %s" % [name, "OK" if ok else "ERROR"])

## Pictures inside entrances. Name: place, view, look (or -1), time. The camera is in the axes of the door.
func _rooms(yard: Yard, out: String, only: String) -> void:
	var views := {
		"door": [Vector3(0.6, 1.5, 4.2), Vector3(0, 1.2, 0), 0], "lane": [Vector3(0.1, 1.66, -0.6), Vector3(0.1, 1.2, -4.0), 0],
		"hall": [Vector3(-0.2, 1.66, -4.6), Vector3(1.2, 1.2, -7.0), 1], "p1": [Vector3(0.0, 1.6, -1.2), Vector3(0.1, 0.9, -5.0), 2],
		"p2": [Vector3(1.0, 1.66, -5.6), Vector3(0.9, 1.2, -1.0), 1], "p3": [Vector3(0.1, 1.75, -4.0), Vector3(0.7, 0.2, -0.6), 1],
		"window": [Vector3(0.0, 1.66, -1.6), Vector3(0.9, 1.2, 0.0), 2], "last": [Vector3(-0.3, 1.66, -6.2), Vector3(1.2, 0.8, -2.0), -1],
		"first": [Vector3(-0.4, 1.66, -6.3), Vector3(1.3, 1.0, -2.5), 0],
		"sill": [Vector3(0.7, 1.75, -1.5), Vector3(0.7, 0.8, -0.3), 2], "ceil": [Vector3(0.7, 1.5, -6.3), Vector3(0.2, 2.55, -4.9), 1],
		"nook": [Vector3(-0.3, 1.6, -0.6), Vector3(1.4, 1.2, -1.7), 0], "out": [Vector3(0, 1.66, -3.2), Vector3(0, 1.4, 0), 0]}
	for name in only.split(","):
		var q := name.split("_")          # in_<place>_<view>_<look>_<time>
		var s := _entrance(yard, q[1])
		if q.size() > 3 and int(q[3]) >= 0:
			s.look = int(q[3])
			s._drop()
		yard.set_time(int(q[4]) if q.size() > 4 else 1)
		yard.set_quality(2)
		get_viewport().disable_3d = true
		yard.walker.active = false
		yard.walker.global_position = s.to_global(Vector3(0, 0.1, 1.0))
		while not s.is_ready():
			await get_tree().physics_frame
		s.set_physics_process(false)
		s.inside.visible = true
		if q[2] in ["door", "out"]:
			s._leaf.rotation.y = -1.75
		var v: Array = views[q[2]]
		var up: float = [0.0, s._f[1] if v[2] == 1 else 0.0, s._m[0], s._f[-1]][v[2]]
		var side := Vector3(-1 if s.flip else 1, 1, 1)
		yard.cam.fov = 75.0
		yard.cam.global_position = s.to_global((v[0] + Vector3.UP * up) * side)
		yard.cam.look_at(s.to_global((v[1] + Vector3.UP * up) * side))
		# A software renderer needs seconds for the city, and only two views show it.
		get_viewport().disable_3d = false
		if q[2] not in ["door", "out", "window"]:
			for t: Tile in yard.world.tiles.values():
				for n in t.get_children():
					if n is Node3D and n != s:
						n.visible = false
		for i in 7:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
		print("saved ", name, " ", Time.get_ticks_msec())
	print("rooms done")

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
	car.freeze = false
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
			var car := Car.make(kind)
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
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.3 + Vector3.UP * 0.4
	yard.toggle_car()
	car.global_transform = Yard.street_start()
	var yard_start := car.global_position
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
			yard.world.load_now(yard_start)          # without the ground there the car would fall to nowhere
			car.global_transform = Yard.street_start()
			car.linear_velocity = Vector3.ZERO
			car.angular_velocity = Vector3.ZERO
			yard.world.load_now(car.global_position)
			stuck = 0.0
	print("wild 90 s: rolled over %d, worst lean %.1f deg, fastest %.0f km/h" % [over, worst, fastest * 3.6])

func _place(which: String) -> Vector2:
	for q: Dictionary in World.spec["cars"]:
		if q["kind"] == which:
			return Vector2(q["at"][0], q["at"][1])
	return Vector2.ZERO

## Gets into each car from the place next to its door, drives off, stops and gets out.
func _cars(yard: Yard) -> void:
	await _wait(2.0)
	for c in yard.cars:
		print("cars %s: stands %.2f m from its place, fixed %s, up %.3f, tyre bottoms over ground %s" % [c.kind, Vector2(c.global_position.x, -c.global_position.z).distance_to(_place(c.kind)), c.freeze, c.global_basis.y.y, c._wheels.map(func(w: VehicleWheel3D) -> String: return "%.3f" % (w.get_child(0).global_position.y - w.wheel_radius - Yard.ground_y(w.global_position.x, w.global_position.z)))])
	for c in yard.cars:
		var rest: Array = yard.cars.filter(func(o: Car) -> bool: return o != c).map(func(o: Car) -> Vector3: return o.global_position)
		yard.walker.global_position = c.global_position + c.global_basis.x * 1.32 + Vector3.UP * 0.3
		await _wait(0.5)
		yard.toggle_car()
		var right := yard.in_car and yard.car == c
		# Out and in again between the parked cars.
		await _wait(0.5)
		yard.toggle_car()
		var out := yard.walker.global_position
		await _wait(1.0)
		var jump := out.distance_to(yard.walker.global_position)
		var beside := (out - c.global_position) * c.global_basis
		yard.toggle_car()
		var p := c.global_position
		_key(KEY_S, true)
		await _wait(2.5)
		_key(KEY_S, false)
		_key(KEY_SPACE, true)
		await _wait(2.0)
		_key(KEY_SPACE, false)
		var went := p.distance_to(c.global_position)
		yard.toggle_car()
		await _wait(2.0)
		var moved := 0.0
		for i in rest.size():
			moved = maxf(moved, rest[i].distance_to(yard.cars.filter(func(o: Car) -> bool: return o != c)[i].global_position))
		print("cars %s: got in the right one %s, got out at (%.1f, %.1f) and moved %.2f m, drove back %.1f m, got out %s, fixed %s, others moved %.3f m, lights on %d" % [c.kind, right, beside.x, beside.z, jump, went, not yard.in_car, c.freeze, moved, yard.cars.filter(func(o: Car) -> bool: return o.head_lights[0].visible).size()])

## Pictures of one car from all sides on an empty road, and from the camera on the hood.
func _look(yard: Yard, out: String, only: String) -> void:
	var car := yard.car
	car.driven = true
	car.global_transform = Yard.street_start()
	yard.world.load_now(car.global_position)
	await _wait(0.7)
	car.freeze = true
	for s: Array in [["front", Vector3(2.3, 1.4, 4.6), 1], ["back", Vector3(-2.3, 1.5, -4.6), 1], ["side", Vector3(4.4, 0.9, 0.2), 1], ["night", Vector3(-2.0, 1.2, 5.0), 2], ["night_back", Vector3(1.6, 1.3, -4.6), 2], ["eye", Vector3.ZERO, 1]]:
		if only != "" and not only.split(",").has(s[0]):
			continue
		yard.set_time(s[2])
		yard.set_quality(2)
		car.set_lights(s[2] == 2)
		if s[0] == "eye":
			yard.in_car = true
			yard.cam_mode = 1
			yard.update_camera(0.1)
		else:
			yard.cam.fov = 50.0
			yard.cam.global_position = car.global_transform * s[1]
			yard.cam.look_at(car.global_transform * Vector3(0, 0.75, 0))
		for i in 3:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/look_%s_%s.png" % [out, car.kind, s[0]])

## Drives through both passages of 22 k1 in both directions, and checks that the wall next to them is solid.
func _arches(yard: Yard) -> void:
	yard.set_physics_process(false)
	var car := yard.car
	car.set_physics_process(false)
	car.freeze = false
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

## An empty car must not roll down: at the start, after the player gets out on a slope, and it must drive again.
func _park(yard: Yard) -> void:
	var car := yard.car
	await _wait(2.0)
	var p := car.global_position
	await _wait(20.0)
	print("park start: moved %.3f m in 20 s, fixed %s" % [p.distance_to(car.global_position), car.freeze])
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.3 + Vector3.UP * 0.4
	yard.toggle_car()
	p = car.global_position
	_key(KEY_W, true)
	await _wait(2.0)
	_key(KEY_W, false)
	print("park: drives off %.1f m, up %.2f" % [p.distance_to(car.global_position), car.global_basis.y.y])
	# The steepest place on the roads near the house, nose up, nose down and across.
	var best := Vector2.ZERO
	var steep := 0.0
	for x in range(-120, 60, 3):
		for n in range(-60, 60, 3):
			var g := Vector2(Yard.ground_y(x + 1.5, -n) - Yard.ground_y(x - 1.5, -n), Yard.ground_y(x, -n - 1.5) - Yard.ground_y(x, -n + 1.5)) / 3.0
			if g.length() > steep and g.length() < 0.3 and Vector2(x, n).distance_to(Vector2(5, -1)) > 60.0:
				steep = g.length()
				best = Vector2(x, n)
	var up := Vector3(Yard.ground_y(best.x + 1.5, -best.y) - Yard.ground_y(best.x - 1.5, -best.y), 0, Yard.ground_y(best.x, -best.y + 1.5) - Yard.ground_y(best.x, -best.y - 1.5)).normalized()
	for turn: float in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]:
		yard.walker.global_position = car.global_position + car.global_basis.x * 1.3 + Vector3.UP * 0.4
		if not yard.in_car:
			yard.toggle_car()
		# Lay the car along the slope, or a corner of it starts under the ground and it falls through.
		var normal := Vector3(-up.x * steep, 1, -up.z * steep).normalized()
		car.global_transform = Transform3D(Basis.looking_at(-up.rotated(Vector3.UP, deg_to_rad(turn)).slide(normal), normal), Yard.at(best.x, best.y, 0.4))
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		_key(KEY_SPACE, true)
		await _wait(1.0)
		yard.toggle_car()
		_key(KEY_SPACE, false)
		p = car.global_position
		var over := p.y - Yard.ground_y(p.x, p.z)
		await _wait(8.0)
		print("park slope %.0f%% at %d,%d turned %3.0f, %.2f m over ground: moved %.3f m in 8 s, fixed %s, got out %s" % [steep * 100, best.x, best.y, turn, over, p.distance_to(car.global_position), car.freeze, not yard.in_car])
	# The walker must still bump into the car, not go through it.
	yard.walker.global_position = car.global_position + car.global_basis.x * 2.2 + Vector3.UP * 0.6
	yard.walker.look_at(car.global_position * Vector3(1, 0, 1) + Vector3.UP * yard.walker.global_position.y)
	p = car.global_position
	_key(KEY_W, true)
	await _wait(3.0)
	_key(KEY_W, false)
	print("park: walker stops %.2f m from the middle of the car, car moved %.3f m" % [absf((yard.walker.global_position - car.global_position).dot(car.global_basis.x)), p.distance_to(car.global_position)])

## The navigator: pictures of both maps, and jumps to random places by car and on foot. --seed=N gives other places, --jumps=N how many.
func _map(yard: Yard, out: String) -> void:
	var count := 40
	yard.rng.seed = 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			yard.rng.seed = int(a.substr(7))
		if a.begins_with("--jumps="):
			count = int(a.substr(8))
	yard.add_navigator()
	var nav := yard.navigator
	var seen := DisplayServer.get_name() != "headless"
	await _wait(1.0)
	yard.walker.global_position = yard.car.global_position + yard.car.global_basis.x * 1.4 + Vector3.UP * 0.4
	yard.toggle_car()
	await _wait(1.0)
	var save := func(name_: String) -> void:
		for i in 4:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name_])
		print("saved ", name_)
	if seen and not OS.get_cmdline_user_args().has("--only=m_big"):
		for i in 60:
			yard.update_camera(0.05)
		await save.call("m_small")
	# The key opens the map and stops the game, the same key closes it.
	var before: Vector3 = yard.car.global_position
	_key(KEY_N, true)
	_key(KEY_N, false)
	await get_tree().process_frame
	await get_tree().process_frame
	print("key N: open ", nav.is_open, ", paused ", get_tree().paused)
	var t := Time.get_ticks_msec()
	while nav._group >= 0:
		await get_tree().process_frame
	print("whole map: %d of %d tiles in %.1f s" % [nav._tiles.size(), yard.world.known.size(), (Time.get_ticks_msec() - t) / 1000.0])
	if seen:
		await save.call("m_big")
		nav.zoom(100.0, nav.big.size / 2)
		await save.call("m_whole")
	_key(KEY_N, true)
	_key(KEY_N, false)
	await get_tree().process_frame
	await get_tree().process_frame
	print("key N again: open ", nav.is_open, ", paused ", get_tree().paused, ", the car moved %.2f m" % before.distance_to(yard.car.global_position))
	var bad := 0
	var slowest := 0
	for i in count:
		if i == count / 2:
			yard.toggle_car()
			print("on foot: ", not yard.in_car)
		var to := Vector2.from_angle(yard.rng.randf() * TAU) * sqrt(yard.rng.randf()) * yard.world.radius
		if i % 3 == 0:                 # every third one goes to a bridge
			for n in 400:
				var s: Array = nav._shape(yard.world.known.keys()[yard.rng.randi() % yard.world.known.size()])
				var k: int = s[1].find(nav.DECK)
				if k >= 0:
					to = (s[2][k * 3] + s[2][k * 3 + 1] + s[2][k * 3 + 2]) / 3.0
					break
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--to="):
				to = Vector2(float(a.substr(5).get_slice(",", 0)), -float(a.get_slice(",", 1)))
		nav.open()
		await get_tree().process_frame
		# A real click with the mouse.
		nav.center = to
		nav._dirty()
		t = Time.get_ticks_msec()
		for on: bool in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = on
			e.position = nav.big.size / 2
			get_viewport().push_input(e)
		if not nav.moving:
			print("BAD the click did nothing")
			bad += 1
		while nav.moving:
			await get_tree().process_frame
		slowest = maxi(slowest, Time.get_ticks_msec() - t)
		var body: Node3D = yard.car if yard.in_car else yard.walker
		var from := body.global_position
		var off := Vector2(from.x, from.z).distance_to(to)
		_key(KEY_SPACE, yard.in_car)       # or the car rolls down the slope
		await _wait(1.5)
		_key(KEY_SPACE, false)
		var p := body.global_position
		var wrong: bool = nav.is_open or get_tree().paused or p.distance_to(from) > 1.0 or yard.in_car and yard.car.global_basis.y.y < 0.9 or not yard.in_car and not yard.walker.is_on_floor()
		bad += int(wrong)
		print("%s %s (%d,%d): %s, %.0f m away, then moved %.2f m, up %.2f, %.1f m over the ground" % ["BAD" if wrong else "ok ", "car " if yard.in_car else "walk", to.x, -to.y, ["land", "wood", "water", "rail", "road", "house", "bridge", "outside"][nav.what(to)], off, p.distance_to(from), body.global_basis.y.y, p.y - World.ground_y(p.x, p.z)])
		if seen and i % 5 == 0:
			for k in 60:
				yard.update_camera(0.05)
			await save.call("m_jump%d" % i)
	print("jumps: %d, bad: %d, the longest %d ms" % [count, bad, slowest])

## Drives a straight piece of every kind of road in the tiles on the disk and measures how it shakes the car.
## With a window it also saves pictures: from behind the wheel and from above. --only=soil,gravel... --kmh=40
func _roads(yard: Yard, out: String, only: String) -> void:
	var car := yard.car
	var kmh := 40.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--kmh="):
			kmh = float(a.substr(6))
	yard.walker.global_position = car.global_position + car.global_basis.x * 1.3 + Vector3.UP * 0.4
	yard.toggle_car()
	var names := ["asphalt", "soil", "gravel", "slabs", "sett", "ruts"]
	var runs := {}
	for k: Vector2i in yard.world.known.keys():
		if runs.size() == names.size():
			break
		var t := Tile.new()
		if t.read(k):
			for n in names.size():
				if not runs.has(n) and (only == "" or only.split(",").has(names[n])):
					var r := _straight(t, n)
					if not r.is_empty():
						runs[n] = r
		t.free()
	for n: int in runs:
		var from: Vector3 = runs[n][0]
		var way: Vector3 = runs[n][1]
		yard.world.load_now(from)
		from.y = World.ground_y(from.x, from.z) + 0.25
		car.global_transform = Transform3D(Basis.looking_at(-way), from)
		car.linear_velocity = way * kmh / 3.6
		car.angular_velocity = Vector3.ZERO
		car.driven = true
		var knocks := car.knocks
		get_viewport().disable_3d = true          # only the physics is needed here
		var sum := 0.0
		var peak := 0.0
		var lean := 0.0
		var air := 0
		var ticks := 0
		var last := car.linear_velocity
		var kinds := {}
		var spin := 0.0
		while from.distance_to(car.global_position) < runs[n][2] - 4.0 and ticks < 1200:
			_key(KEY_W, car.speed * 3.6 < kmh)
			await get_tree().physics_frame
			ticks += 1
			if ticks > 40:
				var a := absf(car.linear_velocity.y - last.y) * Engine.physics_ticks_per_second
				sum += a * a
				peak = maxf(peak, a)
				lean = maxf(lean, _lean(car))
				spin += Vector2(car.angular_velocity.x, car.angular_velocity.z).length_squared()
				kinds[names[car.pave]] = kinds.get(names[car.pave], 0) + 1
				if car._wheels.all(func(w: VehicleWheel3D) -> bool: return not w.is_in_contact()):
					air += 1
			last = car.linear_velocity
		_key(KEY_W, false)
		var c := maxi(ticks - 40, 1)
		print("road %-8s at %d,%d %.0f m, %.0f km/h: shake %.2f m/s2, peak %.1f, rocking %.3f rad/s, lean %.1f, knocks %d, in the air %.0f%%, camera %.2f, under the wheels %s" % [names[n], from.x, -from.z, runs[n][2], car.speed * 3.6, sqrt(sum / c), peak, sqrt(spin / c), lean, car.knocks - knocks, 100.0 * air / c, car.shake, kinds])
		if DisplayServer.get_name() == "headless":
			continue
		car.global_transform = Transform3D(Basis.looking_at(-way), from + way * 6.0)
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		await _wait(0.4)
		get_viewport().disable_3d = false
		yard.set_time(1)
		for shot: Array in [["low", way * -5.0 + Vector3.UP * 2.2, way * 9.0], ["top", way * 4.0 + Vector3.UP * 13.0, way * 14.0]]:
			yard.cam.global_position = car.global_position + shot[1]
			yard.cam.look_at(car.global_position + shot[2])
			for i in 5:
				await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/road_%s_%s_%s.png" % [out, World.city, names[n], shot[0]])

## A straight piece of a road of this kind in a tile: [start, direction, length], or [].
func _straight(t: Tile, kind: int) -> Array:
	var fits := func(p: Vector2) -> bool:
		if p.x < 1.0 or p.y < 1.0 or p.x > 199.0 or p.y > 199.0:
			return false
		var i := roundi(p.x * 2.0) + roundi(p.y * 2.0) * Tile.SUB
		var v: int = t.pave[i] if not t.pave.is_empty() else 0
		return not t.asphalt.is_empty() and t.asphalt[i] > 200 and (v == kind or kind == Tile.Pave.SOIL and v == Tile.Pave.RUTS)
	var best := []
	if kind != 0 and (t.pave.is_empty() or not t.pave.has(kind)):
		return best
	for y in range(2, 198, 4):
		for x in range(2, 198, 4):
			if not fits.call(Vector2(x, y)):
				continue
			for a in 24:
				var d := Vector2.from_angle(a * TAU / 24.0)
				var side := d.orthogonal() * 1.1
				var l := 0.0
				while fits.call(Vector2(x, y) + d * l + side) and fits.call(Vector2(x, y) + d * l - side) and l < 60.0:
					l += 1.0
				if l > (best[2] if best else (12.0 if kind == Tile.Pave.RUTS else 24.0)):
					best = [Tile.origin(t.key) + Vector3(x, 0, y - Tile.SIZE), Vector3(d.x, 0, d.y), l]
	return best
