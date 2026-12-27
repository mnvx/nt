extends Node
## The sounds of the car that the player drives. Files: proto/sounds.py.
## The physics of the car has no gears: the gear and the turns of the engine are worked out here from the speed, only for the ear.

const RPM: Array[float] = [850.0, 1500.0, 2500.0, 3800.0, 5400.0]      # the loops of an engine, as in proto/sounds.py
const IDLE := 850.0
# Whole ratios from the engine to the wheels.
const GEARS := {
	"lada": [14.3, 8.2, 5.3, 3.9, 3.2],
	"fusion": [14.6, 7.9, 5.2, 3.9, 3.1],
	"creta": [14.9, 8.3, 5.4, 4.1, 3.2],
}
const REVERSE := 13.8
const SHIFT := 0.32                # s, the clutch is pressed and the gas is off
const CATCH := {"lada": 1.05, "fusion": 0.8, "creta": 0.7}      # s, when the engine catches in the sound of the start, as in proto/sounds.py
const LOUD := {"lada": 0.0, "fusion": -3.0, "creta": -5.0}

var car: Car
var rpm := 0.0
var gear := 1                      # -1 is reverse
var shifts := 0                    # how many times the gear changed, for the tests
var crashes := 0
var honk := false
var _on: Array[AudioStreamPlayer] = []       # loops under load
var _off: Array[AudioStreamPlayer] = []      # the same without gas
var _start: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _squeal: AudioStreamPlayer
var _roll: AudioStreamPlayer
var _grass: AudioStreamPlayer
var _shift: AudioStreamPlayer
var _gravel: AudioStreamPlayer
var _joint: AudioStreamPlayer
var _knocks := 0                   # of the car that have sounded already
var _since_knock := 9.0
var _hit: AudioStreamPlayer
var _files := {}
var _state := "none"               # none, crank, run, stop
var _time := 0.0                   # s in this state
var _clutch := 0.0
var _load := 0.0                   # 0..1, smooth gas
var _since_shift := 0.0
var _since_hit := 9.0
var _last := Vector3.ZERO
var _slow := 0.0                   # m/s2, smooth braking

func _ready() -> void:
	process_physics_priority = 10             # after the car
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())      # a crash over the music does not crackle
	for i in RPM.size():
		_on.append(_player())
		_off.append(_player())
	_start = _player(-7.0)
	_horn = _player()
	_squeal = _player()
	_roll = _player()
	_grass = _player()
	_shift = _player(-15.0)
	_hit = _player()
	_gravel = _player()
	_joint = _player()
	_gravel.stream = _file("gravel", true)
	_joint.stream = _file("joint")
	_joint.max_polyphony = 3
	_squeal.stream = _file("squeal", true)
	_roll.stream = _file("roll", true)
	_grass.stream = _file("grass", true)
	_shift.stream = _file("shift")
	for f in ["hit", "crash1", "crash2"]:
		_file(f)

