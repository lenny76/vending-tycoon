extends SceneTree

# Attivazione del mondo v5 nel core (docs/analisi_mappa_v5.md): le nuove
# partite usano LATEST_WORLD = 5 (72 locazioni + 12 lotti sede dai cataloghi
# v3); i salvataggi v1-v4 restano invariati e nessun schema viene toccato
# (SCHEMA_VERSION resta 2). RoadDistance è guidato dal seme anche in v5,
# con cache per (mondo, seme intero a 64 bit). La geometria completa è
# verificata da tools/test_mappa_v5.gd (prototipo); qui solo il contratto
# core: nuova partita, distanze, round-trip, diagnostica e non-regressione
# di v4/v3.

const State := preload("res://src/core/GameState.gd")
const Distance := preload("res://src/core/RoadDistance.gd")
const Diagnostics := preload("res://src/core/GameDiagnostics.gd")
const SITE := "hq_centro"
const CLIENT := "gym"

var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_mappa_v5_core_%d.json" % OS.get_process_id()
	_test_new_game()
	_test_distances()
	_test_round_trip()
	_test_v4_save_still_loads()
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	print("=== Fine test: %d fallimenti ===" % failed)
	quit(1 if failed else 0)


# --- Nuova partita: mondo v5, cataloghi v3, layout valido --------------------

func _test_new_game() -> void:
	print("-- v5: contratto nuova partita --")
	var game := State.new()
	_check(game.start_new_game(12345) == OK, "start_new_game: OK")
	_check(GameData.LATEST_WORLD == GameData.PROCEDURAL_V5_WORLD and GameData.PROCEDURAL_V5_WORLD == 5,
		"LATEST_WORLD è il mondo procedurale v5")
	_check(game.world_version == 5, "nuova partita: world_version 5")
	_check(game.locations.size() == 72 and GameData.hq_sites_for_world(5).size() == 12,
		"v5: 72 locazioni e 12 lotti sede (cataloghi v3 condivisi con v4)")
	_check(GameData.locations_for_world(5) == GameData.locations_for_world(4)
		and GameData.hq_sites_for_world(5) == GameData.hq_sites_for_world(4),
		"v5: stessi cataloghi di v4")
	var layout := MapData.layout_for_seed(12345, 5)
	_check(layout == MapData.generate_layout(12345, 5) and MapData.layout_errors(layout).is_empty(),
		"v5 seme 12345: layout deterministico e valido (nessun fallback del generatore)")
	_check(int(layout["world_version"]) == 5 and int(layout["grid_w"]) == 192
		and int(layout["grid_h"]) == 232 and int(layout["world_w"]) == 3072
		and int(layout["world_h"]) == 3712, "v5: griglia 192×232, mondo 3072×3712")
	_check(layout["districts"].size() == 72 and layout["hq_sites"].size() == 12,
		"v5: 72 quartieri e 12 sedi nel layout")
	# Le chiavi extra del prototipo (isolati, block_zones, zone) non
	# cambiano il contratto: i consumatori core le ignorano.
	_check(typeof(layout.get("isolati")) == TYPE_ARRAY and typeof(layout.get("block_zones")) == TYPE_ARRAY,
		"v5: chiavi extra presenti e ignorabili dal core")
	game.free()


# --- Distanze stradali v5: per seme, cache a 64 bit, mondi vicini intatti ----

func _test_distances() -> void:
	print("-- v5: distanze stradali e cache --")
	var expected_a := Distance.build_distances(MapData.layout_for_seed(1, 5))
	var expected_b := Distance.build_distances(MapData.layout_for_seed(42, 5))
	_check(expected_a.size() == 12 and expected_b.size() == 12 and expected_a != expected_b,
		"v5: due semi producono reti diverse, 12 righe sede per seme")
	_check(Distance.distance(5, SITE, CLIENT, 1) == int(expected_a[SITE][CLIENT])
		and Distance.distance(5, SITE, CLIENT, 42) == int(expected_b[SITE][CLIENT]),
		"v5: distance dai layout dei semi 1 e 42")
	_check(Distance.distance(5, SITE, CLIENT, 1) == int(expected_a[SITE][CLIENT])
		and Distance.distance(5, SITE, CLIENT, 42) == int(expected_b[SITE][CLIENT]),
		"v5: le chiamate ripetute restituiscono la cache per seme")
	# Seme largo a 64 bit: la chiave della cache non deve collidere con i
	# semi che condividono i 32 bit bassi (come nel test core v4).
	var wide_seed := 1 + (1 << 32)
	var wide_layout := MapData.layout_for_seed(wide_seed, 5)
	_check(MapData.layout_errors(wide_layout).is_empty(),
		"v5 seme largo 64 bit: layout valido (nessun fallback del generatore)")
	var wide := Distance.build_distances(wide_layout)
	var differing_pair_found := false
	for site in wide:
		for id in wide[site]:
			if wide[site][id] != expected_a[site][id]:
				_check(Distance.distance(5, site, id, wide_seed) == wide[site][id]
					and Distance.distance(5, site, id, 1) == expected_a[site][id],
					"cache v5: nessuna collisione tra semi con gli stessi 32 bit bassi")
				differing_pair_found = true
				break
		if differing_pair_found:
			break
	_check(differing_pair_found, "fixture dei semi a 64 bit con distanze diverse")
	# I mondi vicini non vengono contaminati dalle queries v5.
	_check(Distance.distance(4, SITE, CLIENT, 42)
		== int(Distance.build_distances(MapData.layout_for_seed(42, 4))[SITE][CLIENT]),
		"v4: distanze invariate dopo le queries v5")
	_check(Distance.distance(3, SITE, CLIENT, 42) == 65 and Distance.distance(3, SITE, CLIENT) == 65,
		"v3: mondo fisso invariato (ancora 65 tile)")
	_check(Distance.distance(1, SITE, CLIENT, 42) == -1,
		"v1 legacy: nessuna distanza su strada")


