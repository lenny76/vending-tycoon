extends Node2D

const TILE := 16.0
# Palette flat moderno (guida grafica): oro, blu pubblico, bianco caldo; ombra
# morbida blu-notte #0A0E16 e banda sud più scura (mai nero puro).
const CAR_COLORS := [Color8(232, 188, 85), Color8(109, 146, 192), Color8(237, 239, 242)]
const CAR_SHADOW := Color(0.039, 0.055, 0.086, 0.45)
const MAX_CARS_PER_ROAD := 7

var _roads: Array[Dictionary] = []
var _clock := 0.0
var _ambient := false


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
		var count := int(road["count"])
		for i in range(count):
			var direction := 1.0 if i % 2 == 0 else -1.0
			var phase := fposmod(_clock * 36.0 * direction + length * i / float(count), length)
			var offset := direction * minf(6.0, (r.size.y if horizontal else r.size.x) * 0.22)
			var center := Vector2(r.position.x + phase, r.get_center().y + offset) if horizontal \
					else Vector2(r.get_center().x + offset, r.position.y + phase)
			if not bounds.has_point(center):
				continue
			var size := Vector2(10, 5) if horizontal else Vector2(5, 10)
			draw_rect(Rect2(center - size / 2.0 + Vector2(1.5, 2.0), size), CAR_SHADOW)
			var car_col: Color = CAR_COLORS[i % CAR_COLORS.size()]
			draw_rect(Rect2(center - size / 2.0, size), car_col)
			# Banda sud-lato più scura: profondità flat senza outline.
			if horizontal:
				draw_rect(Rect2(center.x - size.x / 2.0, center.y + size.y / 2.0 - 1.5, size.x, 1.5), car_col.darkened(0.22))
			else:
				draw_rect(Rect2(center.x + size.x / 2.0 - 1.5, center.y - size.y / 2.0, 1.5, size.y), car_col.darkened(0.22))