func _player(volume := -80.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.volume_db = volume
	add_child(p)
	return p

func _file(name_: String, loop := false) -> AudioStreamWAV:
	if not _files.has(name_):
		var s := AudioStreamWAV.load_from_file("res://sounds/%s.wav" % name_)
		if loop:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_end = s.data.size() / 2
		_files[name_] = s
	return _files[name_]

## The player sat down in this car.
func enter(c: Car) -> void:
	_leave_old()
	car = c
	car.contact_monitor = true
	car.max_contacts_reported = 4
	for i in RPM.size():
		_on[i].stream = _file("%s_%d_on" % [car.kind, RPM[i]], true)
		_off[i].stream = _file("%s_%d_off" % [car.kind, RPM[i]], true)
	_start.stream = _file(car.kind + "_start")
	_horn.stream = _file(car.kind + "_horn", true)
	_start.volume_db = LOUD[car.kind] * 0.7
	_start.play()
	_go("crank")
	rpm = 0.0
	gear = 1
	_load = 0.0
	_last = car.linear_velocity
	_since_hit = 0.0
	_knocks = car.knocks

## The player got out: the engine stops.
func leave() -> void:
	honk = false
	_start.stop()
	if _state != "none":
		_go("stop")

func _leave_old() -> void:
	if car:
		car.contact_monitor = false

func _go(state: String) -> void:
	_state = state
	_time = 0.0

func _physics_process(delta: float) -> void:
	if _state == "none":
		return
	_time += delta
	honk = car.driven and Input.is_physical_key_pressed(KEY_G)
	_engine(delta)
	_tires(delta)
	_bumps(delta)
	_loud(_horn, 0.5 if honk and _state != "stop" else 0.0, delta * 25.0)

func _engine(delta: float) -> void:
	var gas := 0.0
	if _state != "stop" and car.driven:
		gas = absf(car.engine_force) * 2.0 / (minf(car.spec.pull, car.spec.power / maxf(absf(car.speed), 1.0)) if car.engine_force > 0.0 else Car.REVERSE_FORCE)
	match _state:
		"crank":
			var catch: float = CATCH[car.kind]
			if gas > 0.0 and _time > 0.4 and _time < catch - 0.1:
				_time = catch - 0.05               # in a hurry it starts at once
				_start.play(_time)
			if _time > catch + 0.45:
				_go("run")                         # the sound of the start fades by itself
				rpm = 1700.0
		"stop":
			rpm = move_toward(rpm, 0.0, 1400.0 * delta)
			if _time > 0.8:
				_go("none")
				_leave_old()
				for p: AudioStreamPlayer in _on + _off + [_horn, _squeal, _roll, _grass, _gravel]:
					p.stop()
				return
		"run":
			_gears(gas, delta)
	_load = move_toward(_load, gas if _clutch <= 0.0 else 0.0, delta * 9.0)
	var alive := 0.0
	if _state == "run":
		alive = sqrt(minf(1.0, _time / 0.55))
	elif _state == "stop":
		alive = clampf(1.0 - _time / 0.7, 0.0, 1.0)
	# Two neighbor loops sound together, each a bit faster or slower than it was made.
	var volume := alive * db_to_linear(LOUD[car.kind] - 9.0) * (0.5 + 0.35 * rpm / 5000.0 + 0.4 * _load)
	for i in RPM.size():
		var share := 0.0
		if rpm <= RPM[0]:
			share = 1.0 if i == 0 else 0.0
		elif i > 0 and rpm > RPM[i - 1] and rpm <= RPM[i]:
			share = inverse_lerp(RPM[i - 1], RPM[i], rpm)
		elif i < RPM.size() - 1 and rpm > RPM[i] and rpm <= RPM[i + 1]:
			share = 1.0 - inverse_lerp(RPM[i], RPM[i + 1], rpm)
		elif i == RPM.size() - 1 and rpm > RPM[i]:
			share = 1.0
		share = sqrt(share) * volume
		for p: Array in [[_on[i], sqrt(_load)], [_off[i], sqrt(1.0 - _load)]]:
			_loud(p[0], share * p[1], 1.0)
			p[0].pitch_scale = clampf(rpm / RPM[i], 0.25, 2.0)

## The gears change by themselves, as in an automatic box with the habits of a calm driver.
func _gears(gas: float, delta: float) -> void:
	var v := car.speed
	var ratios: Array = GEARS[car.kind]
	var turns := absf(v) / (TAU * car._wheels[0].wheel_radius) * 60.0
	_clutch -= delta
	_since_shift += delta
	var before := gear
	if car.engine_force < 0.0 and v < 0.4:
		gear = -1
	elif gear == -1:
		if car.engine_force > 0.0 or v > 0.4:
			gear = 1
	elif _since_shift > 0.7:
		var now: float = turns * ratios[gear - 1]
		if gear < 5 and now > lerpf(2500.0, 3500.0, gas) and gas > 0.0:
			gear += 1
		elif gear > 1 and now < (1500.0 if gas > 0.0 else 1150.0):
			gear -= 1
			# Hard braking goes through several gears, the driver takes only the right one.
			while gear > 1 and turns * ratios[gear - 1] < 1500.0:
				gear -= 1
	if gear != before:
		shifts += 1
		_since_shift = 0.0
		_clutch = SHIFT
		if absf(v) > 0.5:
			_shift.play()
	var ratio: float = REVERSE if gear == -1 else ratios[gear - 1]
	var want := turns * ratio
	if gas > 0.0 and absf(gear) == 1:
		want = maxf(want, 2100.0)                   # the clutch slips when the car starts to move
	if _time < 1.4:
		want = maxf(want, 1000.0 + 700.0 * exp(-_time / 0.45) - 150.0 * _time)     # the roar after the start falls to idle
	want = clampf(want, IDLE + 18.0 * sin(_time * 5.0) + 12.0 * sin(_time * 13.7), 5800.0)
	rpm = lerpf(rpm, want, 1.0 - exp(-delta * (7.0 if _clutch > 0.0 else 14.0)))

func _tires(delta: float) -> void:
	var v := car.linear_velocity
	var fast := v.length()
	var ground := 0
	for w in car._wheels:
		ground += int(w.is_in_contact())
	var slip := 0.0
	var side := absf(v.dot(car.global_basis.x))
	var ahead := (car.speed - _last.dot(car.global_basis.z)) / delta * signf(car.speed)
	_slow = lerpf(_slow, clampf(-ahead, -12.0, 12.0), 1.0 - exp(-delta * 20.0))
	if ground >= 2 and fast > 2.0:
		slip = clampf(maxf(smoothstep(4.5, 9.0, _slow), smoothstep(1.2, 4.0, side)), 0.0, 1.0) * smoothstep(2.0, 6.0, fast)
	var hard := _asphalt(car.global_position)
	var loose := car.pave == Tile.Pave.GRAVEL
	if car.pave in [Tile.Pave.SOIL, Tile.Pave.RUTS, Tile.Pave.GRAVEL]:
		hard = 0.0
	var alive := 0.0 if _state == "stop" else 1.0
	_loud(_squeal, slip * hard * 0.42 * alive, delta * 9.0)
	_squeal.pitch_scale = 0.86 + 0.2 * clampf(fast / 20.0, 0.0, 1.0) + 0.06 * slip
	var share := clampf(fast / 25.0, 0.0, 1.3) if ground > 0 else 0.0
	# Stones and slabs are louder than asphalt.
	_loud(_roll, share * (0.24 if car.pave == Tile.Pave.ASPHALT else 0.55 if car.pave == Tile.Pave.SETT else 0.34) * hard, delta * 4.0)
	_roll.pitch_scale = 0.75 + 0.4 * share
	_loud(_gravel, minf(1.0, share * 1.9) * 0.5 + slip * 0.3 if loose and ground > 0 else 0.0, delta * 4.0)
	_gravel.pitch_scale = 0.75 + 0.45 * share
	_since_knock += delta
	if car.knocks != _knocks:
		_knocks = car.knocks
		if _since_knock > 0.045:
			_since_knock = 0.0
			_joint.volume_db = lerpf(-17.0, -5.0, clampf(fast / 14.0, 0.0, 1.0))
			_joint.pitch_scale = randf_range(0.88, 1.12)
			_joint.play()
	_loud(_grass, (minf(1.0, share * 1.6) * 0.45 + slip * 0.35) * (0.0 if loose else 1.0 - hard), delta * 4.0)
	_grass.pitch_scale = 0.7 + 0.5 * share

func _bumps(delta: float) -> void:
	_since_hit += delta
	var jump := (car.linear_velocity - _last).length()
	_last = car.linear_velocity
	# Brakes and springs change the speed little by little, only a blow does it at once.
	if jump < 0.45 or _since_hit < 0.18 or car.get_contact_count() == 0:
		return
	_since_hit = 0.0
	crashes += 1
	_hit.stream = _file("hit" if jump < 2.6 else "crash%d" % randi_range(1, 2))
	_hit.volume_db = lerpf(-16.0, -2.0, smoothstep(0.4, 2.6, jump)) if jump < 2.6 else lerpf(-8.0, -2.0, smoothstep(2.6, 9.0, jump))
	_hit.pitch_scale = randf_range(0.9, 1.1)
	_hit.play()

## Share of asphalt under this point, 0..1.
func _asphalt(p: Vector3) -> float:
	var t: Tile = World.tiles.get(World.key_of(p))
	if t == null or t.asphalt.is_empty():
		return 0.0
	var o := p - Tile.origin(t.key)
	return t.asphalt[clampi(roundi(o.x * 2.0), 0, Tile.SUB - 1) + clampi(roundi((o.z + Tile.SIZE) * 2.0), 0, Tile.SUB - 1) * Tile.SUB] / 255.0

## Moves the volume of a loop, by not more than `step`. A silent loop does not play at all.
func _loud(p: AudioStreamPlayer, share: float, step: float) -> void:
	var now := move_toward(db_to_linear(p.volume_db) if p.playing else 0.0, share, step)
	if now < 0.001:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(now)
	if not p.playing:
		p.play()
