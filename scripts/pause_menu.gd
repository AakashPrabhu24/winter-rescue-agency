class_name RescuePauseMenu
extends CanvasLayer

## Full always-responsive Pause Menu styled identically to the Rescue Agency main menu.
## Handles Resume, Settings (Audio/Sensitivity/Fullscreen/Day-Night), Controls,
## Respawn at HQ, Main Menu, and Quit Game with guaranteed cursor unlock.

signal pause_state_changed(is_paused: bool)

enum SubScreen { MAIN, SETTINGS, CONTROLS }

var is_open: bool = false
var recapture_on_close: bool = true

var _day_night: DayNightSystem
var _respawn_callback: Callable = Callable()
var _backdrop: ColorRect
var _rail: PanelContainer
var _screens: Dictionary = {}
var _vol_slider: HSlider
var _sens_slider: HSlider
var _sens_val_lbl: Label
var _fs_check: CheckBox
var _speed_opt: OptionButton
var _gfx_buttons: Dictionary = {}
var _gfx_desc_lbl: Label


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	_build_ui()
	_show_subscreen(SubScreen.MAIN)

	if has_node("/root/CursorGuard"):
		var cg := get_node("/root/CursorGuard")
		cg.emergency_unlock_requested.connect(_on_emergency_unlock)
		cg.focus_lost_pause_requested.connect(_on_focus_lost)


func configure(day_night: DayNightSystem = null, respawn_cb: Callable = Callable(), lock_mouse_on_resume := true) -> void:
	_day_night = day_night
	_respawn_callback = respawn_cb
	recapture_on_close = lock_mouse_on_resume
	if _screens.has(SubScreen.MAIN):
		var respawn_btn := _screens[SubScreen.MAIN].get_node_or_null("RespawnBtn") as Button
		if respawn_btn:
			respawn_btn.visible = _respawn_callback.is_valid()
	if _day_night and _screens.has(SubScreen.SETTINGS):
		var dn_box := _screens[SubScreen.SETTINGS].get_node_or_null("DayNightControls") as Control
		if dn_box:
			dn_box.visible = true


func _is_multiplayer_active() -> bool:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	return gs != null and bool(gs.get("multiplayer_active"))


func _set_local_player_input_blocked(blocked: bool) -> void:
	if not is_inside_tree():
		return
	var cs: Node = get_tree().current_scene
	if cs == null:
		return
	var p: Node = cs.get_node_or_null("Player")
	if p and p.has_method("set_input_blocked"):
		p.call("set_input_blocked", blocked)


func open() -> void:
	if is_open:
		if has_node("/root/CursorGuard"):
			get_node("/root/CursorGuard").unlock_cursor()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	is_open = true
	visible = true
	var mp_active: bool = _is_multiplayer_active()
	get_tree().paused = not mp_active
	Engine.time_scale = 1.0
	_set_local_player_input_blocked(true)
	if has_node("/root/CursorGuard"):
		get_node("/root/CursorGuard").unlock_cursor()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_subscreen(SubScreen.MAIN)
	pause_state_changed.emit(true)


func close(lock_cursor := true) -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	get_tree().paused = false
	_set_local_player_input_blocked(false)
	if lock_cursor and recapture_on_close:
		if has_node("/root/CursorGuard"):
			get_node("/root/CursorGuard").lock_cursor()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_state_changed.emit(false)


func toggle() -> void:
	if is_open:
		close(true)
	else:
		open()


func _on_emergency_unlock() -> void:
	# Never trap player: force open pause menu with visible cursor if not on main menu
	var cs := get_tree().current_scene
	if cs and String(cs.scene_file_path).ends_with("main.tscn"):
		return
	if not is_open:
		open()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_focus_lost() -> void:
	if not is_open:
		open()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			if is_open and _screens[SubScreen.MAIN].visible == false:
				_show_subscreen(SubScreen.MAIN)
			else:
				toggle()
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	# Dark translucent veil consuming stray clicks so they never recapture the mouse
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.04, 0.03, 0.07, 0.56)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	# Exact matte charcoal full-height rail matching the Rescue Agency main menu
	_rail = PanelContainer.new()
	_rail.anchor_left = 0.042
	_rail.anchor_right = 0.348
	_rail.anchor_top = 0.0
	_rail.anchor_bottom = 1.0
	var bg_tex := StyleBoxTexture.new()
	bg_tex.texture = RescueUITheme.get_dark_grain()
	bg_tex.content_margin_left = 26
	bg_tex.content_margin_right = 26
	bg_tex.content_margin_top = 34
	bg_tex.content_margin_bottom = 26
	_rail.add_theme_stylebox_override("panel", bg_tex)
	add_child(_rail)

	_screens[SubScreen.MAIN] = _build_main_pause()
	_screens[SubScreen.SETTINGS] = _build_settings_pause()
	_screens[SubScreen.CONTROLS] = _build_controls_pause()

	for s in _screens.values():
		_rail.add_child(s)


