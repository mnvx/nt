class_name Car
extends VehicleBody3D
## Keyboard car: real suspension, but the steering and the grip help the player.
## Change these numbers and start the game again to tune the feel.

## Sizes are in the axes of the car: X to the left, Y up, Z to the nose.
const KINDS := {
	"lada": {
		power = 52000.0,                     # W, 71 hp minus the losses, like VAZ-21074
		pull = 4300.0,                       # N, limits the pull at low speed
		mass = 1100.0,                       # kg, with a driver
		drive = "Rear",
		wheel_base = 2.44,
		center = Vector3(0, 0.2, 0.1),       # of mass, lower than in the real car, against rolling over
		paint = Color(0.2, 0.045, 0.22),     # the factory color "Baklazhan"
		body = AABB(Vector3(-0.81, 0.32, -2.05), Vector3(1.62, 0.7, 4.1)),
		cabin = AABB(Vector3(-0.65, 0.99, -1.25), Vector3(1.3, 0.42, 1.9)),
		lamp = Vector3(0.53, 0.67, 2.02),
		eye = Vector3(0, 1.22, 0.75),        # the camera on the hood
	},
	"fusion": {
		power = 62000.0,                     # 1.6, 100 hp
		pull = 4500.0,
		mass = 1200.0,
		drive = "Front",
		wheel_base = 2.54,
		center = Vector3(0, 0.21, 0.12),
		paint = Color(0.02, 0.09, 0.36),
		body = AABB(Vector3(-0.85, 0.3, -2.0), Vector3(1.7, 0.72, 4.0)),
		cabin = AABB(Vector3(-0.66, 1.02, -1.7), Vector3(1.32, 0.56, 2.4)),
		lamp = Vector3(0.6, 0.83, 1.9),
		eye = Vector3(0, 1.4, 0.95),
	},
	"creta": {
		power = 76000.0,                     # 1.6, 123 hp
		pull = 5200.0,
		mass = 1400.0,
		drive = "Front",
		wheel_base = 2.67,
		center = Vector3(0, 0.24, 0.12),
		paint = Color(0.56, 0.58, 0.6),
		body = AABB(Vector3(-0.89, 0.34, -2.12), Vector3(1.78, 0.76, 4.24)),
		cabin = AABB(Vector3(-0.68, 1.1, -1.7), Vector3(1.36, 0.52, 2.3)),
		lamp = Vector3(0.68, 0.85, 2.0),
		eye = Vector3(0, 1.42, 0.95),
	},
}
const BRAKE := 21.0
const HANDBRAKE := 32.0
const REVERSE_FORCE := 2600.0
const STEER_SLOW := 0.58         # rad, at a standstill
const SIDE := 7.5                # m/s2, how hard full steering turns the car at speed. Keep it below GRIP * 9.8
const GRIP := 0.95               # above about 1.3 the tires hold so well that the car rolls over instead of sliding
const SOIL := 3.0                # m/s2, how hard each kind of road pushes a wheel up and down
const RUTS := 7.0
const GRAVEL := 9.0
const SETT := 5.0
const HOLE := 0.75               # m/s, a hole in a rut
const JOINT := 0.4               # m/s, a joint between two slabs
const YAW_INERTIA := 1.64        # kg m2 for each kg of the car
const STEER_IN := 1.7            # rad/s, how fast the wheels turn
const STEER_BACK := 3.0          # rad/s, how fast they return

var kind := "lada"               # set it before the car gets into the tree
var paint := ""
var spec: Dictionary
var driven := false:
	set(on):
		driven = on
		_still = 0.0
		if on:
			freeze = false
var speed := 0.0                 # m/s, positive is forward
var head_lights: Array[SpotLight3D] = []
var _wheels: Array[VehicleWheel3D] = []
var _visuals: Array[Node3D] = []
var _still := 0.0                # s, how long the empty car stands
var knocks := 0                  # how many joints and holes the wheels have met, for the sound
var shake := 0.0                 # 0..1, how much the road shakes the car, for the camera
var pave := Tile.Pave.ASPHALT    # under the front of the car
var _bumpy: Array[Vector3] = []  # where each wheel was in the last tick
var _hole: Array[Vector2i] = []  # the piece of a rutted road under each wheel
var _noise := FastNoiseLite.new()
var _tail_glass: StandardMaterial3D
var _lamp_glass: StandardMaterial3D

## `paint_`: a color like "#123a7c", or nothing for the usual one of this kind.
static func make(kind_: String, paint_ := "") -> Car:
	var c := Car.new()
	c.kind = kind_
	c.paint = paint_
	return c

