class_name Game
extends Node
## The whole program: the menu, and one city at a time under it.
## With --menu in the command line it begins with the menu, without it right in the city.

var yard: Yard
var menu: CanvasLayer

func _ready() -> void:
	menu = load("res://scripts/menu.gd").new()
	menu.game = self
	add_child(menu)
	if OS.get_cmdline_user_args().has("--menu"):
		menu.open()
	else:
		_enter("")

func _enter(city: String) -> void:
	World.wanted = city
	yard = Yard.new()
	yard.name = "Yard"
	yard.game = self
	add_child(yard)

## Leaves this city and starts another one, or the same one from the beginning.
func change(city: String) -> void:
	if yard:
		yard.queue_free()
		yard = null
		while has_node("Yard"):
			await get_tree().process_frame
		# Ready meshes keep the materials of the old city, its lights would not obey the new one.
		Tile.forget()
		Stairs.forget()
		Walker.me = null
	get_tree().paused = false
	_enter(city)