func _show_subscreen(screen: SubScreen) -> void:
	for k in _screens:
		_screens[k].visible = (k == screen)
	if screen == SubScreen.SETTINGS:
		_refresh_graphics_buttons()


func _make_root() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 11)
	return vb


func _build_title(top_word: String, bot_word: String, compact := false) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", -5 if not compact else -2)
	var sf := RescueUITheme.get_serif_font()

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	if not compact:
		row.add_child(RescueUITheme.TitleWing.new(false, Vector2(38, 16)))
	var tl := Label.new()
	tl.text = top_word
	if sf: tl.add_theme_font_override("font", sf)
	tl.add_theme_font_size_override("font_size", 40 if not compact else 28)
	tl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	tl.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.09, 0.96))
	tl.add_theme_constant_override("outline_size", 5)
	row.add_child(tl)
	if not compact:
		row.add_child(RescueUITheme.TitleWing.new(true, Vector2(38, 16)))
	vb.add_child(row)

	var bl := Label.new()
	bl.text = bot_word
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if sf: bl.add_theme_font_override("font", sf)
	bl.add_theme_font_size_override("font_size", 48 if not compact else 32)
	bl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	bl.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.09, 0.96))
	bl.add_theme_constant_override("outline_size", 5)
	vb.add_child(bl)

	var cw := CenterContainer.new()
	cw.add_child(RescueUITheme.TitleCrestDivider.new(Vector2(140 if not compact else 110, 26 if not compact else 20)))
	vb.add_child(cw)
	return vb


func _add_glyph_btn(parent: Control, label: String, cb: Callable, primary := false, glyph := "options", width := 248) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.custom_minimum_size = Vector2(304 if primary else width, 50 if primary else 40)
	RescueUITheme.style_button(btn, primary, RescueUITheme.ACCENT_PRIMARY, 18 if primary else 14)
	btn.pressed.connect(cb)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12 if primary else 10)
	btn.add_child(row)

	var gs := Vector2(46, 18) if primary else Vector2(26, 16)
	row.add_child(RescueUITheme.MenuGlyph.new(glyph, false, gs))

	var lbl := Label.new()
	lbl.text = label.to_upper()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var uf := RescueUITheme.get_ui_font()
	if uf: lbl.add_theme_font_override("font", uf)
	lbl.add_theme_font_size_override("font_size", 18 if primary else 14)
	lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	row.add_child(lbl)

	row.add_child(RescueUITheme.MenuGlyph.new(glyph, true, gs))
	parent.add_child(btn)
	return btn


func _add_spacer(parent: Control, expand := false, min_h := 10) -> void:
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, min_h)
	if expand:
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(sp)


func _build_main_pause() -> Control:
	var vb := _make_root()
	_add_spacer(vb, false, 16)
	vb.add_child(_build_title("GAME", "PAUSED", false))
	_add_spacer(vb, false, 20)

	_add_glyph_btn(vb, "RESUME", func(): close(true), true, "primary")
	_add_spacer(vb, false, 2)
	_add_glyph_btn(vb, "SETTINGS", func(): _show_subscreen(SubScreen.SETTINGS), false, "options")
	_add_glyph_btn(vb, "CONTROLS", func(): _show_subscreen(SubScreen.CONTROLS), false, "training")

	var respawn_btn := _add_glyph_btn(vb, "RESPAWN HQ", func():
		if _respawn_callback.is_valid():
			_respawn_callback.call()
		close(true)
	, false, "host")
	respawn_btn.name = "RespawnBtn"
	respawn_btn.visible = _respawn_callback.is_valid()

	_add_glyph_btn(vb, "MAIN MENU", func():
		is_open = false
		visible = false
		_set_local_player_input_blocked(false)
		var nm := get_node_or_null("/root/NetworkManager")
		if nm and nm.has_method("disconnect_from_server"):
			nm.call("disconnect_from_server", false)
		if has_node("/root/CursorGuard"):
			get_node("/root/CursorGuard").return_to_main_menu()
		else:
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			get_tree().change_scene_to_file("res://scenes/main.tscn")
	, false, "join")

	if not OS.has_feature("web"):
		_add_glyph_btn(vb, "QUIT GAME", func():
			if has_node("/root/CursorGuard"):
				get_node("/root/CursorGuard").quit_game()
			else:
				get_tree().quit()
		, false, "exit")

	_add_spacer(vb, true, 8)
	var foot := Label.new()
	foot.text = "[ESC / P] Resume  ·  [F10] Emergency Cursor Unlock"
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_theme_font_size_override("font_size", 11)
	foot.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	vb.add_child(foot)
	return vb


