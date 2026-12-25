extends RefCounted
## Token e superfici condivisi tra HUD, schede, menu e dialoghi.

const FONT := preload("res://assets/fonts/Manrope.ttf")
const INK := Color("#0a0e16")
const SURFACE := Color("#151e2b")
const RAISED := Color("#202e40")
const EDGE := Color("#45586c")
const TEXT := Color("#edf4fb")
const DIM := Color("#aebcca")
const FOCUS := Color("#9ae2ee")
const OK := Color("#96dc8c")
const WARN := Color("#ffa398")
const ALERT := Color("#ffd778")
const ACCENT := MapData.COL["highlight"]
const TITLE_SIZE := 16
const BODY_SIZE := 13
const DETAIL_SIZE := 12
const CTA_SIZE := 15
const SECONDARY_SIZE := 14
const GUTTER := 8
const RADIUS := 9
static var _button_swatches: Dictionary = {}


static func box(fill: Color, edge: Color, radius: int = RADIUS, x := 8.0, y := 4.0,
		shadow := 0, lip := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(1)
	s.border_width_bottom = 2 if lip else 1
	s.set_corner_radius_all(radius)
	s.corner_detail = 5
	s.shadow_color = Color(INK, 0.54)
	s.shadow_size = shadow
	s.shadow_offset = Vector2(0, 2)
	s.set_content_margin(SIDE_LEFT, x)
	s.set_content_margin(SIDE_RIGHT, x)
	s.set_content_margin(SIDE_TOP, y)
	s.set_content_margin(SIDE_BOTTOM, y)
	return s


static func focus_box() -> StyleBoxFlat:
	var s := box(Color.TRANSPARENT, FOCUS)
	s.draw_center = false
	s.set_border_width_all(2)
	return s


## Tessera 9-slice: sfumatura e bordo calcolati una volta per stato/palette,
## indipendentemente da numero di pulsanti, resize e interazioni.
static func _button_face(fill: Color, edge: Color, x: float, y: float) -> StyleBoxTexture:
	var key := Vector2i(fill.to_rgba32(), edge.to_rgba32())
	if not _button_swatches.has(key):
		var image := Image.create_empty(22, 38, false, Image.FORMAT_RGBA8)
		for row in range(38):
			var shade := fill.lightened(0.035).lerp(fill.darkened(0.055), row / 37.0)
			for col in range(22):
				var dx := maxf(maxf(8.5 - col, col - 12.5), 0.0)
				var dy := maxf(maxf(8.5 - row, row - 28.5), 0.0)
				var d := Vector2(dx, dy).length()
				var alpha := 1.0 - smoothstep(8.3, 9.0, d)
				var rim := smoothstep(7.0 if row > 29 else 7.6, 8.5, d)
				image.set_pixel(col, row, Color(shade.lerp(edge, rim), alpha))
		_button_swatches[key] = ImageTexture.create_from_image(image)
	var face := StyleBoxTexture.new()
	face.texture = _button_swatches[key]
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		face.set_texture_margin(side, 9)
	face.set_content_margin(SIDE_LEFT, x)
	face.set_content_margin(SIDE_RIGHT, x)
	face.set_content_margin(SIDE_TOP, y)
	face.set_content_margin(SIDE_BOTTOM, y)
	return face


static func button_faces(kind: String, x: float, y: float) -> Dictionary:
	var pressed := RAISED.darkened(0.20)
	var fill := RAISED
	var hover := RAISED.lightened(0.12)
	var edge := EDGE
	if kind == "primary":
		fill = ACCENT
		hover = ACCENT.lightened(0.20)
		pressed = ACCENT.darkened(0.10)
		edge = ACCENT.darkened(0.28)
	elif kind == "selected":
		fill = SURFACE.lerp(ACCENT, 0.16)
		hover = SURFACE.lerp(ACCENT, 0.24)
		pressed = SURFACE.lerp(ACCENT, 0.21)
		edge = ACCENT
	return {
		"normal": _button_face(fill, edge, x, y),
		"hover": _button_face(hover, edge.lightened(0.18), x, y),
		"pressed": box(pressed, edge, RADIUS, x, y),
		"hover_pressed": box(pressed.lightened(0.05), edge, RADIUS, x, y),
		"disabled": box(Color("#283343"), EDGE.darkened(0.25), RADIUS, x, y),
		"focus": focus_box(),
	}


static func button_colors(kind: String) -> Dictionary:
	var ink := INK if kind == "primary" else (ACCENT if kind == "selected" else TEXT)
	return {
		"font_color": ink, "font_hover_color": ink, "font_pressed_color": ink,
		"font_hover_pressed_color": ink, "font_focus_color": ink, "font_disabled_color": DIM,
	}


static func style_button(button: Button, kind: String, x: float, y: float, points: int) -> void:
	var faces := button_faces(kind, x, y)
	for state in faces:
		button.add_theme_stylebox_override(state, faces[state])
	var colors := button_colors(kind)
	for role in colors:
		button.add_theme_color_override(role, colors[role])
	button.add_theme_font_size_override("font_size", points)


static func build() -> Theme:
	var t := Theme.new()
	t.default_font = FONT
	t.default_font_size = BODY_SIZE
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	var strong := FontVariation.new()
	strong.base_font = FONT
	strong.variation_opentype = {"wght": 700}
	t.set_font("bold_font", "RichTextLabel", strong)
	t.set_type_variation("VendingHeading", "Label")
	t.set_font("font", "VendingHeading", strong)
	t.set_type_variation("VendingMetric", "Label")
	t.set_font("font", "VendingMetric", strong)
	for type in ["Button", "OptionButton", "CheckBox"]:
		var faces := button_faces("secondary", 8.0, 4.0)
		for state in faces:
			t.set_stylebox(state, type, faces[state])
		var colors := button_colors("secondary")
		for role in colors:
			t.set_color(role, type, colors[role])
		t.set_font_size("font_size", type, SECONDARY_SIZE)
	t.set_stylebox("panel", "PanelContainer", box(SURFACE, EDGE, RADIUS, 8, 5, 5))
	t.set_stylebox("panel", "PopupMenu", box(SURFACE, EDGE, RADIUS, 5, 5, 5))
	t.set_stylebox("hover", "PopupMenu", box(RAISED.lightened(0.12), EDGE))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT)
	t.set_color("font_disabled_color", "PopupMenu", DIM)
	t.set_stylebox("normal", "LineEdit", box(INK.lightened(0.04), EDGE, RADIUS, 7, 4))
	t.set_stylebox("read_only", "LineEdit", box(RAISED, EDGE, RADIUS, 7, 4))
	t.set_stylebox("focus", "LineEdit", focus_box())
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", DIM)
	t.set_color("caret_color", "LineEdit", FOCUS)
	t.set_stylebox("slider", "HSlider", box(INK, EDGE, 4, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", box(FOCUS.darkened(0.26), FOCUS, 4, 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(FOCUS, FOCUS, 4, 0, 3))
	t.set_stylebox("background", "ProgressBar", box(INK, EDGE, 3, 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(FOCUS, FOCUS, 3, 0, 0))
	return t