func _ready() -> void:
	spec = KINDS[kind]
	mass = spec.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = spec.center
	angular_damp = 0.6
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	var model: Node3D = load("res://models/%s.glb" % kind).instantiate()
	add_child(model)
	var looks := _materials()
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, looks[mi.mesh.surface_get_material(i).resource_name])
	for part: AABB in [spec.body, spec.cabin]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = part.size
		shape.shape = box
		shape.position = part.get_center()
		add_child(shape)
	for wheel_name: String in ["WheelFrontL", "WheelFrontR", "WheelRearL", "WheelRearR"]:
		_add_wheel(model, wheel_name)
	for x: float in [-spec.lamp.x, spec.lamp.x]:
		var l := SpotLight3D.new()
		l.position = Vector3(x, spec.lamp.y, spec.lamp.z)
		l.rotation = Vector3(deg_to_rad(-4), PI, 0)
		l.spot_range = 45.0
		l.spot_angle = 32.0
		l.light_energy = 9.0
		l.light_color = Color(1, 0.95, 0.86)
		l.shadow_enabled = x > 0
		l.visible = false
		add_child(l)
		head_lights.append(l)

## The model has plain colors in its vertices. The names come from proto/car.py.
func _materials() -> Dictionary:
	var out := {}
	for k: String in ["paint", "matte", "shiny", "reflector", "tail", "glass", "lamp_glass", "tail_glass"]:
		var m := StandardMaterial3D.new()
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = k in ["matte", "shiny"]
		m.roughness = 0.75
		out[k] = m
	out["paint"].albedo_color = Color(paint) if paint != "" else spec.paint
	out["paint"].metallic = 0.35
	out["paint"].roughness = 0.35
	out["paint"].clearcoat_enabled = true
	out["paint"].clearcoat = 0.8
	out["paint"].clearcoat_roughness = 0.08
	out["shiny"].metallic = 0.7
	out["shiny"].roughness = 0.25
	out["reflector"].albedo_color = Color(0.85, 0.87, 0.88)
	out["reflector"].metallic = 0.9
	out["reflector"].roughness = 0.2
	out["tail"].albedo_color = Color(0.5, 0.02, 0.01)
	for k: String in ["glass", "lamp_glass", "tail_glass"]:
		out[k].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		out[k].roughness = 0.04
		out[k].metallic_specular = 0.7
	out["glass"].albedo_color = Color(0.03, 0.045, 0.045, 0.38)
	out["lamp_glass"].albedo_color = Color(0.8, 0.83, 0.85, 0.35)
	out["tail_glass"].albedo_color = Color(0.45, 0.02, 0.015, 0.75)
	_lamp_glass = out["lamp_glass"]
	_tail_glass = out["tail_glass"]
	return out

func _add_wheel(model: Node3D, wheel_name: String) -> void:
	var visual: Node3D = model.find_child(wheel_name, true, false)
	var at := _local(visual, model)
	var radius := maxf(at.origin.y, 0.28)
	var w := VehicleWheel3D.new()
	w.name = wheel_name
	w.wheel_radius = radius
	w.wheel_rest_length = 0.16
	w.suspension_travel = 0.22
	w.suspension_stiffness = 27.0
	w.suspension_max_force = 16000.0
	w.damping_compression = 2.2
	w.damping_relaxation = 3.1
	w.wheel_friction_slip = GRIP if wheel_name.contains("Front") else GRIP * 1.1     # the rear holds better, against spinning
	w.use_as_steering = wheel_name.contains("Front")
	w.use_as_traction = wheel_name.contains(spec.drive)
	w.position = at.origin + Vector3(0, 0.16 - 0.153, 0)    # 15 cm is how far the springs give under the weight
	add_child(w)
	visual.get_parent().remove_child(visual)
	w.add_child(visual)
	visual.transform = Transform3D(at.basis, Vector3.ZERO)
	_visuals.append(visual)
	_wheels.append(w)