func _build_settings_pause() -> Control:
	var vb := _make_root()
	vb.add_child(_build_title("PAUSE", "SETTINGS", true))
	_add_spacer(vb, false, 8)

	# Master Volume
	var vl := Label.new()
	vl.text = "MASTER VOLUME"
	vl.add_theme_font_size_override("font_size", 11)
	vl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	vb.add_child(vl)
	_vol_slider = HSlider.new()
	_vol_slider.min_value = 0.0
	_vol_slider.max_value = 100.0
	_vol_slider.value = clampf(db_to_linear(AudioServer.get_bus_volume_db(0)) * 100.0, 0.0, 100.0)
	_vol_slider.value_changed.connect(func(v: float):
		var audio := get_node_or_null("/root/AudioManager")
		if audio: audio.set_master_volume(v / 100.0)
		else: AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.001, v / 100.0)))
	)
	vb.add_child(_vol_slider)
	var audio_manager := get_node_or_null("/root/AudioManager")
	if audio_manager:
		for setting in [{"label": "MUSIC VOLUME", "property": "music_volume", "method": "set_music_volume"}, {"label": "SOUND EFFECTS", "property": "sfx_volume", "method": "set_sfx_volume"}]:
			var audio_label := Label.new()
			audio_label.text = String(setting["label"])
			audio_label.add_theme_font_size_override("font_size", 11)
			audio_label.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
			vb.add_child(audio_label)
			var audio_slider := HSlider.new()
			audio_slider.min_value = 0.0
			audio_slider.max_value = 100.0
			audio_slider.value = float(audio_manager.get(String(setting["property"]))) * 100.0
			var method_name := StringName(setting["method"])
			audio_slider.value_changed.connect(func(v: float) -> void: audio_manager.call(method_name, v / 100.0))
			vb.add_child(audio_slider)
		var mute_audio := CheckBox.new()
		mute_audio.text = "Mute All Audio"
		mute_audio.button_pressed = bool(audio_manager.get("muted"))
		mute_audio.toggled.connect(func(on: bool) -> void: audio_manager.set_muted(on))
		vb.add_child(mute_audio)

	# Mouse Sensitivity
	var sr := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "MOUSE SENSITIVITY"
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.add_theme_font_size_override("font_size", 11)
	sl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	sr.add_child(sl)
	_sens_val_lbl = Label.new()
	_sens_val_lbl.text = "1.0×"
	_sens_val_lbl.add_theme_font_size_override("font_size", 11)
	sr.add_child(_sens_val_lbl)
	vb.add_child(sr)

	_sens_slider = HSlider.new()
	_sens_slider.min_value = 0.4
	_sens_slider.max_value = 2.5
	_sens_slider.step = 0.1
	_sens_slider.value = 1.0
	_sens_slider.value_changed.connect(func(v: float):
		_sens_val_lbl.text = "%.1f×" % v
		if has_node("/root/CursorGuard"):
			get_node("/root/CursorGuard").mouse_sensitivity = 0.0025 * v
	)
	vb.add_child(_sens_slider)

	# Fullscreen toggle
	_fs_check = CheckBox.new()
	_fs_check.text = "Fullscreen Display"
	_fs_check.button_pressed = (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
	_fs_check.toggled.connect(func(on: bool):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	)
	vb.add_child(_fs_check)

	# Render Distance / Graphics Quality Preset
	var gfxl := Label.new()
	gfxl.text = "RENDER DISTANCE & GRAPHICS"
	gfxl.add_theme_font_size_override("font_size", 11)
	gfxl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	vb.add_child(gfxl)

	var gfx_row := HBoxContainer.new()
	gfx_row.add_theme_constant_override("separation", 4)
	_gfx_buttons.clear()
	for g_entry in [["LOW", "low"], ["MEDIUM", "medium"], ["HIGH", "high"]]:
		var gb := Button.new()
		gb.text = g_entry[0]
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var gkey: String = g_entry[1]
		gb.pressed.connect(func():
			_select_graphics_preset(gkey)
		)
		gfx_row.add_child(gb)
		_gfx_buttons[gkey] = gb
	vb.add_child(gfx_row)

	_gfx_desc_lbl = Label.new()
	_gfx_desc_lbl.add_theme_font_size_override("font_size", 10)
	_gfx_desc_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	vb.add_child(_gfx_desc_lbl)
	_refresh_graphics_buttons()

	# Day/Night controls (shown whenever a DayNightSystem is connected)
	var dn_box := VBoxContainer.new()
	dn_box.name = "DayNightControls"
	dn_box.visible = (_day_night != null)
	dn_box.add_theme_constant_override("separation", 6)
	var dnl := Label.new()
	dnl.text = "DAY / NIGHT CYCLE (10M / 10M)"
	dnl.add_theme_font_size_override("font_size", 11)
	dnl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	dn_box.add_child(dnl)

	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 4)
	for entry in [["DAWN", "dawn"], ["DAY", "noon"], ["EVENING", "evening"], ["NIGHT", "night"]]:
		var pb := Button.new()
		pb.text = entry[0]
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = entry[1]
		RescueUITheme.style_pill_button(pb, false, RescueUITheme.ACCENT_PRIMARY)
		pb.pressed.connect(func():
			if _day_night:
				_day_night.jump_to_phase(key)
		)
		prow.add_child(pb)
	dn_box.add_child(prow)

	_speed_opt = OptionButton.new()
	for s in ["1× (Real 20 min)", "10× (2 min)", "30× (40 sec)", "60× (20 sec)", "120× (10 sec)"]:
		_speed_opt.add_item(s)
	RescueUITheme.style_input(_speed_opt)
	_speed_opt.item_selected.connect(func(idx: int):
		var mults := [1.0, 10.0, 30.0, 60.0, 120.0]
		if _day_night:
			_day_night.set_speed_multiplier(mults[idx])
	)
	dn_box.add_child(_speed_opt)
	vb.add_child(dn_box)

	_add_spacer(vb, true, 8)
	_add_glyph_btn(vb, "UNLOCK CURSOR", func():
		if has_node("/root/CursorGuard"):
			get_node("/root/CursorGuard").unlock_cursor()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	, false, "join")
	_add_glyph_btn(vb, "BACK", func(): _show_subscreen(SubScreen.MAIN), false, "back")
	return vb


