extends Node2D

# ---------------------------------------------------------------------------
# CityMap: renderizza la città 8-bit vista dall'alto e gestisce l'input.
# È una "vista" su GameState: si ridisegna a ogni game.changed (e ogni frame
# per i cittadini). Layout fisso da MapData; il click su un quartiere senza
# concessione valida viene inoltrato a Main (bando / accordo / rinnovo).
# ---------------------------------------------------------------------------

signal machine_clicked(location_id: String)
signal district_clicked(location_id: String)

var game: Node
var camera: Camera2D

const CITIZEN_COUNT := 60
const ZOOM_MIN := 0.6
const ZOOM_MAX := 4.0
const DRAG_THRESHOLD := 6.0

var _citizens: Array = []
var _hover: Dictionary = {}
var _fit_done := false

# pan
var _dragging := false
var _moved := false
var _drag_screen := Vector2.ZERO
var _cam_start := Vector2.ZERO


func _ready() -> void:
	game = get_node("/root/Game")
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_seed_citizens()


# --- Cittadini (puntini che vagano per la città) --------------------------

func _seed_citizens() -> void:
	_citizens.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	for i in range(CITIZEN_COUNT):
		var shade := rng.randf()
		_citizens.append({
			"pos": Vector2(rng.randf() * MapData.WORLD_W, rng.randf() * MapData.WORLD_H),
			"vel": Vector2.RIGHT.rotated(rng.randf() * TAU) * rng.randf_range(10.0, 26.0),
			"color": Color8(210, 195, 175).lightened(shade * 0.35).darkened(rng.randf() * 0.2),
			"t": rng.randf() * 2.0,
		})


func _process(delta: float) -> void:
	if not _fit_done:
		_fit_camera()
	_move_citizens(delta)
	queue_redraw()


func _fit_camera() -> void:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 0 or vp.y <= 0:
		return
	var zoom := minf(vp.x / float(MapData.WORLD_W), vp.y / float(MapData.WORLD_H)) * 0.92
	camera.zoom = Vector2(zoom, zoom)
	camera.position = Vector2(MapData.WORLD_W / 2.0, MapData.WORLD_H / 2.0)
	_fit_done = true


func _move_citizens(delta: float) -> void:
	var w := float(MapData.WORLD_W)
	var h := float(MapData.WORLD_H)
	for c in _citizens:
		var pos: Vector2 = c["pos"]
		var vel: Vector2 = c["vel"]
		pos += vel * delta
		if pos.x < 0.0 or pos.x > w:
			vel.x = -vel.x
			pos.x = clampf(pos.x, 0.0, w)
		if pos.y < 0.0 or pos.y > h:
			vel.y = -vel.y
			pos.y = clampf(pos.y, 0.0, h)
		c["t"] = float(c["t"]) - delta
		if float(c["t"]) <= 0.0:
			vel = vel.rotated(randf_range(-0.7, 0.7))
			c["t"] = randf_range(1.0, 3.0)
		c["pos"] = pos
		c["vel"] = vel


# --- Coordinate ------------------------------------------------------------

func _tile_rect(r: Rect2) -> Rect2:
	var t := float(MapData.TILE)
	return Rect2(r.position * t, r.size * t)


func _screen_to_world(s: Vector2) -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	var center := vp / 2.0
	return camera.position + (s - center) / camera.zoom.x


# --- Input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_dragging = true
					_moved = false
					_drag_screen = event.position
					_cam_start = camera.position
				else:
					_dragging = false
					if not _moved:
						_handle_click(event.position)
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(event.position, 1.12)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(event.position, 1.0 / 1.12)
	elif event is InputEventMouseMotion:
		if _dragging:
			var ds: Vector2 = event.position - _drag_screen
			if ds.length() > DRAG_THRESHOLD:
				_moved = true
			if _moved:
				camera.position = _cam_start - ds / camera.zoom.x
		_update_hover(event.position)


func _zoom_at(s: Vector2, factor: float) -> void:
	var before := _screen_to_world(s)
	var nz := clampf(camera.zoom.x * factor, ZOOM_MIN, ZOOM_MAX)
	camera.zoom = Vector2(nz, nz)
	var after := _screen_to_world(s)
	camera.position += before - after


