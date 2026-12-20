class_name RescueUITheme
extends RefCounted

## Matte charcoal, sharp 0px corners, vibrant lavender-violet accent, and
## symmetrical white geometric line-art glyph system styled after the reference.

const BG_RAIL := Color(0.125, 0.125, 0.133, 0.96)
const BG_RAIL_DEEP := Color(0.095, 0.095, 0.102, 0.94)
const BG_GLASS := BG_RAIL
const BG_GLASS_DEEP := BG_RAIL_DEEP
const BG_BTN := Color(0.235, 0.235, 0.247, 0.96)
const BG_BTN_HOVER := Color(0.305, 0.285, 0.345, 0.98)
const BG_BTN_PRESS := Color(0.180, 0.165, 0.215, 1.0)
const ACCENT_PRIMARY := Color(0.775, 0.425, 0.955, 1.0)
const ACCENT_PRIMARY_HI := Color(0.845, 0.545, 0.985, 1.0)
const ACCENT_PRIMARY_DARK := Color(0.565, 0.265, 0.745, 1.0)
const ACCENT_TITLE := Color(0.785, 0.455, 0.965, 1.0)
const ACCENT_LIME := Color(0.680, 0.875, 0.335, 1.0)
const ACCENT_RESCUE := ACCENT_PRIMARY
const ACCENT_AMBER := Color(0.98, 0.68, 0.26, 1.0)
const ACCENT_CYAN := Color(0.42, 0.80, 0.98, 1.0)
const ACCENT_GREEN := ACCENT_LIME
const BORDER_ICE := Color(0.78, 0.45, 0.96, 0.42)
const TEXT_PRIMARY := Color(0.97, 0.96, 0.99, 1.0)
const TEXT_MUTED := Color(0.72, 0.71, 0.76, 1.0)

static var _serif_font: Font = null
static var _ui_font: Font = null
static var _grain_tex_dark: Texture2D = null
static var _grain_tex_violet: Texture2D = null


static func get_serif_font() -> Font:
	if _serif_font == null and ResourceLoader.exists("res://assets/fonts/display_serif.ttf"):
		_serif_font = load("res://assets/fonts/display_serif.ttf") as Font
	return _serif_font


static func get_ui_font() -> Font:
	if _ui_font == null and ResourceLoader.exists("res://assets/fonts/ui_condensed.ttf"):
		var f := load("res://assets/fonts/ui_condensed.ttf") as Font
		_ui_font = f
	return _ui_font


static func _make_speckle_texture(base: Color, variance: float, seed_val: int, w := 256, h := 256) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for y in range(h):
		for x in range(w):
			var n := rng.randf_range(-variance, variance)
			var c := Color(
				clampf(base.r + n, 0.0, 1.0),
				clampf(base.g + n * 0.90, 0.0, 1.0),
				clampf(base.b + n * 1.06, 0.0, 1.0),
				base.a
			)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func get_dark_grain() -> Texture2D:
	if _grain_tex_dark == null:
		_grain_tex_dark = _make_speckle_texture(BG_RAIL, 0.012, 4201, 256, 512)
	return _grain_tex_dark


static func get_violet_grain() -> Texture2D:
	if _grain_tex_violet == null:
		_grain_tex_violet = _make_speckle_texture(ACCENT_PRIMARY, 0.028, 8821, 256, 96)
	return _grain_tex_violet


