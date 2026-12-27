extends CanvasLayer
## The menu: go on, choose a city, quit. It opens at the start and with a double Esc in the game, the game waits meanwhile.

const TINT := Color(0.04, 0.05, 0.08)
const GOLD := Color(1.0, 0.76, 0.18)

var game: Game
var busy := false                      # a city is loading
var _root := Control.new()
var _screen := Vector2.ZERO

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	visible = false
	add_child(_root)

## The cities whose maps are ready: [name, title].
static func cities() -> Array:
	var out := []
	for f in DirAccess.get_files_at("res://cities"):
		var name_ := f.get_basename()
		if f.get_extension() == "json" and FileAccess.file_exists("res://data/%s/world.json" % name_) and FileAccess.file_exists("res://data/%s/tiles/horizon.far" % name_):
			var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://cities/" + f))
			if d is Dictionary:
				out.append([name_, title_of(name_, d)])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] == "moscow" or b[0] != "moscow" and a[1].naturalnocasecmp_to(b[1]) < 0)
	return out

## make city writes the full address from the map. Two parts of it are enough, without the number of the house.
static func title_of(name_: String, d: Dictionary) -> String:
	if d.has("title"):
		return d["title"]
	var parts: Array[String] = []
	for p: String in String(d.get("name", name_)).split(","):
		if not p.strip_edges().is_valid_int() and p.strip_edges() != "" and parts.size() < 2:
			parts.append(p.strip_edges())
	return ", ".join(parts) if not parts.is_empty() else name_

func open() -> void:
	if visible:
		return
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_signs(false)
	_build()

func go_on() -> void:
	if busy or not game.yard:
		return
	visible = false
	_signs(true)
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## The words and the small map of the game would show through the menu.
func _signs(on: bool) -> void:
	if game.yard:
		game.yard.hud.visible = on
		game.yard.navigator.visible = on

func choose(city: String) -> void:
	if busy:
		return
	busy = true
	_build()
	for i in 2:                        # the word has to be seen before the long work
		await get_tree().process_frame
	await game.change(city)
	for i in 3:                        # the first pictures of a new city are slow
		await get_tree().process_frame
	busy = false
	visible = false

func _process(_delta: float) -> void:
	if visible and get_viewport().get_visible_rect().size != _screen:
		_build()

func _input(ev: InputEvent) -> void:
	if visible and ev is InputEventKey and ev.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if ev.pressed and not ev.echo:
			go_on()

func _build() -> void:
	for c in _root.get_children():
		_root.remove_child(c)
		c.queue_free()
	_screen = get_viewport().get_visible_rect().size
	_root.size = _screen
	var unit := clampf(_screen.y / 1000.0, 0.6, 2.4)
	if not game.yard:
		var sky := TextureRect.new()
		var dusk := Gradient.new()       # the evening sky over a dark city
		dusk.offsets = PackedFloat32Array([0.0, 0.5, 0.76, 0.86, 1.0])
		dusk.colors = PackedColorArray([Color(0.05, 0.07, 0.15), Color(0.19, 0.17, 0.31), Color(0.62, 0.33, 0.3), Color(0.93, 0.58, 0.31), Color(0.98, 0.75, 0.45)])
		var paint := GradientTexture2D.new()
		paint.gradient = dusk
		paint.fill_to = Vector2(0, 1)
		sky.texture = paint
		sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_fill(sky)
	var shade := ColorRect.new()
	shade.color = Color(TINT, 0.62 if game.yard else 0.25)
	_fill(shade)
	var middle := CenterContainer.new()
	_fill(middle)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", int(12 * unit))
	middle.add_child(list)
	_label(list, "Двор", 76 * unit, Color.WHITE)
	if busy:
		_label(list, "Загружаю город…", 28 * unit, GOLD)
		return
	var first: Button
	if game.yard:
		first = _button(list, "Продолжить", unit, go_on)
	var all := cities()
	_label(list, "Куда поедем" if not all.is_empty() else "Карт пока нет. Собери первую: make install", 24 * unit, Color(1, 1, 1, 0.65))
	# Many cities get a scroll bar, so the last button stays on the screen.
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(12 * unit))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(620, minf(all.size() * 77, 460)) * unit
	scroll.add_child(box)
	list.add_child(scroll)
	for c: Array in all:
		var here: bool = game.yard and c[0] == World.city
		var b := _button(box, c[1] + (" — сначала" if here else ""), unit, choose.bind(c[0]))
		if not first:
			first = b
	var quit := _button(list, "Выход", unit, func() -> void: get_tree().quit())
	(first if first else quit).grab_focus()

func _fill(c: Control) -> void:
	_root.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _label(to: Control, text: String, size: float, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", int(size))
	l.add_theme_color_override("font_color", color)
	to.add_child(l)

func _button(to: Control, text: String, unit: float, what: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.custom_minimum_size = Vector2(620, 64) * unit
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", int(27 * unit))
	for s: Array in [["normal", Color(0.12, 0.14, 0.19, 0.88), Color.TRANSPARENT], ["hover", Color(0.2, 0.23, 0.3, 0.95), Color.TRANSPARENT], ["pressed", Color(0.3, 0.26, 0.14, 0.95), GOLD], ["focus", Color.TRANSPARENT, GOLD]]:
		var box := StyleBoxFlat.new()
		box.bg_color = s[1]
		box.border_color = s[2]
		box.set_border_width_all(int(2 * unit) if s[2] != Color.TRANSPARENT else 0)
		box.set_corner_radius_all(int(12 * unit))
		box.set_content_margin_all(12 * unit)
		b.add_theme_stylebox_override(s[0], box)
	b.pressed.connect(what)
	to.add_child(b)
	return b
