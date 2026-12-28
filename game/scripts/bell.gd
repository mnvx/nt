class_name Bell
extends Node3D
## Door bells. A door that does not open rings when the player presses E at it, every door with its own of ten bells.
## The sounds are made here, not read from files. A Bell node stands at a closed door of a house; the doors of the flats
## on the landings ring through Stairs.bell_near.

const RATE := 22050
const KINDS := 10

static var all: Array[Bell] = []
static var _sounds := {}

var number := 0

func _enter_tree() -> void:
	all.append(self)

func _exit_tree() -> void:
	all.erase(self)

## The bell at a closed door of a house that the player can reach from this place, or null.
static func near(p: Vector3) -> Bell:
	for b in all:
		var q := b.to_local(p)
		if absf(q.x) < 1.2 and q.z > -0.3 and q.z < 1.6 and absf(q.y) < 1.5:
			return b
	return null

func press() -> void:
	ring(self, Vector3(0.7, 1.4, 0.05), number)

## Rings the bell of the door `id` at this place in the axes of `owner_`.
static func ring(owner_: Node3D, at: Vector3, id: int) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = sound(posmod(hash(id), KINDS))
	p.position = at
	p.unit_size = 4.0
	p.volume_db = -6.0
	owner_.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

## One of the bells, made once.
static func sound(kind: int) -> AudioStreamWAV:
	if _sounds.has(kind):
		return _sounds[kind]
	var length := [1.6, 1.3, 1.2, 1.5, 2.6, 1.1, 1.2, 0.6, 1.2, 1.7][kind] as float
	var n := int(RATE * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = kind
	for i in n:
		var t := float(i) / RATE
		data.encode_s16(i * 2, int(clampf(_sample(kind, t, r), -1.0, 1.0) * 24000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	_sounds[kind] = s
	return s

## A struck bell: a tone and its partial, dying out.
static func _bell(f: float, t: float, decay := 3.0) -> float:
	if t < 0.0:
		return 0.0
	return (sin(TAU * f * t) * 0.6 + sin(TAU * f * 2.76 * t) * 0.2 + sin(TAU * f * 5.4 * t) * 0.08) * exp(-t * decay) * minf(1.0, t * 300.0)

## Notes one after another: frequencies, the time between them.
static func _notes(fs: Array, step: float, t: float, decay := 3.0) -> float:
	var v := 0.0
	for k in fs.size():
		v += _bell(fs[k], t - k * step, decay)
	return v * 0.8

static func _sample(kind: int, t: float, r: RandomNumberGenerator) -> float:
	match kind:
		0:                                   # ding-dong
			return _notes([659.3, 523.3], 0.55, t, 2.6)
		1:                                   # the buzzer of an old Soviet flat
			var on := 1.0 if t < 1.1 else 0.0
			return on * (signf(sin(TAU * 220.0 * t)) * 0.25 + sin(TAU * 440.0 * t) * 0.15 + r.randf_range(-0.08, 0.08)) * minf(1.0, t * 80.0)
		2:                                   # a bird: three chirps going up
			var k := floorf(t / 0.32)
			var u := t - k * 0.32
			if k > 2.0 or u > 0.16:
				return 0.0
			return sin(TAU * (2200.0 + u * 9000.0) * u) * 0.5 * sin(PI * u / 0.16)
		3:                                   # three notes up
			return _notes([1046.5, 1318.5, 1568.0], 0.28, t, 3.5)
		4:                                   # the chime of the big clock
			return _notes([659.3, 523.3, 587.3, 392.0], 0.6, t, 1.8)
		5:                                   # an electric trill
			return (0.4 if fmod(t * 24.0, 2.0) < 1.0 else -0.4) * sin(TAU * (1000.0 if fmod(t * 12.0, 2.0) < 1.0 else 820.0) * t) * (1.0 if t < 1.0 else 0.0)
		6:                                   # a real bell with a small hammer
			var hit := fmod(t, 0.04) / 0.04
			return sin(TAU * 1800.0 * t) * (0.6 - hit * 0.4) * (1.0 if t < 1.0 else exp(-(t - 1.0) * 12.0)) + sin(TAU * 2730.0 * t) * 0.15 * exp(-hit * 4.0)
		7:                                   # two short beeps
			return sin(TAU * 1500.0 * t) * 0.5 * (1.0 if t < 0.15 or (t > 0.3 and t < 0.45) else 0.0)
		8:                                   # wooden keys going down
			return _notes([1568.0, 1318.5, 1046.5, 784.0], 0.18, t, 7.0)
	# An old low rattle, twice.
	var on := 1.0 if t < 0.6 or (t > 0.9 and t < 1.5) else 0.0
	return on * (sin(TAU * 120.0 * t) * 0.3 + sin(TAU * 240.0 * t) * 0.2 + sin(TAU * 360.0 * t) * 0.1) * (0.6 + 0.4 * signf(sin(TAU * 30.0 * t)))
