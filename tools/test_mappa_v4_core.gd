extends SceneTree

const State := preload("res://src/core/GameState.gd")
const Distance := preload("res://src/core/RoadDistance.gd")
const Diagnostics := preload("res://src/core/GameDiagnostics.gd")
const SITE := "hq_centro"
const CLIENT := "gym"
const SIDES := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

var failed := 0


class FrontTestGame extends Node:
	var site_id := ""
	var world_version := 4
	var day := 1
	var locations := [{"id": "station", "unlocked": true, "machine": {}}]

	func owned_hq_ids() -> Array:
		return [site_id]

	func hq_offer(_id: String) -> Dictionary:
		return {"level": 1}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_mappa_v4_core_%d.json" % OS.get_process_id()
	var first := State.new()
	var second := State.new()
	var loaded := State.new()
	_check(first.start_new_game(1) == OK and second.start_new_game(42) == OK, "due nuove partite salvate")
	# Il contratto nuova partita ora usa v5 (LATEST_WORLD); questa fixture
	# resta v4 esplicita. v4 e v5 condividono gli stessi cataloghi (72
	# locazioni, 12 lotti sede), basta fissare il mondo sull'oggetto.
	first.world_version = GameData.PROCEDURAL_CITY_WORLD
	second.world_version = GameData.PROCEDURAL_CITY_WORLD
	var first_layout := MapData.layout_for_seed(1, 4)
	var second_layout := MapData.layout_for_seed(42, 4)
	var first_expected := Distance.build_distances(first_layout)
	var second_expected := Distance.build_distances(second_layout)
	_check(first_expected != second_expected, "le due reti producono distanze diverse")
	_check_distances(first, first_expected)
	_check_distances(second, second_expected)
	for world in [2, 3]:
		var fixed_layout := MapData.layout_for_seed(0, world)
		_check(MapData.layout_for_seed(42, world) == fixed_layout
			and Distance.distance(world, SITE, CLIENT, 42) == 65
			and Distance.distance(world, SITE, CLIENT, 1) == 65
			and Distance.distance(world, SITE, CLIENT) == 65,
			"v%d: layout e distanza storica (65 tile) indipendenti dal seme" % world)
	_check_hq_fronts()
	# Il seme può essere un int a 64 bit per i chiamanti diretti, anche se
	# le nuove partite limitano il valore salvabile a 31 bit.
	var wide_seed := 1 + (1 << 32)
	var wide := Distance.build_distances(MapData.layout_for_seed(wide_seed, 4))
	var differing_pair_found := false
	for site in wide:
		for id in wide[site]:
			if wide[site][id] != first_expected[site][id]:
				_check(Distance.distance(4, site, id, wide_seed) == wide[site][id]
					and Distance.distance(4, site, id, 1) == first_expected[site][id],
					"cache v4: nessuna collisione tra semi con gli stessi 32 bit bassi")
				differing_pair_found = true
				break
		if differing_pair_found:
			break
	_check(differing_pair_found, "fixture dei semi a 64 bit con distanze diverse")
	_check_distances(first, first_expected)
	_check_distances(second, second_expected)
	_check_delivery(first, first_layout, int(first_expected[SITE][CLIENT]))
	_check_delivery(second, second_layout, int(second_expected[SITE][CLIENT]))

	var snap := first._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK and SaveSystem.write_snapshot(snap) == OK,
		"snapshot v4 con sede e cliente valido e scritto su file")
	_check(loaded.load_saved_game() == OK and loaded._build_snapshot() == snap
		and loaded.world_version == 4 and loaded.seed == 1
		and MapData.generate_layout(loaded.seed, loaded.world_version) == first_layout
		and loaded.hq_road_distance(SITE, CLIENT) == first_expected[SITE][CLIENT],
		"round-trip v4: stesso snapshot, seme, layout e distanza")
	var report := Diagnostics.report_from_snapshot(snap)
	var live_report := Diagnostics.build_report(first)
	_check(report == live_report and not report.has("errore")
		and report.get("world_version") == 4 and report.get("seme") == 1
		and report["sedi"][0]["copertura"]["reachable"] == 72
		and report["consegne"]["transport_cost"] == Distance.transport_cost(first_expected[SITE][CLIENT])
		and not (report["avvisi"] as Array).any(func(w: Dictionary) -> bool: return w["code"] == "mondo_incoerente"),
		"report da snapshot v4: mondo, seme, copertura e costo del layout corretto")
	var legacy_hq := snap.duplicate(true)
	legacy_hq["schema_version"] = 1
	legacy_hq.erase("hq_sites")
	legacy_hq["hq_site_id"] = SITE
	_check(SaveSystem.validate_snapshot(legacy_hq) == ERR_FILE_CORRUPT, "v4: sede singola schema 1 rifiutata")
	_check_surprise_catalog()

	first.free()
	second.free()
	loaded.free()
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	quit(1 if failed else 0)