func _district_at(w: Vector2) -> Dictionary:
	for d in MapData.DISTRICTS:
		if _tile_rect(d["rect"]).has_point(w):
			return d
	return {}


func _handle_click(s: Vector2) -> void:
	var w := _screen_to_world(s)
	var d := _district_at(w)
	if d.is_empty():
		return
	var loc: Dictionary = game._location(d["id"])
	var c: Dictionary = loc["concessione"]
	if not loc["unlocked"] or bool(c["scaduta"]):
		# Locazione senza concessione valida: Main apre il modal
		# (bando / accordo diretto / rinnovo).
		district_clicked.emit(d["id"])
	elif loc["machine"] == null:
		game.buy_machine(d["id"])
	else:
		machine_clicked.emit(d["id"])


func _update_hover(s: Vector2) -> void:
	var w := _screen_to_world(s)
	var found := _district_at(w)
	if found != _hover:
		_hover = found
		queue_redraw()


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	var t := float(MapData.TILE)
	# Terreno
	draw_rect(Rect2(0, 0, MapData.WORLD_W, MapData.WORLD_H), MapData.COL["ground"])
	# Quartieri (lotti + edifici)
	for d in MapData.DISTRICTS:
		_draw_district(d)
	# Strade
	for r in MapData.ROADS:
		_draw_road(r)
	# Pad + distributori
	for d in MapData.DISTRICTS:
		_draw_pad_and_machine(d)
	# Cittadini
	_draw_citizens()
	# Nomi dei quartieri + overlay blocco
	for d in MapData.DISTRICTS:
		_draw_district_label(d)
	# Hover
	if not _hover.is_empty():
		draw_rect(_tile_rect(_hover["rect"]), MapData.COL["highlight"], false, 3.0)


