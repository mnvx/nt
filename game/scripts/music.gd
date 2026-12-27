extends AudioStreamPlayer
## Plays the mp3 files of the folder "music" next to "game" in random order.
## Every file sounds once before any of them comes again, and never twice in a row.
## What is left to play is kept between the starts of the game, so each start goes on with another song.

const MEMORY := "user://music.cfg"

var folder := ProjectSettings.globalize_path("res://").path_join("../music").simplify_path()
var muted := false
var last := ""                     # the file that plays now or was the last one
var _queue: Array[String] = []
var _broken := {}                  # files that could not be played
var _job := -1
var _loaded: AudioStreamMP3
var _dice := RandomNumberGenerator.new()

func _ready() -> void:
	volume_db = -10.0
	finished.connect(next)
	_dice.seed = hash([Time.get_unix_time_from_system(), Time.get_ticks_usec(), OS.get_process_id()])
	var memory := ConfigFile.new()
	if memory.load(MEMORY) == OK:
		last = memory.get_value("music", "last", "")
		_queue.assign(memory.get_value("music", "queue", []))
	next()

func _process(_delta: float) -> void:
	if _job < 0 or not WorkerThreadPool.is_task_completed(_job):
		return
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	if _loaded == null or _loaded.get_length() <= 0.0:
		push_warning("Music: cannot play " + last)
		_broken[last] = true
		next()
		return
	stream = _loaded
	play()
	stream_paused = muted

func next() -> void:
	if _job >= 0:
		return
	# The folder is read again every time, so new files are heard without a restart.
	var files := _files()
	_queue = _queue.filter(func(f: String) -> bool: return f in files)
	if _queue.is_empty():
		_queue = files
		for i in range(_queue.size() - 1, 0, -1):
			var k := _dice.randi_range(0, i)
			var f := _queue[i]
			_queue[i] = _queue[k]
			_queue[k] = f
		if _queue.size() > 1 and _queue[-1] == last:
			_queue.push_front(_queue.pop_back())
	if _queue.is_empty():
		return
	last = _queue.pop_back()
	var memory := ConfigFile.new()
	memory.set_value("music", "last", last)
	memory.set_value("music", "queue", _queue)
	memory.save(MEMORY)
	var path := folder.path_join(last)
	_job = WorkerThreadPool.add_task(func() -> void: _loaded = AudioStreamMP3.load_from_file(path))

func toggle() -> void:
	muted = not muted
	stream_paused = muted
	if not muted and not has_stream_playback():
		next()                     # nothing has played yet: maybe there are files now

func _files() -> Array[String]:
	var out: Array[String] = []
	if not DirAccess.dir_exists_absolute(folder):
		return out
	for f in DirAccess.get_files_at(folder):
		if f.get_extension().to_lower() == "mp3" and not f.begins_with(".") and not _broken.has(f):
			out.append(f)
	return out

func _exit_tree() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
