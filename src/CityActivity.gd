extends Node2D

const TILE := 16.0
# Issue #66: traffico ambientale con auto, taxi, scooter e autobus dal
# foglio premium orientato a NORD. Ombra e
# dettagli sono cotti nel foglio: niente più rettangoli e bande manuali.
# I colori restano quelli nativi del sheet (modulare sprite rossi/blu con
# tinte produce fango). Asset vettoriale: filtro LINEAR esplicito (in Godot 4
# texture_filter non è ereditato dai figli e il default di progetto è NEAREST).
const CityMapScript := preload("res://src/map/CityMap.gd")
const CAR_SHEET := preload("res://assets/grafica_premium/veicoli_premium_esteso.png")
const CAR_CELL_SIZE := Vector2(48, 80)
const AMBIENT_CELLS := [0, 7, 1, 6, 2, 8]
const MAX_CARS_PER_ROAD := 7

var _roads: Array[Dictionary] = []
var _clock := 0.0
var _ambient := false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func setup(layout: Dictionary, activity: Dictionary) -> void:
	_roads.clear()
	for item in layout.get("roads", []):
		var area: Rect2 = item
		var rect := Rect2(area.position * TILE, area.size * TILE)
		var score := 0.0
		for district in layout.get("districts", []):
			var lot: Rect2 = district["rect"]
			var center := lot.get_center() * TILE
			var nearest := center.clamp(rect.position, rect.end)
			if center.distance_to(nearest) <= 180.0:
				score += float(activity.get(String(district["id"]), 0))
		var count := clampi(roundi(score / 20.0), 0, MAX_CARS_PER_ROAD)
		if count > 0:
			_roads.append({"rect": rect, "count": count})
	queue_redraw()


func animate(delta: float) -> void:
	if not _ambient:
		return
	_clock += delta
	queue_redraw()


func show_activity(enabled: bool) -> void:
	_ambient = enabled
	visible = enabled


func _draw() -> void:
	if _roads.is_empty():
		return
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.zoom.x < 0.40:
		return  # a scala città il traffico non riempie la mappa di pixel
	var inverse := get_global_transform_with_canvas().affine_inverse()
	var bounds := Rect2(inverse * Vector2.ZERO, Vector2.ZERO).expand(inverse * get_viewport_rect().size).grow(20.0)
	for road in _roads:
		var r: Rect2 = road["rect"]
		if not r.intersects(bounds):
			continue
		var horizontal := r.size.x >= r.size.y
		var length := r.size.x if horizontal else r.size.y
		var half_width := (r.size.y if horizontal else r.size.x) * 0.5
		var lane_offset := minf(6.0, half_width * 0.44)
		var road_phase := int((r.position.x + r.position.y) / TILE)
		var count := int(road["count"])
		for i in range(count):
			var direction := 1.0 if i % 2 == 0 else -1.0
			var phase := fposmod(_clock * 36.0 * direction + length * i / float(count), length)
			var offset := direction * lane_offset
			var center := Vector2(r.position.x + phase, r.get_center().y + offset) if horizontal \
					else Vector2(r.get_center().x + offset, r.position.y + phase)
			if not bounds.has_point(center):
				continue
			# Issue #61: sprite a NORD → rotazione angolo di marcia + PI/2
			# (stessa convenzione del traffico stradale di CityMap).
			var dir_vec := Vector2(direction, 0.0) if horizontal else Vector2(0.0, direction)
			draw_set_transform(center, dir_vec.angle() + PI / 2.0)
			var cell := int(AMBIENT_CELLS[posmod(i + road_phase, AMBIENT_CELLS.size())])
			var size := CityMapScript.premium_vehicle_draw_size(cell)
			size.x = minf(size.x, lane_offset * 2.0)
			draw_texture_rect_region(CAR_SHEET, Rect2(-size / 2.0, size),
					Rect2(Vector2(cell * CAR_CELL_SIZE.x, 0), CAR_CELL_SIZE))
			draw_set_transform(Vector2.ZERO)
