extends RefCounted

# Cache della sola geometria: un layout per mondo fisso, uno per seme nei
# mondi procedurali (v4, v5). Due livelli conservano il seme intero senza
# troncamenti. Le distanze contano gli archi stradali tra le celle d'accesso,
# senza i segmenti fuori strada (dal punto d'accesso alla cella).
static var _distances_by_world: Dictionary[int, Dictionary] = {}


static func distance(world_version: int, site_id: String, location_id: String, seed_value := 0) -> int:
	# Solo i mondi espansi hanno sede su strada: v1 => -1 (come prima).
	if not GameData.is_expanded_world(world_version):
		return -1
	# Seme di layout solo per i mondi procedurali (v4, v5); i mondi fissi
	# (v2, v3) usano la geometria deterministica con chiave 0.
	var layout_seed := seed_value if GameData.is_procedural_world(world_version) else 0
	var by_seed: Dictionary = _distances_by_world.get_or_add(world_version, {})
	if not by_seed.has(layout_seed):
		var map_script: Script = load("res://src/map/MapData.gd")
		by_seed[layout_seed] = build_distances(map_script.generate_layout(layout_seed, world_version))
	var row: Dictionary = by_seed[layout_seed].get(site_id, {})
	return int(row.get(location_id, -1))


static func build_distances(layout: Dictionary) -> Dictionary:
	var cells := RoutePlanner.road_cells(layout)
	var accesses := {}
	var map_script: Script = load("res://src/map/MapData.gd")
	for district in layout.get("districts", []):
		var pad: Rect2 = map_script.pad_for_in(layout, district)
		accesses[district["id"]] = RoutePlanner.nearest_road_cell(pad.get_center(), cells)
	var out := {}
	for site in layout.get("hq_sites", []):
		var access: Vector2 = map_script.hq_access_point_in(layout, site)
		var start := RoutePlanner.nearest_road_cell(access, cells)
		var steps := _bfs(cells, start)
		var row := {}
		for id in accesses:
			if steps.has(accesses[id]):
				row[id] = steps[accesses[id]]
		out[site["id"]] = row
	return out


static func _bfs(cells: Dictionary, start: String) -> Dictionary:
	if not cells.has(start):
		return {}
	var steps := {start: 0}
	var queue: Array[String] = [start]
	var head := 0
	while head < queue.size():
		var key := queue[head]
		head += 1
		var xy: Vector2i = cells[key]
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor: Vector2i = xy + direction
			var next := "%d,%d" % [neighbor.x, neighbor.y]
			if cells.has(next) and not steps.has(next):
				steps[next] = int(steps[key]) + 1
				queue.append(next)
	return steps


static func efficiency(distance_tiles: int, radius: int) -> float:
	if distance_tiles < 0:
		return 0.0
	if distance_tiles <= radius:
		return 1.0
	if distance_tiles * 2 <= radius * 3:
		return 0.85
	if distance_tiles <= radius * 2:
		return 0.70
	return 0.55


static func transport_cost(distance_tiles: int) -> float:
	return snappedf(0.50 + 0.08 * distance_tiles, 0.01) if distance_tiles >= 0 else 0.0
