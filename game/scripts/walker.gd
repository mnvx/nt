class_name Walker
extends CharacterBody3D
## The player on foot, first person.

const WALK := 1.9
const RUN := 5.2

static var me: Walker                  # automatic doors look for the player

var active := true
var pitch := 0.0
var bob := 0.0

func _ready() -> void:
	me = self
	var c := CollisionShape3D.new()
	var s := CapsuleShape3D.new()
	s.radius = 0.28
	s.height = 1.75
	c.shape = s
	c.position.y = 0.875
	add_child(c)
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50)
	wall_min_slide_angle = 0.0          # else a runner sticks to the corners of narrow staircases
	floor_block_on_wall = false

func _physics_process(delta: float) -> void:
	if not active:
		return
	var dir := global_basis * Vector3(Yard.axis(KEY_A, KEY_D), 0, Yard.axis(KEY_W, KEY_S))
	dir = dir.limit_length(1.0)
	var top := RUN if Input.is_physical_key_pressed(KEY_SHIFT) else WALK
	var flat := Vector3(velocity.x, 0, velocity.z).move_toward(dir * top, (14.0 if is_on_floor() else 3.0) * delta)
	velocity = Vector3(flat.x, velocity.y - 12.0 * delta, flat.z)
	if is_on_floor():
		velocity.y = maxf(velocity.y, -1.0)
		if Input.is_physical_key_pressed(KEY_SPACE):
			velocity.y = 4.0
		bob += flat.length() * delta
	move_and_slide()

func eye() -> Transform3D:
	var t := get_global_transform_interpolated()
	t.origin += Vector3.UP * (1.66 + 0.018 * sin(bob * 4.2))
	return t * Transform3D(Basis(Vector3.RIGHT, pitch), Vector3.ZERO)
