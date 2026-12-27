extends Control

const PAD := 5.0
const BG := Color8(30, 48, 47)
const WATER := Color8(66, 131, 157)
const STREET := Color8(97, 113, 122)
const VIEW := Color8(255, 220, 117)
const CityMapScript := preload("res://src/map/CityMap.gd")

var city: Node2D
var owned_hq_ids: Array = []
var owned_hq_id: String:
	get:
		return String(owned_hq_ids[0]) if not owned_hq_ids.is_empty() else ""
var _last_view := Rect2()
var _last_layout: Dictionary = {}
var _mouse_drag := false
var _touch := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "Tocca o trascina per centrare la mappa. Il riquadro giallo indica la vista attuale."
	resized.connect(queue_redraw)
	visibility_changed.connect(_reset_pointer)


# Compatibilità per chi sincronizza una singola sede.
func set_owned_hq(id: String) -> void:
	set_owned_hqs([id] if not id.is_empty() else [])


func set_owned_hqs(ids: Array) -> void:
	if ids == owned_hq_ids:
		return
	owned_hq_ids = ids.duplicate()
	queue_redraw()


func _reset_pointer() -> void:
	_mouse_drag = false
	_touch = -1


func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(city):
		return
	var view: Rect2 = city.camera_world_view()
	if not _last_view.is_equal_approx(view) or not is_same(_last_layout, city._layout):
		_last_view = view
		_last_layout = city._layout
		queue_redraw()


func _world_size() -> Vector2:
	if not is_instance_valid(city):
		return Vector2.ZERO
	return Vector2(float(city._layout.get("world_w", 0)), float(city._layout.get("world_h", 0)))


func _map_rect() -> Rect2:
	var world := _world_size()
	if world.x <= 0.0 or world.y <= 0.0:
		return Rect2()
	var available := (size - Vector2.ONE * (2.0 * PAD)).max(Vector2.ZERO)
	var fitted := world * minf(available.x / world.x, available.y / world.y)
	return Rect2((size - fitted) * 0.5, fitted)


func _plot(area: Rect2, map: Rect2, world: Vector2) -> Rect2:
	var factor := map.size / world
	return Rect2(map.position + area.position * factor, area.size * factor)


func _plot_tiles(area: Rect2, map: Rect2, world: Vector2) -> Rect2:
	return _plot(Rect2(area.position * MapData.TILE, area.size * MapData.TILE), map, world)


# Riempie un rettangolo sulla minimappa garantendo almeno 1 px per lato: a
# 430×930 la scala del world v3 (3072×3712) è ~0,04 e molti lotti/strade
# resterebbero sotto il pixel — il clamp li mantiene visibili senza
# spessi contorni. I rettangoli vuoti (area nulla) vengono saltati: nessun
# draw_rect degenerato.
func _fill(color: Color, r: Rect2) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var rr := r
	if rr.size.x < 1.0:
		rr.position.x -= (1.0 - rr.size.x) * 0.5
		rr.size.x = 1.0
	if rr.size.y < 1.0:
		rr.position.y -= (1.0 - rr.size.y) * 0.5
		rr.size.y = 1.0
	draw_rect(rr, color)


func _draw() -> void:
	var map := _map_rect()
	if not map.has_area():
		return
	var world := _world_size()
	draw_rect(map, BG)
	if city._layout.has("river"):
		_fill(WATER, _plot_tiles(city._layout["river"], map, world))
	for road in city._layout.get("roads", []):
		_fill(STREET, _plot_tiles(road, map, world))
	if int(city._layout.get("world_version", 1)) >= 4:
		for span: Rect2 in city._bridge_spans:
			_fill(Color8(170, 179, 171), _plot(span, map, world))
	# I 72 quartieri: quelli sbloccati più vividi, i bloccati scuriti —
	# a colpo d'occhio si legge la parte explorata della città (issue #62).
	for district in city._layout.get("districts", []):
		var color: Color = district["color"]
		var loc: Dictionary = city._location_of(String(district["id"]))
		var unlocked := not loc.is_empty() and bool(loc["unlocked"])
		_fill(color.lerp(BG, 0.30 if unlocked else 0.62),
				_plot_tiles(district["rect"], map, world))
	for site in city._layout.get("hq_sites", []):
		var r := _plot_tiles(site["rect"], map, world)
		var id := String(site.get("id", ""))
		if id in owned_hq_ids:
			# Sede posseduta: pieno d'accento (lookup SAFE per id v3), bordo
			# scuro per il contrasto e puntino chiaro al centro: resta
			# leggibile anche con più sedi e a 430×930.
			var accent: Color = CityMapScript.hq_col(id)
			_fill(Color8(26, 30, 40), r.grow(0.5))
			_fill(accent.lightened(0.20), r)
			_fill(Color8(255, 240, 200), Rect2(r.get_center() - Vector2.ONE, Vector2(2, 2)))
		else:
			draw_rect(r, Color8(179, 147, 79), false, 1.0)
	draw_rect(map, Color8(107, 138, 139), false, 1.0)
	var viewport: Rect2 = city.camera_world_view()
	var visible_world := viewport.intersection(Rect2(Vector2.ZERO, world))
	if visible_world.has_area():
		var display := _plot(visible_world, map, world)
		draw_rect(display, Color(1.0, 0.88, 0.56, 0.13))
		draw_rect(display, VIEW, false, 1.5)


func _navigate(local_point: Vector2) -> void:
	var map := _map_rect()
	if not map.has_area():
		return
	var ratio := ((local_point - map.position) / map.size).clamp(Vector2.ZERO, Vector2.ONE)
	city.center_camera_on(ratio * _world_size())
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch < 0 and _map_rect().has_point(event.position):
			_touch = event.index
			_navigate(event.position)
		elif not event.pressed and event.index == _touch:
			_touch = -1
		accept_event()
	elif event is InputEventScreenDrag and event.index == _touch:
		_navigate(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_drag = event.pressed and _map_rect().has_point(event.position)
		if _mouse_drag and _touch < 0:
			_navigate(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _mouse_drag and _touch < 0 and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_navigate(event.position)
		accept_event()