static func make_sharp_box(bg: Color, border := Color(0, 0, 0, 0), pad_x := 16, pad_y := 10, border_w := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.border_width_left = border_w
	s.border_width_top = border_w
	s.border_width_right = border_w
	s.border_width_bottom = border_w
	s.corner_radius_top_left = 0
	s.corner_radius_top_right = 0
	s.corner_radius_bottom_left = 0
	s.corner_radius_bottom_right = 0
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


static func make_glass_panel(
	bg := BG_RAIL,
	border := Color(0.78, 0.45, 0.96, 0.35),
	_radius := 0,
	pad_x := 18,
	pad_y := 14,
	left_accent_width := 3
) -> StyleBoxFlat:
	var s := make_sharp_box(bg, border, pad_x, pad_y, 0)
	s.border_width_left = maxi(0, left_accent_width)
	s.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	s.shadow_size = 10
	s.shadow_offset = Vector2(0, 4)
	return s


static func make_button_style(bg: Color, border: Color, _radius := 0, pad_x := 14, pad_y := 9) -> StyleBoxFlat:
	var bw := 1 if border.a > 0.05 else 0
	return make_sharp_box(bg, border, pad_x, pad_y, bw)


static func make_textured_primary_style(tint := Color.WHITE, pad_x := 18, pad_y := 12) -> StyleBoxTexture:
	var st := StyleBoxTexture.new()
	st.texture = get_violet_grain()
	st.modulate_color = tint
	st.content_margin_left = pad_x
	st.content_margin_right = pad_x
	st.content_margin_top = pad_y
	st.content_margin_bottom = pad_y
	return st


static func _wire_button_audio(btn: Button) -> void:
	if btn.has_meta("_audio_wired"):
		return
	btn.set_meta("_audio_wired", true)
	btn.mouse_entered.connect(func():
		var am := btn.get_node_or_null("/root/AudioManager")
		if am and am.has_method("play_ui_hover"):
			am.play_ui_hover()
	)
	btn.pressed.connect(func():
		var am := btn.get_node_or_null("/root/AudioManager")
		if am and am.has_method("play_ui_click"):
			am.play_ui_click()
	)


static func style_button(btn: Button, primary := false, accent := ACCENT_PRIMARY, font_size := 15) -> void:
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var uf := get_ui_font()
	if uf:
		btn.add_theme_font_override("font", uf)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color(0.95, 0.90, 1.0))

	if primary:
		btn.add_theme_stylebox_override("normal", make_textured_primary_style(Color.WHITE, 18, 12))
		btn.add_theme_stylebox_override("hover", make_textured_primary_style(Color(1.12, 1.08, 1.16), 18, 12))
		btn.add_theme_stylebox_override("pressed", make_textured_primary_style(Color(0.80, 0.72, 0.88), 18, 12))
	else:
		btn.add_theme_stylebox_override("normal", make_sharp_box(BG_BTN, Color(0, 0, 0, 0), 14, 10, 0))
		btn.add_theme_stylebox_override("hover", make_sharp_box(BG_BTN_HOVER, accent, 14, 10, 1))
		btn.add_theme_stylebox_override("pressed", make_sharp_box(BG_BTN_PRESS, accent, 14, 10, 1))

	btn.mouse_entered.connect(func():
		var tw := btn.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "modulate", Color(1.06, 1.05, 1.08, 1.0), 0.10)
	)
	btn.mouse_exited.connect(func():
		var tw := btn.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "modulate", Color.WHITE, 0.12)
	)
	_wire_button_audio(btn)


static func style_pill_button(btn: Button, active := false, accent := ACCENT_PRIMARY) -> void:
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var uf := get_ui_font()
	if uf:
		btn.add_theme_font_override("font", uf)
	btn.add_theme_font_size_override("font_size", 11)
	if active:
		btn.add_theme_color_override("font_color", Color(0.08, 0.05, 0.12))
		var st := make_sharp_box(accent, accent, 8, 4, 0)
		btn.add_theme_stylebox_override("normal", st)
		btn.add_theme_stylebox_override("hover", st)
		btn.add_theme_stylebox_override("pressed", st)
	else:
		btn.add_theme_color_override("font_color", TEXT_MUTED)
		var n := make_sharp_box(BG_BTN, Color(1, 1, 1, 0.08), 8, 4, 1)
		var h := make_sharp_box(BG_BTN_HOVER, accent, 8, 4, 1)
		btn.add_theme_stylebox_override("normal", n)
		btn.add_theme_stylebox_override("hover", h)
		btn.add_theme_stylebox_override("pressed", h)
	_wire_button_audio(btn)


static func style_input(ctrl: Control) -> void:
	var n := make_sharp_box(Color(0.14, 0.14, 0.16, 0.96), Color(1, 1, 1, 0.16), 12, 9, 1)
	var f := make_sharp_box(Color(0.17, 0.16, 0.21, 1.0), ACCENT_PRIMARY, 12, 9, 1)
	ctrl.add_theme_stylebox_override("normal", n)
	ctrl.add_theme_stylebox_override("focus", f)
	ctrl.add_theme_color_override("font_color", TEXT_PRIMARY)


