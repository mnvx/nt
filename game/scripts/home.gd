class_name Home
extends Node3D
## The door of a private house that opens with E, and the rooms behind it: a Flat made in a worker thread
## when the door opens for the first time, gone when the player is far. The axes are those of the door:
## X along the wall, Z out of the house, Y up from the threshold. See House.home_plan.

const DROP := 60.0

static var all: Array[Home] = []

var plan := {}
var number := 0
var open := 0.0
var want := false
var _leaf := Node3D.new()
var _bolt: CollisionShape3D
var _flat: Flat
var _task := -1
var _ready_flat: Flat
var _mats := {}
var _rooms := Transform3D.IDENTITY     # where the rooms stand in the axes of the door

func setup(mats: Dictionary, door: Transform3D, house: Dictionary, id: int) -> void:
	_mats = mats
	plan = house
	number = id
	transform = door
	var b := MeshBuilder.new()
	var wood: Color = [Color(0.36, 0.22, 0.14), Color(0.5, 0.33, 0.2), Color(0.24, 0.17, 0.13), Color(0.85, 0.85, 0.82), Color(0.3, 0.36, 0.3)][id % 5]
	b.box("plain", Vector3(0.5, 1.05, 0), Vector3(0.98, 2.08, 0.05), wood)
	for z: float in [-0.03, 0.03]:
		b.box("plain", Vector3(0.5, 0.6, z), Vector3(0.74, 0.7, 0.01), wood * 0.85)
		b.box("plain", Vector3(0.5, 1.6, z), Vector3(0.74, 0.8, 0.01), wood * 0.85)
		b.box("metal", Vector3(0.86, 1.0, z * 2.0), Vector3(0.14, 0.04, 0.03), Color(1.5, 1.4, 1.1))
	var mi := MeshInstance3D.new()
	mi.mesh = b.build(mats)
	mi.layers = 1 | Stairs.LAYER
	_leaf.add_child(mi)
	_leaf.position = Vector3(-0.5, 0, 0)
	var body := StaticBody3D.new()
	_bolt = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 2.1, 0.08)
	_bolt.shape = box
	_bolt.position = Vector3(0.5, 1.05, 0)
	body.add_child(_bolt)
	_leaf.add_child(body)
	add_child(_leaf)
	_rooms = door.affine_inverse() * (house["frame"] as Transform3D)
	# The steps of the porch: a smooth slope from the ground up to the threshold, as on the stairs of entrances.
	var steps := StaticBody3D.new()
	var slope := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for x: float in [-0.9, 0.9]:
		for q: Vector2 in [Vector2(0.05, 0.0), Vector2(0.6, 0.0), Vector2(1.6, -0.55), Vector2(0.05, -0.55)]:
			pts.append(Vector3(x, q.y, q.x))
	slope.points = pts
	var c := CollisionShape3D.new()
	c.shape = slope
	steps.add_child(c)
	add_child(steps)
	set_physics_process(false)

func _enter_tree() -> void:
	all.append(self)

func _exit_tree() -> void:
	all.erase(self)
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _ready_flat:
		_ready_flat.free()
		_ready_flat = null

## The door of a house that the player can use from this place, or null.
static func near(p: Vector3) -> Home:
	for h in all:
		var q := h.to_local(p)
		if absf(q.x) < 1.0 and absf(q.z) < 1.4 and absf(q.y) < 1.4:
			return h
	return null

func use() -> void:
	want = not want
	if want and _flat == null and _task < 0:
		_task = WorkerThreadPool.add_task(_make)
	set_physics_process(true)

## Runs in a worker thread.
func _make() -> void:
	var f := Flat.new()
	var spec: Dictionary = plan["spec"].duplicate()
	spec["seed"] = hash(number)
	f.setup(_mats, spec)
	f.transform = _rooms
	_ready_flat = f

func _physics_process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_flat = _ready_flat
		_ready_flat = null
		add_child(_flat)
	var p := to_local(Walker.me.global_position) if is_instance_valid(Walker.me) else Vector3(0, 0, 99)
	if want and p.z > 0.0 and Vector2(p.x, p.z).length() > 5.0:
		want = false                           # it closes behind a player who went away
	var goal := 1.0 if want and _flat != null else 0.0
	if goal < open and Vector2(p.x, p.z).length() < 0.9 and absf(p.y) < 2.0:
		goal = open                            # somebody stands in the door
	if open != goal:
		open = move_toward(open, goal, delta * 1.6)
		_leaf.rotation.y = smoothstep(0.0, 1.0, open) * 1.6
		_bolt.disabled = open > 0.6
	if _flat and p.length() > DROP:
		_flat.queue_free()
		_flat = null
	if open == 0.0 and _task < 0 and (_flat == null or p.length() > 20.0):
		set_physics_process(_flat != null)
