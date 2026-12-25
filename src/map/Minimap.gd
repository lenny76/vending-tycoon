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


func _draw() -> void:
	var map := _map_rect()
	if not map.has_area():
		return
	var world := _world_size()
	draw_rect(map, BG)
	if city._layout.has("river"):
		draw_rect(_plot_tiles(city._layout["river"], map, world), WATER)
	for road in city._layout.get("roads", []):
		draw_rect(_plot_tiles(road, map, world), STREET)
	for district in city._layout.get("districts", []):
		var color: Color = district["color"]
		draw_rect(_plot_tiles(district["rect"], map, world), color.lerp(BG, 0.35))
	for site in city._layout.get("hq_sites", []):
		var r := _plot_tiles(site["rect"], map, world)
		var id := String(site.get("id", ""))
		if id in owned_hq_ids:
			# Sede posseduta: colore distintivo + bordo accent.
			var accent: Color = CityMapScript.HQ_COLS[id]
			draw_rect(r.grow(1.0), BG)
			draw_rect(r, accent.lightened(0.20))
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
