extends Control

enum Screen {
	MAIN_MENU,
	HOW_TO_PLAY,
	OPTIONS,
	HOST,
	JOIN,
	PUBLIC_LOBBIES,
	LIVE_LOBBY,
}

var _panels: Dictionary = {}
var _public_lobbies: Array[Dictionary] = [
	{"code": "PUB-1042", "theme": "Sci-Fi", "difficulty": "Normal", "players": 2, "max_players": 4},
	{"code": "PUB-8831", "theme": "Forest", "difficulty": "Hard", "players": 3, "max_players": 4},
]
var _current_lobby: Dictionary = {}

# Host controls
var _host_privacy_btn: OptionButton
var _host_theme_btn: OptionButton
var _host_diff_btn: OptionButton
var _host_players_spin: SpinBox
var _host_code_label: Label

# Join controls
var _join_code_input: LineEdit
var _join_status_label: Label
var _public_list_box: VBoxContainer

# Live lobby controls
var _lobby_title_label: Label
var _lobby_info_label: Label
var _lobby_players_box: VBoxContainer


func _ready() -> void:
	_build_all_screens()
	_show_screen(Screen.MAIN_MENU)


func _build_all_screens() -> void:
	_panels[Screen.MAIN_MENU] = _build_main_menu()
	_panels[Screen.HOW_TO_PLAY] = _build_how_to_play()
	_panels[Screen.OPTIONS] = _build_options()
	_panels[Screen.HOST] = _build_host()
	_panels[Screen.JOIN] = _build_join()
	_panels[Screen.PUBLIC_LOBBIES] = _build_public_lobbies()
	_panels[Screen.LIVE_LOBBY] = _build_live_lobby()

	for panel in _panels.values():
		add_child(panel)


func _show_screen(screen: Screen) -> void:
	for key in _panels:
		_panels[key].visible = (key == screen)


func _create_panel_card(title_text: String, min_size := Vector2(400, 0)) -> Dictionary:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	margin.custom_minimum_size = Vector2(min_size.x + 48, 0)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 32)

	var v_center := CenterContainer.new()
	v_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(v_center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.85)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.35, 0.45, 0.65, 0.9)
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", style)
	v_center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	vbox.add_child(title)

	return {"root": margin, "vbox": vbox}


func _add_button(parent: Control, text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 40)
	btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn


# --- 1. Main Menu ---
func _build_main_menu() -> Control:
	var card := _create_panel_card("MAIN MENU", Vector2(360, 0))
	var vbox: VBoxContainer = card["vbox"]
	_add_button(vbox, "Host", func():
		_regenerate_room_code()
		_show_screen(Screen.HOST)
	)
	_add_button(vbox, "Join", func():
		_join_status_label.text = ""
		_show_screen(Screen.JOIN)
	)
	_add_button(vbox, "How to Play?", func(): get_tree().change_scene_to_file("res://scenes/tutorial_room.tscn"))
	_add_button(vbox, "Quick Play (Test)", func(): get_tree().change_scene_to_file("res://scenes/game_world.tscn"))
	_add_button(vbox, "Options / Settings", func(): _show_screen(Screen.OPTIONS))
	if not OS.has_feature("web"):
		_add_button(vbox, "Quit", func(): get_tree().quit())
	return card["root"]


# --- 2. How to Play ---
func _build_how_to_play() -> Control:
	var card := _create_panel_card("HOW TO PLAY?", Vector2(460, 0))
	var vbox: VBoxContainer = card["vbox"]
	var info := Label.new()
	info.text = "• Host a Private or Public lobby (up to 4 players).\n• Share your Room Code for private games.\n• Or browse Public Lobbies to join an open match."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(info)
	_add_button(vbox, "Back", func(): _show_screen(Screen.MAIN_MENU))
	return card["root"]


# --- 3. Options / Settings ---
func _build_options() -> Control:
	var card := _create_panel_card("OPTIONS / SETTINGS", Vector2(460, 0))
	var vbox: VBoxContainer = card["vbox"]

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 200)
	vbox.add_child(tabs)

	var audio := VBoxContainer.new()
	audio.name = "Audio"
	var vol_label := Label.new()
	vol_label.text = "Master Volume"
	audio.add_child(vol_label)
	var vol_slider := HSlider.new()
	vol_slider.value = 80
	audio.add_child(vol_slider)
	tabs.add_child(audio)

	var graphics := VBoxContainer.new()
	graphics.name = "Graphics"
	var fs_check := CheckBox.new()
	fs_check.text = "Fullscreen"
	fs_check.toggled.connect(func(on: bool):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	)
	graphics.add_child(fs_check)
	tabs.add_child(graphics)

	var controls := VBoxContainer.new()
	controls.name = "Controls"
	var ctrl_label := Label.new()
	ctrl_label.text = "WASD - Move\nMouse - Look\nEsc - Pause"
	controls.add_child(ctrl_label)
	tabs.add_child(controls)

	_add_button(vbox, "Back", func(): _show_screen(Screen.MAIN_MENU))
	return card["root"]