static func make_progress_bar(accent: Color, height := 4) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, height)
	bar.add_theme_stylebox_override("background", make_sharp_box(Color(0.24, 0.24, 0.27, 0.85), Color(0, 0, 0, 0), 0, 0, 0))
	bar.add_theme_stylebox_override("fill", make_sharp_box(accent, Color(0, 0, 0, 0), 0, 0, 0))
	return bar


# --- Rounded Frosted-Glass In-Game HUD Helpers (keeps Main Menu sharp) ---

static func make_rounded_box(
	bg: Color,
	border := Color(1, 1, 1, 0.14),
	radius := 14,
	pad_x := 14,
	pad_y := 10,
	border_w := 1
) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.corner_detail = 12
	s.anti_aliasing = true
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


static func make_rounded_glass(
	bg := Color(0.065, 0.08, 0.115, 0.82),
	border := Color(0.84, 0.90, 1.0, 0.20),
	radius := 16,
	pad_x := 16,
	pad_y := 12
) -> StyleBoxFlat:
	var s := make_rounded_box(bg, border, radius, pad_x, pad_y, 1)
	s.shadow_color = Color(0.0, 0.0, 0.0, 0.36)
	s.shadow_size = 14
	s.shadow_offset = Vector2(0, 5)
	return s


static func make_rounded_pill(
	bg := Color(0.065, 0.08, 0.115, 0.84),
	border := Color(0.84, 0.90, 1.0, 0.22),
	pad_x := 16,
	pad_y := 7,
	border_w := 1
) -> StyleBoxFlat:
	var s := make_rounded_box(bg, border, 999, pad_x, pad_y, border_w)
	s.shadow_color = Color(0.0, 0.0, 0.0, 0.30)
	s.shadow_size = 10
	s.shadow_offset = Vector2(0, 3)
	return s


static func make_rounded_progress_bar(accent: Color, height := 6) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, height)
	bar.add_theme_stylebox_override("background", make_rounded_box(Color(1.0, 1.0, 1.0, 0.12), Color(0, 0, 0, 0), 999, 0, 0, 0))
	bar.add_theme_stylebox_override("fill", make_rounded_box(accent, Color(0, 0, 0, 0), 999, 0, 0, 0))
	return bar


static func style_rounded_button(btn: Button, primary := false, accent := ACCENT_PRIMARY, font_size := 12) -> void:
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var uf := get_ui_font()
	if uf:
		btn.add_theme_font_override("font", uf)
	btn.add_theme_font_size_override("font_size", font_size)
	if primary:
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_stylebox_override("normal", make_rounded_box(accent.darkened(0.08), accent.lightened(0.18), 999, 16, 8, 1))
		btn.add_theme_stylebox_override("hover", make_rounded_box(accent.lightened(0.08), Color.WHITE, 999, 16, 8, 1))
		btn.add_theme_stylebox_override("pressed", make_rounded_box(accent.darkened(0.24), accent, 999, 16, 8, 1))
	else:
		btn.add_theme_color_override("font_color", TEXT_PRIMARY)
		btn.add_theme_stylebox_override("normal", make_rounded_box(Color(1.0, 1.0, 1.0, 0.08), Color(1.0, 1.0, 1.0, 0.20), 999, 14, 7, 1))
		btn.add_theme_stylebox_override("hover", make_rounded_box(Color(1.0, 1.0, 1.0, 0.16), accent, 999, 14, 7, 1))
		btn.add_theme_stylebox_override("pressed", make_rounded_box(Color(0.0, 0.0, 0.0, 0.22), accent, 999, 14, 7, 1))
	_wire_button_audio(btn)