func _local(n: Node3D, root: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != root and p is Node3D:
		t = p.transform * t
		p = p.get_parent()
	return root.transform * t

func _physics_process(delta: float) -> void:
	speed = linear_velocity.dot(global_basis.z)
	_park(delta)
	_touch_ground(delta)
	_feel_road(delta)
	var gas := 0.0
	var turn := 0.0
	var hand := not driven
	if driven:
		gas = Yard.axis(KEY_S, KEY_W)
		turn = Yard.axis(KEY_D, KEY_A)
		hand = Input.is_physical_key_pressed(KEY_SPACE)
	# The faster the car, the less the wheels turn: just enough for a turn with the side pull SIDE.
	var limit := minf(STEER_SLOW, atan(spec.wheel_base * SIDE / maxf(speed * speed, 1.0)))
	var rate := STEER_BACK if turn == 0.0 or signf(turn) != signf(steering) else STEER_IN
	steering = move_toward(steering, turn * limit, rate * delta)
	var force := 0.0
	var stop := 0.0
	if gas > 0.0:
		if speed < -0.5:
			stop = BRAKE
		else:
			force = minf(spec.pull, spec.power / maxf(absf(speed), 1.0))
	elif gas < 0.0:
		if speed > 0.5:
			stop = BRAKE
		elif speed > -9.0:
			force = -REVERSE_FORCE
	else:
		stop = 1.5
	if hand:
		stop = maxf(stop, HANDBRAKE)
	engine_force = force / 2.0             # two wheels pull
	brake = stop * mass / 1100.0
	var glow := (1.0 if head_lights[0].visible else 0.0) + (2.5 if driven and stop >= BRAKE else 0.0)
	_tail_glass.emission_enabled = glow > 0.0
	_tail_glass.emission = Color(1, 0.03, 0.01)
	_tail_glass.emission_energy_multiplier = glow
	# Without a steering key the car keeps its heading, so it does not wander at speed.
	if turn == 0.0 and absf(steering) < 0.01 and absf(speed) > 2.0:
		# Only with a torque: writing angular_velocity here every tick cancels the work of the springs,
		# the lean stays after a turn and the car falls on its side.
		apply_torque(-global_basis.y * angular_velocity.dot(global_basis.y) * YAW_INERTIA * mass * 6.0)
	# Air drag.
	apply_central_force(-linear_velocity * linear_velocity.length() * 0.52)

## The engine draws a wheel lower than the point where it touches the ground, up to 7 cm inside the asphalt.
func _touch_ground(delta: float) -> void:
	if freeze:
		return
	for i in _wheels.size():
		var w := _wheels[i]
		var lift := 0.0
		if w.is_in_contact():
			lift = clampf((w.get_contact_point() - w.global_position).dot(global_basis.y) + w.wheel_radius, 0.0, 0.15)
		var now := (w.global_basis * _visuals[i].position).dot(global_basis.y)
		_visuals[i].position = w.global_basis.inverse() * global_basis.y * move_toward(now, lift, delta * 2.0)

## Every wheel feels its own piece of the road. Asphalt is even.
## Soil rocks the car gently, ruts throw the wheels up, gravel trembles, slabs knock at every joint.
func _feel_road(delta: float) -> void:
	var rough := 0.0
	if _bumpy.is_empty():
		for w in _wheels:
			_bumpy.append(w.global_position)
			_hole.append(Vector2i.ZERO)
		_noise.frequency = 0.22
	pave = Tile.Pave.ASPHALT
	for i in _wheels.size():
		var w := _wheels[i]
		var p := w.global_position
		if freeze or absf(speed) < 0.7 or not w.is_in_contact() or p.distance_to(_bumpy[i]) > 2.0:
			_bumpy[i] = p
			continue
		p = w.get_contact_point()
		var kind := Tile.pave_at(p)
		if i < 2 and kind != Tile.Pave.ASPHALT:
			pave = kind
		var at := w.global_position - global_position
		var share := mass / 4.0
		var pace := minf(absf(speed) / 7.0, 1.0)
		var kick := 0.0                  # m/s that this wheel gives to its corner of the car
		match kind:
			Tile.Pave.SOIL:
				apply_force(Vector3.UP * share * SOIL * pace * _noise.get_noise_2d(p.x, p.z), at)
				rough += 0.1
			Tile.Pave.RUTS:
				apply_force(Vector3.UP * share * RUTS * pace * _noise.get_noise_2d(p.x, p.z), at)
				rough += 0.16
				var c := Vector2i(floori(p.x / 1.7), floori(p.z / 1.7))
				if c != _hole[i]:
					_hole[i] = c
					var deep := (hash(c) % 1000) / 1000.0
					if deep > 0.45:
						kick = HOLE * deep
			Tile.Pave.GRAVEL:
				apply_force(Vector3.UP * share * GRAVEL * pace * randf_range(-1.0, 1.0), at)
				rough += 0.14
			Tile.Pave.SETT:
				apply_force(Vector3.UP * share * SETT * pace * randf_range(-1.0, 1.0), at)
				rough += 0.08
			Tile.Pave.SLABS:
				var j := Tile.joint_between(_bumpy[i], w.global_position)
				if j >= 0:
					kick = JOINT * (0.6 + 0.4 * ((hash(j) % 100) / 100.0))
		if kick > 0.0:
			apply_impulse(Vector3.UP * share * kick * pace, at)
			knocks += 1
			rough += kick * 0.9
		_bumpy[i] = w.global_position
	shake = maxf(move_toward(shake, 0.0, delta * 3.0), minf(rough * minf(absf(speed) / 9.0, 1.3), 1.0))

## The wheels creep down a slope even with the handbrake, so an empty car that stopped gets fixed in its place.
func _park(delta: float) -> void:
	if driven or freeze:
		return
	var stands := linear_velocity.length() < 0.25 and _wheels.all(func(w: VehicleWheel3D) -> bool: return w.is_in_contact())
	_still = _still + delta if stands else 0.0
	if _still > 0.4:
		freeze = true

func put_back() -> void:
	freeze = false
	_still = 0.0
	var forward := Vector3(global_basis.z.x, 0, global_basis.z.z).normalized()
	global_transform = Transform3D(Basis.looking_at(-forward), global_position + Vector3.UP * 1.2)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()

func set_lights(on: bool) -> void:
	for l in head_lights:
		l.visible = on
	_lamp_glass.emission_enabled = on
	_lamp_glass.emission = Color(1, 0.93, 0.8)
	_lamp_glass.emission_energy_multiplier = 3.0