func _select_graphics_preset(preset: String) -> void:
	var chosen := preset
	var gs := get_node_or_null("/root/GameState")
	if gs and gs.has_method("save_graphics_preset"):
		chosen = String(gs.call("save_graphics_preset", preset))
	if is_inside_tree() and get_tree().current_scene and get_tree().current_scene.has_method("apply_graphics_preset"):
		get_tree().current_scene.call("apply_graphics_preset", chosen)
	_refresh_graphics_buttons()


func _refresh_graphics_buttons() -> void:
	var gs := get_node_or_null("/root/GameState")
	var is_web := OS.has_feature("web")
	var active := "low" if is_web else (String(gs.get("graphics_preset")) if gs else "medium")
	var descs := {
		"low": "LOW · 320m view · 65% scale · WebGL locked for 60 FPS" if is_web else "LOW · 320m view · 65% scale · Fast culling",
		"medium": "MEDIUM · 560m view · 90% scale · Balanced alpine",
		"high": "HIGH · 1200m view · 100% scale · Max render distance",
	}
	for k in _gfx_buttons.keys():
		var btn := _gfx_buttons[k] as Button
		if btn:
			btn.disabled = is_web and String(k) != "low"
			RescueUITheme.style_pill_button(btn, String(k) == active, RescueUITheme.ACCENT_PRIMARY)
	if _gfx_desc_lbl:
		_gfx_desc_lbl.text = String(descs.get(active, descs["medium"]))


func _build_controls_pause() -> Control:
	var vb := _make_root()
	vb.add_child(_build_title("FIELD", "CONTROLS", true))
	_add_spacer(vb, false, 6)

	var guide := Label.new()
	guide.text = "MOVEMENT\n  WASD — Move / Drive\n  Shift — Sprint  ·  Ctrl — Crouch  ·  Space — Jump\n  Mouse — Look  ·  [C / V / Tab] — 1P / 3P Camera\n\nROLES & VEHICLES\n  Receptionist (Business Man) · Rescuers (SWAT)\n  [1-9] Hotbar Tools  ·  [F] Dispatch Desk\n  [E / F] Enter/Exit  ·  [L] Lights  ·  [K] Siren  ·  [I] Heli\n\nSYSTEM & RECORDING\n  [Esc / P] Pause Menu\n  [F10] or [Ctrl+Shift+U] Emergency Cursor Unlock\n  [T] Cycle Day/Night Speed  ·  [N] Next Phase\n  [H] Hide / Show HUD for Video\n  [F1-F6] Teleport Landmarks"
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide.add_theme_font_size_override("font_size", 12)
	guide.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	vb.add_child(guide)

	_add_spacer(vb, true, 8)
	_add_glyph_btn(vb, "BACK", func(): _show_subscreen(SubScreen.MAIN), false, "back")
	return vb
