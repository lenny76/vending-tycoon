extends SceneTree

const RoadDistance := preload("res://src/core/RoadDistance.gd")

# Issue #73: la fase geometria non imposta il mondo predefinito a 4.
var _failures := 0


func _init() -> void:
	var started := Time.get_ticks_msec()
	var sample: Array[int] = [0, 1, 2, 42, 12345, 777, -1, 2147483647, -9223372036854775807, 9223372036854775807]
	var rng := RandomNumberGenerator.new()
	rng.seed = 73
	while sample.size() < 64:
		var seed_value := rng.randi()
		if not sample.has(seed_value):
			sample.append(seed_value)

	var v3 := MapData.layout_for_seed(0, 3)
	var expected_districts := _by_id(v3["districts"])
	var expected_sites := _by_id(v3["hq_sites"])
	var fixed_geometry := _lot_geometry(v3)
	var road_signatures := {}
	var lot_signatures := {}
	var river_positions := {}
	var river_depths := {}
	var road_counts := {}
	var bridge_counts := {}
	for i in range(sample.size()):
		var s := sample[i]
		var layout := MapData.layout_for_seed(s, 4)
		var errors := MapData.layout_errors(layout)
		_check(errors.is_empty(), "seme %d: %s" % [s, str(errors)])
		if not errors.is_empty():
			continue
		_check(layout["world_version"] == 4 and layout["grid_w"] == 192 and layout["grid_h"] == 232 \
				and layout["world_w"] == 3072 and layout["world_h"] == 3712, "dimensioni v4, seme %d" % s)
		var roads: Array = layout["roads"]
		var geometry := _lot_geometry(layout)
		var road_signature := _rect_signature(roads)
		_check(not road_signatures.has(road_signature) and not lot_signatures.has(geometry) \
				and geometry != fixed_geometry, "geometria diversa anche senza id, seme %d" % s)
		lot_signatures[geometry] = true
		road_signatures[road_signature] = true
		var river: Rect2 = layout["river"]
		river_positions[river.position.y] = true
		river_depths[river.size.y] = true
		road_counts[roads.size()] = true
		bridge_counts[layout["bridges"].size()] = true

		var districts := _by_id(layout["districts"])
		var sites := _by_id(layout["hq_sites"])
		_check(districts.size() == 72 and layout["districts"].size() == 72, "72 id unici, seme %d" % s)
		_check(sites.size() == 12 and layout["hq_sites"].size() == 12, "12 sedi uniche, seme %d" % s)
		for id in expected_sites:
			var site: Dictionary = sites.get(id, {})
			_check(not site.is_empty() and site["name"] == expected_sites[id]["name"] \
					and site["rect"].size == Vector2(10, 6), "sede %s da catalogo, seme %d" % [id, s])

		var vertical := 0
		var xs := {}
		var ys := {}
		for id in expected_districts:
			var d: Dictionary = districts.get(id, {})
			var key := "%s, seme %d" % [id, s]
			_check(not d.is_empty() and d["name"] == expected_districts[id]["name"] \
					and d["color"] == expected_districts[id]["color"], "quartiere da catalogo: " + key)
			if d.is_empty():
				continue
			var r: Rect2 = d["rect"]
			var pad := MapData.pad_for_in(layout, d)
			var is_vertical := _vertical_front(r, pad, roads)
			vertical += int(is_vertical)
			xs[r.get_center().x] = true
			ys[r.get_center().y] = true
			var capacity := int(GameData.location_def(id)["max_machines"])
			var pads := MapData.pads_for_in(layout, d, capacity)
			_check(MapData.max_slots_for_in(layout, d) >= capacity and pads.size() == capacity \
					and (r.size.y >= 2 * capacity if is_vertical else r.size.x >= 3 * capacity),
					"capacità del fronte: " + key)
			_check(pad.size == Vector2(3, 2) and r.encloses(pad), "pad singolo valido: " + key)
			for slot: Rect2 in pads:
				_check(slot.size == Vector2(3, 2) and r.encloses(slot), "pad multiplo valido: " + key)
		_check(vertical >= 14 and vertical <= 58 and xs.size() >= 30 and ys.size() >= 30,
				"lotti misti e distribuiti sui due assi, seme %d" % s)
		if i < 6:
			_check(layout == MapData.layout_for_seed(s, 4), "determinismo completo, seme %d" % s)
			_check(layout == MapData.generate_layout(s, 4) and layout == MapData.expanded_v4_layout(s),
					"API coerenti, seme %d" % s)
		if i < 5:
			_check_pad_access(layout, s)
			print("v4 seme %d: %d/72 verticali (%.1f%%), %d x e %d y distinte, %d strade, fiume y=%d spessore=%d"
					% [s, vertical, 100.0 * vertical / 72, xs.size(), ys.size(), roads.size(),
					int(river.position.y), int(river.size.y)])

	_check(bridge_counts.size() == 2 and road_counts.size() >= 5
			and river_positions.size() >= 5 and river_depths.size() >= 4, "varietà della rete e del fiume")
	_negative_validation()
	print("=== Mappa v4: %d semi in %d ms, %d fallimenti ===" % [sample.size(), Time.get_ticks_msec() - started, _failures])
	quit(1 if _failures > 0 else 0)