# --- Round-trip v5: snapshot, load, diagnostica ------------------------------

func _test_round_trip() -> void:
	print("-- v5: round-trip salvataggio e diagnostica --")
	var game := State.new()
	var loaded := State.new()
	_check(game.start_new_game(7) == OK, "v5: nuova partita con seme 7")
	var layout := MapData.layout_for_seed(7, 5)
	_check(MapData.layout_errors(layout).is_empty(), "v5 seme 7: layout valido")
	var expected := Distance.build_distances(layout)
	_check(game.buy_hq(SITE) and game.manage_hq(SITE, "buy_van") and game.manage_hq(SITE, "hire"),
		"v5: sede, furgone e operatore acquistabili col budget iniziale")
	game.sign_agreement(CLIENT)
	_check(game.manage_warehouse(SITE, "buy") and game.buy_machine(CLIENT),
		"v5: distributore installato dal magazzino della sede")
	var plan := game.delivery_capacity(game.day + 1)
	var stops: Array = plan["effective"]["stops"]
	var expected_distance := int(expected[SITE][CLIENT])
	_check(stops.size() == 1 and stops[0]["id"] == CLIENT and stops[0]["distance"] == expected_distance
		and plan["transport_cost"] == Distance.transport_cost(expected_distance),
		"v5: il preventivo usa il costo stradale del layout v5")
	var snap := game._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK and SaveSystem.write_snapshot(snap) == OK,
		"v5: snapshot valido e scritto su file (schema invariato)")
	_check(int(snap["schema_version"]) == SaveSystem.SCHEMA_VERSION and SaveSystem.SCHEMA_VERSION == 2,
		"v5: nessuno schema nuovo (SCHEMA_VERSION resta 2)")
	_check(loaded.load_saved_game() == OK and loaded._build_snapshot() == snap
		and loaded.world_version == 5 and loaded.seed == 7
		and MapData.generate_layout(loaded.seed, loaded.world_version) == layout
		and loaded.hq_road_distance(SITE, CLIENT) == expected_distance,
		"round-trip v5: stesso snapshot, mondo, seme, layout e distanza")
	var reachable := 0
	for id in expected[SITE]:
		if int(expected[SITE][id]) >= 0:
			reachable += 1
	_check(reachable == 72, "v5: rete connessa, tutte le 72 locazioni raggiungibili")
	var report := Diagnostics.report_from_snapshot(snap)
	var live_report := Diagnostics.build_report(game)
	_check(report == live_report and not report.has("errore")
		and report.get("world_version") == 5 and report.get("seme") == 7
		and report["sedi"][0]["copertura"]["reachable"] == 72
		and report["consegne"]["transport_cost"] == Distance.transport_cost(expected_distance)
		and report["consegne"]["planned_stops"] == 1
		and not (report["avvisi"] as Array).any(func(w: Dictionary) -> bool: return w["code"] == "mondo_incoerente"),
		"report da snapshot v5: mondo, seme, copertura e costo del layout corretti")
	game.free()
	loaded.free()


# --- Non-regressione: un salvataggio v4 esplicito continua a caricare --------

func _test_v4_save_still_loads() -> void:
	print("-- v4: salvataggi espliciti invariati --")
	var game := State.new()
	_check(game.start_new_game(42) == OK, "v4 fixture: nuova partita salvata")
	# Le nuove partite ora sono v5; la fixture v4 esplicita basta fissare il
	# mondo sull'oggetto (stessi cataloghi di v5).
	game.world_version = GameData.PROCEDURAL_CITY_WORLD
	var layout := MapData.layout_for_seed(42, 4)
	_check(layout != MapData.layout_for_seed(42, 5), "v4 e v5: geometrie diverse allo stesso seme")
	var expected := Distance.build_distances(layout)
	var snap := game._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK and SaveSystem.write_snapshot(snap) == OK,
		"v4: snapshot valido e scritto su file")
	var loaded := State.new()
	_check(loaded.load_saved_game() == OK and loaded._build_snapshot() == snap
		and loaded.world_version == 4 and loaded.seed == 42
		and MapData.generate_layout(loaded.seed, loaded.world_version) == layout
		and loaded.hq_road_distance(SITE, CLIENT) == int(expected[SITE][CLIENT]),
		"salvataggio v4: mondo, seme, layout e distanza invariati")
	var report := Diagnostics.report_from_snapshot(snap)
	_check(report.get("world_version") == 4 and report.get("seme") == 42
		and not (report["avvisi"] as Array).any(func(w: Dictionary) -> bool: return w["code"] == "mondo_incoerente"),
		"report da snapshot v4: mondo e seme riportati correttamente")
	loaded.free()
	game.free()


func _check(condition: bool, label: String) -> void:
	print(("  OK  " if condition else "  FAIL  ") + label)
	if not condition:
		failed += 1