func _check_distances(game: State, expected: Dictionary) -> void:
	_check(game.world_version == 4 and game.locations.size() == 72 and expected.size() == 12
		and GameData.hq_sites_for_world(game.world_version).size() == 12, "v4: 72 locazioni e 12 lotti sede")
	for site in expected:
		var coverage := game.hq_coverage(site)
		var bands := {100: 0, 85: 0, 70: 0, 55: 0}
		var matches := true
		for loc in game.locations:
			var id := String(loc["id"])
			var distance := int(expected[site].get(id, -1))
			var efficiency := Distance.efficiency(distance, GameData.hq_radius(1))
			var info := game.hq_service_info(site, id)
			if distance < 0 or game.hq_road_distance(site, id) != distance \
					or info["distance"] != distance or info["efficiency"] != efficiency \
					or info["transport_cost"] != Distance.transport_cost(distance) \
					or coverage["by_location"].get(id) != efficiency:
				matches = false
				break
			bands[roundi(efficiency * 100.0)] += 1
		_check(matches and coverage["reachable"] == 72 and coverage["bands"] == bands,
			"seme %d, %s: distanze, anteprime e fasce coerenti con il layout" % [game.seed, site])


func _check_delivery(game: State, layout: Dictionary, expected_distance: int) -> void:
	var team_ready := game.buy_hq(SITE) and game.manage_hq(SITE, "buy_van") and game.manage_hq(SITE, "hire")
	game.sign_agreement(CLIENT)
	_check(team_ready and game.manage_warehouse(SITE, "buy") and game.buy_machine(CLIENT),
		"seme %d: il budget iniziale paga sede, squadra e macchina" % game.seed)
	var plan := game.delivery_capacity(game.day + 1)
	var stops: Array = plan["effective"]["stops"]
	_check(stops.size() == 1 and stops[0]["id"] == CLIENT and stops[0]["distance"] == expected_distance
		and plan["transport_cost"] == Distance.transport_cost(expected_distance),
		"seme %d: consegna finanziabile col costo stradale del layout" % game.seed)
	var trial := RoutePlanner.build_config(layout, game)
	for site in layout["hq_sites"]:
		if site["id"] == SITE:
			var front := _road_front(site["rect"], _raster_roads(layout))
			_check(not trial.has("error") and trial["points"][trial["depot"]] == front.get("point"),
				"seme %d: RoutePlanner usa il fronte della mappa passata" % game.seed)
			return
	_check(false, "sede %s assente dal layout di prova" % SITE)