class MenuGlyph extends Control:
	## Crisp symmetrical white geometric line-art flourish matching the reference buttons.
	var kind: String = "eye"
	var mirrored: bool = false
	var line_color: Color = Color(0.98, 0.97, 1.0, 0.96)

	func _init(p_kind := "eye", p_mirrored := false, p_size := Vector2(36, 18), p_color := Color(0.98, 0.97, 1.0, 0.96)) -> void:
		kind = p_kind
		mirrored = p_mirrored
		line_color = p_color
		custom_minimum_size = p_size
		size = p_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _px(x: float, y: float) -> Vector2:
		var rx := (1.0 - x) if mirrored else x
		return Vector2(rx * size.x, y * size.y)

	func _draw() -> void:
		var c := line_color
		match kind:
			"primary":
				# Sleek horizontal eye-diamond line flourish matching reference NEW GAME CTA
				draw_line(_px(0.02, 0.5), _px(0.94, 0.5), c, 1.4, true)
				var eye := PackedVector2Array([
					_px(0.28, 0.50),
					_px(0.50, 0.31),
					_px(0.72, 0.50),
					_px(0.50, 0.69),
					_px(0.28, 0.50),
				])
				draw_polyline(eye, c, 1.5, true)
				draw_circle(_px(0.50, 0.50), 2.1, c)
				draw_circle(_px(0.14, 0.50), 1.6, c)
				draw_circle(_px(0.86, 0.50), 1.4, c)
			"host":
				# Orbital bracket + vertical bars (matches COOP glyph)
				draw_arc(_px(0.36, 0.50), size.y * 0.28, 0.6, PI * 1.4, 14, c, 1.5, true)
				draw_line(_px(0.54, 0.22), _px(0.54, 0.78), c, 1.5, true)
				draw_line(_px(0.72, 0.22), _px(0.72, 0.78), c, 1.5, true)
			"join":
				# Compact concentric signal wave arcs (never overlaps text)
				draw_circle(_px(0.32, 0.50), 2.2, c)
				draw_arc(_px(0.32, 0.50), size.y * 0.28, -0.95, 0.95, 12, c, 1.5, true)
				draw_arc(_px(0.32, 0.50), size.y * 0.44, -0.85, 0.85, 12, c, 1.4, true)
				draw_line(_px(0.06, 0.50), _px(0.18, 0.50), c, 1.4, true)
			"training":
				# 4-dot diamond cluster (matches ELEMENTS glyph)
				draw_circle(_px(0.34, 0.34), 2.1, c)
				draw_circle(_px(0.62, 0.34), 2.1, c)
				draw_circle(_px(0.34, 0.68), 2.1, c)
				draw_circle(_px(0.62, 0.68), 2.1, c)
				draw_circle(_px(0.48, 0.51), 1.7, c)
			"options":
				# Key/target node line (matches EXIT glyph)
				draw_line(_px(0.12, 0.5), _px(0.52, 0.5), c, 1.6, true)
				draw_arc(_px(0.68, 0.5), size.y * 0.26, 0.0, TAU, 14, c, 1.6, true)
				draw_circle(_px(0.68, 0.5), 1.6, c)
			"exit":
				draw_line(_px(0.10, 0.5), _px(0.50, 0.5), c, 1.6, true)
				draw_arc(_px(0.68, 0.5), size.y * 0.26, 0.0, TAU, 14, c, 1.6, true)
				draw_circle(_px(0.68, 0.5), 1.6, c)
			"back":
				draw_polyline(PackedVector2Array([_px(0.62, 0.22), _px(0.34, 0.5), _px(0.62, 0.78)]), c, 1.6, true)
				draw_line(_px(0.36, 0.5), _px(0.84, 0.5), c, 1.4, true)


class TitleWing extends Control:
	## Sharp tapered horizontal blade wing flanking the top word of the title.
	var mirrored: bool = false
	var wing_color: Color = Color(0.785, 0.455, 0.965)

	func _init(p_mirrored := false, p_size := Vector2(46, 18)) -> void:
		mirrored = p_mirrored
		custom_minimum_size = p_size
		size = p_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _px(x: float, y: float) -> Vector2:
		return Vector2(((1.0 - x) if mirrored else x) * size.x, y * size.y)

	func _draw() -> void:
		var poly := PackedVector2Array([
			_px(0.02, 0.36),
			_px(0.98, 0.34),
			_px(0.82, 0.58),
			_px(0.32, 0.48),
		])
		draw_colored_polygon(poly, wing_color)
		var outline := poly.duplicate()
		outline.append(poly[0])
		draw_polyline(outline, Color(0.06, 0.03, 0.10, 0.92), 1.6, true)