func _check_pad_access(layout: Dictionary, s: int) -> void:
	var cells := RoutePlanner.road_cells(layout)
	var start := String(cells.keys()[0])
	# Controllo indipendente dal grafo di rettangoli del validatore: BFS
	# sulle celle del planner. Essendo non orientato, basta visitarlo una volta.
	var reachable := RoadDistance._bfs(cells, start)
	_check(reachable.size() == cells.size(), "BFS: tutte le celle connesse, seme %d" % s)
	for site: Dictionary in layout["hq_sites"]:
		var r: Rect2 = site["rect"]
		_check(reachable.has(RoutePlanner.nearest_road_cell(r.get_center(), cells)),
				"BFS: collegamento sede %s, seme %d" % [site["id"], s])
	for d: Dictionary in layout["districts"]:
		var capacity := int(GameData.location_def(d["id"])["max_machines"])
		for pad: Rect2 in [MapData.pad_for_in(layout, d)] + MapData.pads_for_in(layout, d, capacity):
			var point := pad.get_center()
			var key := RoutePlanner.nearest_road_cell(point, cells)
			# Fronte verticale: 1,5 tile fino al bordo, 0,5 fino al centro
			# della cella stradale ed eventualmente 0,5 lungo il bordo.
			_check(reachable.has(key) and point.distance_squared_to(Vector2(cells[key]) + Vector2(0.5, 0.5)) <= 4.25,
					"BFS: pad di %s raggiungibile da tutte le sedi, seme %d" % [d["id"], s])


func _negative_validation() -> void:
	var original := MapData.generate_layout(42, 4)
	var altered := original.duplicate(true)
	altered["roads"].append(Rect2(0, 0, 2, 4))
	_expect_error(altered, "rete non connessa")
	altered = original.duplicate(true)
	altered["bridges"] = [original["bridges"][0], original["bridges"][0]]
	_expect_error(altered, "asse verticale duplicato")
	_expect_error(altered, "nel fiume senza ponte")
	altered = original.duplicate(true)
	altered["hq_sites"][0]["rect"] = original["hq_sites"][1]["rect"]
	_expect_error(altered, "sovrapposto")
	altered = original.duplicate(true)
	altered["blocks"].append(Rect2(190, 0, 4, 4))
	_expect_error(altered, "fuori griglia")
	altered = original.duplicate(true)
	altered["districts"][0]["color"] = Color.TRANSPARENT
	_expect_error(altered, "colore diverso")
	for d: Dictionary in original["districts"]:
		var r: Rect2 = d["rect"]
		if _vertical_front(r, MapData.pad_for_in(original, d), original["roads"]):
			continue
		altered = original.duplicate(true)
		_by_id(altered["districts"])[d["id"]]["rect"] = Rect2(r.position, Vector2(4, r.size.y))
		_expect_error(altered, "slot fisici insufficienti")
		altered = original.duplicate(true)
		altered["roads"].append(Rect2(r.position, Vector2(2, r.size.y)))
		_expect_error(altered, "fronte stradale assente o ambiguo")
		break


func _expect_error(layout: Dictionary, fragment: String) -> void:
	for error: String in MapData.layout_errors(layout):
		if fragment in error:
			return
	_check(false, "validatore negativo: errore atteso «%s»" % fragment)


func _vertical_front(r: Rect2, pad: Rect2, roads: Array) -> bool:
	for road: Rect2 in roads:
		if road.size.x == 2 and (r.position.x == road.end.x or r.end.x == road.position.x) \
				and pad.position.y >= road.position.y and pad.end.y <= road.end.y:
			return true
	return false


func _by_id(entries: Array) -> Dictionary:
	var out := {}
	for entry: Dictionary in entries:
		out[entry["id"]] = entry
	return out


func _lot_geometry(layout: Dictionary) -> String:
	var rects: Array = []
	for d: Dictionary in layout["districts"]:
		rects.append(d["rect"])
	return _rect_signature(rects)


func _rect_signature(rects: Array) -> String:
	var parts := PackedStringArray()
	for r: Rect2 in rects:
		parts.append(str(r))
	parts.sort()
	return "|".join(parts)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: ", message)