func _check_hq_fronts() -> void:
	var game := FrontTestGame.new()
	for seed_value in [0, 42, 12345, 777]:
		var layout := MapData.layout_for_seed(seed_value, 4)
		var roads := _raster_roads(layout)
		var destinations := {}
		for district in layout["districts"]:
			var pad := MapData.pad_for_in(layout, district)
			destinations[district["id"]] = _closest_cell(pad.get_center(), roads.keys())
		var distances := Distance.build_distances(layout)
		_check(layout["hq_sites"].size() == 12, "seme %d: 12 fronti sede da verificare" % seed_value)
		for site in layout["hq_sites"]:
			var id := String(site["id"])
			var label := "seme %d, %s" % [seed_value, id]
			var front := _road_front(site["rect"], roads)
			_check(not front.is_empty(), label + ": un solo lato adiacente alla strada")
			if front.is_empty():
				continue
			var point: Vector2 = front["point"]
			var cell := _closest_cell(point, front["cells"])
			var steps := _road_steps(roads, cell)
			var expected := {}
			for client in destinations:
				expected[client] = steps.get(destinations[client], -1)
			_check(distances.get(id) == expected, label + ": distanze BFS dal fronte reale")

			game.site_id = id
			var config := RoutePlanner.build_config(layout, game)
			var attached: Array = []
			for edge in config.get("roads", []):
				if edge[0] == id:
					attached.append(edge[1])
			_check(config.get("depot") == id
				and RoutePlanner.point_for_node(config, id) == point
				and attached == [_cell_key(cell)], label + ": deposito e cella sul fronte reale")
			if seed_value == 42 and id == "hq_periferia":
				_check(point == Vector2(61, 186) and cell == Vector2i(61, 185)
					and expected["station"] == 212 and Distance.distance(4, id, "station", 42) == 212,
					label + " → station: 212 tile da (61,185)")
	game.free()
	var lot := Rect2(51, 183, 10, 6)
	_check(MapData.hq_access_point_in({"world_version": 4}, {"rect": lot}) == lot.get_center(),
		"v4 senza pad: fallback al centro")


func _raster_roads(layout: Dictionary) -> Dictionary:
	var roads := {}
	for rect: Rect2 in layout["roads"]:
		for x in range(int(rect.position.x), int(rect.end.x)):
			for y in range(int(rect.position.y), int(rect.end.y)):
				roads[Vector2i(x, y)] = true
	return roads


# Oracolo geometrico: ispeziona le strisce di celle esterne ai quattro bordi,
# senza usare il pad della sede, il punto d'accesso o lo snap di produzione.
func _road_front(lot: Rect2, roads: Dictionary) -> Dictionary:
	var result := {}
	var lo := Vector2i(lot.position)
	var hi := Vector2i(lot.end)
	for side: Vector2i in SIDES:
		var cells := []
		var point := lot.get_center()
		if side.x != 0:
			point.x = lo.x if side.x < 0 else hi.x
			var x := lo.x - 1 if side.x < 0 else hi.x
			for y in range(lo.y, hi.y):
				var cell := Vector2i(x, y)
				if roads.has(cell):
					cells.append(cell)
		else:
			point.y = lo.y if side.y < 0 else hi.y
			var y := lo.y - 1 if side.y < 0 else hi.y
			for x in range(lo.x, hi.x):
				var cell := Vector2i(x, y)
				if roads.has(cell):
					cells.append(cell)
		if not cells.is_empty():
			if not result.is_empty():
				return {}
			result = {"point": point, "cells": cells}
	return result


func _cell_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _closest_cell(point: Vector2, candidates: Array) -> Vector2i:
	var best := Vector2i.ZERO
	var best_distance := INF
	for cell: Vector2i in candidates:
		var distance := point.distance_squared_to(Vector2(cell) + Vector2(0.5, 0.5))
		if distance < best_distance or (distance == best_distance and _cell_key(cell) < _cell_key(best)):
			best = cell
			best_distance = distance
	return best


func _road_steps(roads: Dictionary, start: Vector2i) -> Dictionary:
	var steps := {start: 0}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for side: Vector2i in SIDES:
			var next := cell + side
			if roads.has(next) and not steps.has(next):
				steps[next] = steps[cell] + 1
				queue.append(next)
	return steps


func _check_surprise_catalog() -> void:
	var game := State.new()
	var defs := GameData.locations_for_world(3)
	for seed_value in range(32):
		game.seed = seed_value
		for date in range(1, 500):
			var index := GameData.surprise_target_index(game.seed, date, defs.size())
			if index < 48 or GameData.surprise_id(game.seed, date) not in ["viral_post", "roadworks"]:
				continue
			game.day = date
			game.world_version = 3
			var row := game._surprise_for_day(date)
			game.world_version = 4
			_check(row.get("loc_ids") == [defs[index]["id"]] and game._surprise_for_day(date) == row,
				"imprevisti v3 e v4: stesso bersaglio anche tra le ultime 24 locazioni")
			game.free()
			return
	_check(false, "nessuna fixture con imprevisto mirato a una locazione del catalogo v3")
	game.free()


func _check(condition: bool, label: String) -> void:
	print(("OK: " if condition else "FAIL: ") + label)
	if not condition:
		failed += 1