func _draw_district(d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var col: Color = d["color"]
	# Lotto (base scura)
	draw_rect(lot, col.darkened(0.62))
	draw_rect(lot, col.darkened(0.30), false, 2.0)
	# Edificio centrale con griglia di finestre
	var inset := 10.0
	var bld := Rect2(lot.position + Vector2(inset, inset), lot.size - Vector2(inset * 2.0, inset * 2.0))
	draw_rect(bld, col.darkened(0.18))
	draw_rect(bld, col.darkened(0.55), false, 2.0)
	# Finestre (punti spenti/accesi deterministici)
	var step := 12.0
	var idx := 0
	var y := bld.position.y + 8.0
	while y < bld.end.y - 8.0:
		var x := bld.position.x + 8.0
		while x < bld.end.x - 8.0:
			idx += 1
			var lit := (idx * 7 + int(d["id"].hash())) % 5 != 0
			var wc := col.lightened(0.25) if lit else col.darkened(0.45)
			draw_rect(Rect2(x, y, 4.0, 4.0), wc)
			x += step
		y += step


func _draw_road(r: Rect2) -> void:
	var rect := _tile_rect(r)
	draw_rect(rect, MapData.COL["road"])
	if rect.size.x > rect.size.y:
		var y := rect.position.y + rect.size.y / 2.0
		var x := rect.position.x + 6.0
		while x < rect.end.x - 12.0:
			draw_rect(Rect2(x, y - 1.0, 12.0, 2.0), MapData.COL["road_line"])
			x += 26.0
	else:
		var x := rect.position.x + rect.size.x / 2.0
		var y := rect.position.y + 6.0
		while y < rect.end.y - 12.0:
			draw_rect(Rect2(x - 1.0, y, 2.0, 12.0), MapData.COL["road_line"])
			y += 26.0


func _draw_pad_and_machine(d: Dictionary) -> void:
	var loc: Dictionary = game._location(d["id"])
	var pad := _tile_rect(MapData.pad_for(d))
	if loc["unlocked"] and loc["machine"] != null:
		_draw_machine(pad, loc["machine"])
	elif loc["unlocked"]:
		# Lotto libero: tratteggiino giallo per suggerire "piazza qui"
		draw_rect(pad, MapData.COL["highlight"], false, 2.0)
		var c := pad.get_center()
		draw_line(c + Vector2(-6, 0), c + Vector2(6, 0), MapData.COL["highlight"], 2.0)
		draw_line(c + Vector2(0, -6), c + Vector2(0, 6), MapData.COL["highlight"], 2.0)


func _draw_machine(pad: Rect2, m: Dictionary) -> void:
	var center := pad.get_center()
	var mw := 22.0
	var mh := 28.0
	var body := Rect2(center - Vector2(mw / 2.0, mh / 2.0), Vector2(mw, mh))
	# Ombra
	draw_rect(Rect2(body.position + Vector2(2.0, 2.0), body.size), Color(0, 0, 0, 0.25))
	# Corpo
	draw_rect(body, MapData.COL["machine"])
	draw_rect(body, MapData.COL["machine_d"], false, 2.0)
	# Vetrina con tinta del prodotto
	var prod_id: String = m["product_id"]
	var glass := Rect2(body.position + Vector2(3.0, 4.0), Vector2(mw - 12.0, mh - 12.0))
	var pc: Color = MapData.PRODUCT_COL.get(prod_id, MapData.COL["machine_g"])
	draw_rect(glass, pc.darkened(0.15))
	draw_rect(glass, MapData.COL["machine_d"], false, 1.0)
	# Spie prodotto nella vetrina
	for i in range(3):
		draw_rect(Rect2(glass.position + Vector2(3.0 + i * 5.0, 4.0), Vector2(3.0, 3.0)), pc.lightened(0.3))
	# Spia di stato (verde/giallo/rosso)
	var status_col := Color(0.3, 0.9, 0.35)
	if bool(m["broken"]):
		status_col = Color(1.0, 0.25, 0.25)
	elif int(m["stock"]) == 0:
		status_col = Color(1.0, 0.8, 0.2)
	draw_rect(Rect2(body.end - Vector2(7.0, 5.0), Vector2(5.0, 5.0)), status_col)
	# Barra scorte sotto la macchina
	var frac := clampf(float(m["stock"]) / float(GameData.MACHINE_CAPACITY), 0.0, 1.0)
	draw_rect(Rect2(body.position.x, body.end.y + 3.0, mw, 3.0), Color(0, 0, 0, 0.45))
	if frac > 0.0:
		draw_rect(Rect2(body.position.x, body.end.y + 3.0, mw * frac, 3.0), Color(0.45, 0.9, 1.0))


func _draw_citizens() -> void:
	for c in _citizens:
		var p: Vector2 = c["pos"]
		draw_rect(Rect2(p - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), Color(0, 0, 0, 0.3))
		draw_rect(Rect2(p, Vector2(3.0, 3.0)), c["color"])


func _draw_district_label(d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var loc: Dictionary = game._location(d["id"])
	var c: Dictionary = loc["concessione"]
	var font: Font = ThemeDB.fallback_font
	var label := str(d["name"])
	if not loc["unlocked"]:
		# Overlay scuro + lucchetto
		draw_rect(lot, MapData.COL["locked"])
		label = "🔒 " + label
	elif bool(c["scaduta"]):
		# Concessione scaduta: overlay rosso, distributore sospeso
		draw_rect(lot, Color8(150, 40, 30, 120))
		label = "⚠ " + label
	var size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
	var pos := Vector2(lot.get_center().x - size.x / 2.0, lot.position.y + 6.0)
	# ombra del testo
	draw_string(font, pos + Vector2(1.0, 1.0), label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(0, 0, 0, 0.6))
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, MapData.COL["text"])
	# Tag canone: concessioni pubbliche attive
	if loc["unlocked"] and not bool(c["scaduta"]) and String(loc["tipo"]) == "pubblico":
		var tag := "€%.0f/giorno" % float(c["canone"])
		var tsize: Vector2 = font.get_string_size(tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		var tpos := Vector2(lot.get_center().x - tsize.x / 2.0, lot.position.y + 23.0)
		draw_string(font, tpos + Vector2(1.0, 1.0), tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0, 0, 0, 0.6))
		draw_string(font, tpos, tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10, MapData.COL["highlight"])