class TitleCrestDivider extends Control:
	## Sharp ornate diamond crest placed beneath the second line of the title.
	var crest_color: Color = Color(0.785, 0.455, 0.965)

	func _init(p_size := Vector2(150, 32)) -> void:
		custom_minimum_size = p_size
		size = p_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var shape := PackedVector2Array([
			Vector2(w * 0.08, h * 0.14),
			Vector2(w * 0.42, h * 0.18),
			Vector2(w * 0.50, h * 0.06),
			Vector2(w * 0.58, h * 0.18),
			Vector2(w * 0.92, h * 0.14),
			Vector2(w * 0.72, h * 0.38),
			Vector2(w * 0.57, h * 0.42),
			Vector2(w * 0.50, h * 0.96),
			Vector2(w * 0.43, h * 0.42),
			Vector2(w * 0.28, h * 0.38),
		])
		draw_colored_polygon(shape, crest_color)
		var closed := shape.duplicate()
		closed.append(shape[0])
		draw_polyline(closed, Color(0.06, 0.03, 0.10, 0.95), 2.0, true)
		# Tiny center rescue cross notch
		draw_rect(Rect2(w * 0.486, h * 0.24, w * 0.028, h * 0.24), Color(0.11, 0.06, 0.16))
		draw_rect(Rect2(w * 0.455, h * 0.31, w * 0.09, h * 0.08), Color(0.11, 0.06, 0.16))


class RescueEmblem extends Control:
	## Compact crisp shield + cross emblem used on the in-game HUD.
	func _init(sz := 36) -> void:
		custom_minimum_size = Vector2(sz, sz)
		size = Vector2(sz, sz)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var shield := PackedVector2Array([
			Vector2(w * 0.50, h * 0.04),
			Vector2(w * 0.90, h * 0.20),
			Vector2(w * 0.84, h * 0.62),
			Vector2(w * 0.50, h * 0.96),
			Vector2(w * 0.16, h * 0.62),
			Vector2(w * 0.10, h * 0.20),
		])
		draw_colored_polygon(shield, ACCENT_PRIMARY)
		var inner := PackedVector2Array()
		for p in shield:
			inner.append(Vector2(w * 0.5, h * 0.5) + (p - Vector2(w * 0.5, h * 0.5)) * 0.78)
		draw_colored_polygon(inner, Color(0.11, 0.09, 0.15))
		var cx := w * 0.5
		var cy := h * 0.48
		draw_rect(Rect2(cx - w * 0.085, cy - h * 0.21, w * 0.17, h * 0.42), Color(1.0, 0.96, 1.0))
		draw_rect(Rect2(cx - w * 0.21, cy - h * 0.085, w * 0.42, h * 0.17), Color(1.0, 0.96, 1.0))


class GlyphIcon extends Control:
	## Tiny crisp icon for bottom utility bar (sun/moon, record arrow, speed bolt).
	var kind: String = "phase"
	var icon_color: Color = Color(0.92, 0.92, 0.96)

	func _init(p_kind := "phase", p_color := Color(0.92, 0.92, 0.96), p_size := Vector2(18, 18)) -> void:
		kind = p_kind
		icon_color = p_color
		custom_minimum_size = p_size
		size = p_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var c := icon_color
		match kind:
			"phase":
				draw_arc(Vector2(w * 0.52, h * 0.5), w * 0.34, 0.5, PI * 1.6, 16, c, 2.0, true)
				draw_circle(Vector2(w * 0.52, h * 0.5), w * 0.12, c)
			"record":
				draw_rect(Rect2(w * 0.14, h * 0.20, w * 0.66, h * 0.66), c, false, 1.8)
				draw_line(Vector2(w * 0.48, h * 0.52), Vector2(w * 0.86, h * 0.14), c, 1.9, true)
				draw_polyline(PackedVector2Array([Vector2(w * 0.60, h * 0.14), Vector2(w * 0.86, h * 0.14), Vector2(w * 0.86, h * 0.40)]), c, 1.8, true)
			"speed":
				draw_polyline(PackedVector2Array([
					Vector2(w * 0.16, h * 0.24),
					Vector2(w * 0.48, h * 0.50),
					Vector2(w * 0.16, h * 0.76),
				]), c, 1.9, true)
				draw_polyline(PackedVector2Array([
					Vector2(w * 0.50, h * 0.24),
					Vector2(w * 0.82, h * 0.50),
					Vector2(w * 0.50, h * 0.76),
				]), c, 1.9, true)