# --- 4. Host / Server Options ---
func _build_host() -> Control:
	var card := _create_panel_card("HOST - SERVER OPTIONS", Vector2(480, 0))
	var vbox: VBoxContainer = card["vbox"]

	_host_privacy_btn = _add_option_row(vbox, "Privacy", ["Private", "Public"])
	_host_theme_btn = _add_option_row(vbox, "Lobby Theme", ["Winter", "Autumn", "Summer"])
	_host_diff_btn = _add_option_row(vbox, "Difficulty", ["Easy", "Normal", "Hard"])

	var players_row := HBoxContainer.new()
	var players_lbl := Label.new()
	players_lbl.text = "Max Players (max 4)"
	players_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_row.add_child(players_lbl)
	_host_players_spin = SpinBox.new()
	_host_players_spin.min_value = 1
	_host_players_spin.max_value = 4
	_host_players_spin.value = 4
	players_row.add_child(_host_players_spin)
	vbox.add_child(players_row)

	var code_row := HBoxContainer.new()
	_host_code_label = Label.new()
	_host_code_label.text = "Room Code: ----"
	_host_code_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(_host_code_label)
	_add_button(code_row, "New Code", _regenerate_room_code)
	vbox.add_child(code_row)

	_add_button(vbox, "Create Lobby", _on_create_lobby_pressed)
	_add_button(vbox, "Back", func(): _show_screen(Screen.MAIN_MENU))
	return card["root"]


func _add_option_row(parent: Control, label_text: String, items: Array[String]) -> OptionButton:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var opt := OptionButton.new()
	for item in items:
		opt.add_item(item)
	row.add_child(opt)
	parent.add_child(row)
	return opt


func _regenerate_room_code() -> void:
	var code := "RM-%04d" % randi_range(1000, 9999)
	_host_code_label.text = "Room Code: %s" % code
	_host_code_label.set_meta("code", code)


func _on_create_lobby_pressed() -> void:
	var is_public := (_host_privacy_btn.selected == 1)
	var lobby := {
		"code": _host_code_label.get_meta("code", "RM-0000"),
		"public": is_public,
		"theme": _host_theme_btn.get_item_text(_host_theme_btn.selected),
		"difficulty": _host_diff_btn.get_item_text(_host_diff_btn.selected),
		"players": 1,
		"max_players": int(_host_players_spin.value),
	}
	if is_public:
		_public_lobbies.append(lobby)
		_refresh_public_lobbies()
		_show_screen(Screen.PUBLIC_LOBBIES)
	else:
		_enter_live_lobby(lobby)


# --- 5. Join ---
func _build_join() -> Control:
	var card := _create_panel_card("JOIN GAME", Vector2(420, 0))
	var vbox: VBoxContainer = card["vbox"]

	_join_code_input = LineEdit.new()
	_join_code_input.placeholder_text = "Enter Room Code (e.g. RM-1234)"
	vbox.add_child(_join_code_input)

	_join_status_label = Label.new()
	_join_status_label.modulate = Color(1, 0.5, 0.5)
	vbox.add_child(_join_status_label)

	_add_button(vbox, "Join via Code", _on_join_by_code)
	_add_button(vbox, "Public Lobbies", func():
		_refresh_public_lobbies()
		_show_screen(Screen.PUBLIC_LOBBIES)
	)
	_add_button(vbox, "Back", func(): _show_screen(Screen.MAIN_MENU))
	return card["root"]


func _on_join_by_code() -> void:
	var code := _join_code_input.text.strip_edges()
	if code.is_empty():
		_join_status_label.text = "Please enter a room code."
		return
	_enter_live_lobby({
		"code": code,
		"public": false,
		"theme": "Default",
		"difficulty": "Normal",
		"players": 2,
		"max_players": 4,
	})


# --- 6. Public Lobby List ---
func _build_public_lobbies() -> Control:
	var card := _create_panel_card("PUBLIC LOBBY LIST", Vector2(520, 0))
	var vbox: VBoxContainer = card["vbox"]

	_public_list_box = VBoxContainer.new()
	_public_list_box.add_theme_constant_override("separation", 8)
	vbox.add_child(_public_list_box)

	_add_button(vbox, "Refresh", _refresh_public_lobbies)
	_add_button(vbox, "Back", func(): _show_screen(Screen.JOIN))
	return card["root"]


func _refresh_public_lobbies() -> void:
	for child in _public_list_box.get_children():
		child.queue_free()
	for lobby in _public_lobbies:
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = "%s | %s | %s (%d/%d)" % [lobby["code"], lobby["theme"], lobby["difficulty"], lobby["players"], lobby["max_players"]]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		_add_button(row, "Join", func(): _enter_live_lobby(lobby))
		_public_list_box.add_child(row)


# --- 7. Live Private Lobby ---
func _build_live_lobby() -> Control:
	var card := _create_panel_card("LIVE PRIVATE LOBBY", Vector2(480, 0))
	var vbox: VBoxContainer = card["vbox"]
	_lobby_title_label = vbox.get_child(0)

	_lobby_info_label = Label.new()
	_lobby_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_lobby_info_label)

	_lobby_players_box = VBoxContainer.new()
	vbox.add_child(_lobby_players_box)

	_add_button(vbox, "Start Game", _on_start_game_pressed)
	_add_button(vbox, "Leave Lobby", func(): _show_screen(Screen.MAIN_MENU))
	return card["root"]


func _on_start_game_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/game_world.tscn")


func _enter_live_lobby(lobby: Dictionary) -> void:
	_current_lobby = lobby
	_lobby_title_label.text = "LIVE %s LOBBY" % ("PUBLIC" if lobby.get("public", false) else "PRIVATE")
	_lobby_info_label.text = "Code: %s | Theme: %s | Difficulty: %s" % [lobby["code"], lobby["theme"], lobby["difficulty"]]

	for child in _lobby_players_box.get_children():
		child.queue_free()
	for i in range(lobby["max_players"]):
		var slot := Label.new()
		slot.text = "Slot %d: %s" % [i + 1, "Player (Connected)" if i < lobby["players"] else "Empty"]
		_lobby_players_box.add_child(slot)

	_show_screen(Screen.LIVE_LOBBY)
