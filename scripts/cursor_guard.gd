extends Node

## Global always-running safety manager guaranteeing the player can never get
## permanently trapped without a cursor or stuck paused across scene transitions.

signal emergency_unlock_requested
signal focus_lost_pause_requested

var mouse_sensitivity: float = 0.0025
var _last_scene_path: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	unlock_cursor()


func _process(_delta: float) -> void:
	var cs := get_tree().current_scene
	if cs == null:
		return
	var path := String(cs.scene_file_path)
	if path != _last_scene_path:
		_last_scene_path = path
		# Every time we enter a menu scene, unconditionally unpause & release cursor
		if path.ends_with("main.tscn"):
			Engine.time_scale = 1.0
			get_tree().paused = false
			unlock_cursor()

	# Extra safety net: if on main.tscn, never let any stray script trap the cursor
	if path.ends_with("main.tscn"):
		if get_tree().paused:
			get_tree().paused = false
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		# F10 or Ctrl+Shift+U always unlocks the cursor immediately, even if paused
		var panic_combo: bool = (
			event.keycode == KEY_F10
			or (event.keycode == KEY_U and event.ctrl_pressed and event.shift_pressed)
		)
		if panic_combo:
			unlock_cursor()
			emergency_unlock_requested.emit()
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		unlock_cursor()
		var cs := get_tree().current_scene
		if cs and not String(cs.scene_file_path).ends_with("main.tscn"):
			focus_lost_pause_requested.emit()


func unlock_cursor() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func lock_cursor() -> void:
	if get_tree().paused:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func return_to_main_menu() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	unlock_cursor()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func quit_game() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	unlock_cursor()
	get_tree().quit()
