extends SceneTree

const State := preload("res://src/core/GameState.gd")
const Distance := preload("res://src/core/RoadDistance.gd")
const CENTER := "hq_centro"
const NORTH := "hq_ovest"
const SOUTH := "hq_sud_a"

var failed := 0
var changes := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	print(("  OK  " if condition else "  FAIL  ") + label)
	if not condition:
		failed += 1


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_sedi_multiple_%d.json" % OS.get_process_id()
	_test_management()
	_test_deliveries()
	_test_network_edge_cases()
	_test_snapshots()
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	print("=== Fine test: %d fallimenti ===" % failed)
	quit(1 if failed else 0)


func _game() -> State:
	var game := State.new()
	game._reset_state()
	game.seed = 55
	return game


func _test_management() -> void:
	var g := _game()
	g.reputation = 0.0
	g.changed.connect(func() -> void: changes += 1)
	var expected := 0.0
	for id in [NORTH, SOUTH, CENTER]:
		_check(g.buy_hq(id) and g.hq_offer(id)["level"] == 1, "lotto iniziale senza soglia di reputazione: " + id)
		expected += 180.0
	_check(g.owned_hq_ids() == [CENTER, SOUTH, NORTH] and g.cash == GameData.STARTING_CASH - expected,
		"tre lotti da €180 in ordine di catalogo")
	_check(not g.buy_hq(CENTER) and not g.buy_hq("inesistente"), "rifiuta duplicati e ID ignoti")
	_check(g.manage_hq(CENTER, "buy_van") and g.manage_hq(CENTER, "hire")
		and g.manage_hq(CENTER, "hire_tech") and g.manage_warehouse(CENTER, "buy"),
		"acquisti di risorse della singola sede")
	_check(g.hq_offer(SOUTH)["resources"] == {"vehicles": 0, "staff": 0, "technicians": 0, "machines": 0},
		"risorse indipendenti")
	var amounts := {"vehicles": 1, "staff": 1, "technicians": 1, "machines": 1}
	var before := g._build_snapshot()
	var before_changes := changes
	_check(g.move_hq_resources(CENTER, SOUTH, amounts, true) and g._build_snapshot() == before
		and changes == before_changes, "anteprima senza effetti")
	_check(not g.move_hq_resources(CENTER, SOUTH, {"vehicles": 1, "machines": 2})
		and not g.move_hq_resources(CENTER, SOUTH, {"vehicles": -1})
		and not g.move_hq_resources(CENTER, SOUTH, {"vehicles": 1.0})
		and not g.move_hq_resources(CENTER, SOUTH, {"extra": 0})
		and g._build_snapshot() == before and changes == before_changes, "validazione atomica di sorgente e quantità")
	_check(g.move_hq_resources(CENTER, SOUTH, amounts) and changes == before_changes + 1
		and g.hq_offer(SOUTH)["resources"] == amounts and g.cash == before["cash"]
		and g._build_snapshot()["contabilita"] == before["contabilita"], "spostamento gratuito e una notifica")
	g.cash = 1000.0
	_check(g.manage_hq(CENTER, "buy_van") and not g.move_hq_resources(SOUTH, CENTER, amounts),
		"rifiuta destinazione piena senza dismettere risorse")
	_check(g.hq_offer(SOUTH)["resources"] == amounts and g.warehouse_space(SOUTH) == 1, "sede sorgente intatta")
	var other := g.hq_offer(CENTER)["resources"] as Dictionary
	g.cash = 149.99
	_check(not g.upgrade_hq(SOUTH) and not g.buy_hq("hq_est"), "blocco cassa upgrade e acquisizione")
	g.cash = 5000.0
	for level in range(1, 6):
		var cash_before := g.cash
		_check(g.hq_offer(SOUTH)["upgrade_cost"] == 150.0 * level and g.upgrade_hq(SOUTH)
			and is_equal_approx(g.cash, cash_before - 150.0 * level), "costo potenziamento livello %d" % (level + 1))
		expected += 150.0 * level
		var offer := g.hq_offer(SOUTH)
		var l := level + 1
		_check(offer["capacity"] == {"vehicles": l, "staff": l, "technicians": l, "storage": 2 * l, "radius": 20 + 5 * l}
			and offer["upkeep"] == 6.0 + 2.0 * level and offer["resources"] == amounts
			and offer["daily_cost"] == offer["upkeep"] + 4.0 + 14.0 + 18.0, "capacità, raggio, utenza e risorse")
	_check(not g.upgrade_hq(SOUTH) and g.hq_offer(SOUTH)["upgrade_cost"] == 0.0
		and g.accounting_summary()["invest_detail"]["invest_hq"] == expected, "livello 6 e investimento cumulato")
	var resale := 0.70 * (180.0 + 150.0 + 300.0 + 450.0 + 600.0 + 750.0) + 126.0 + 175.0
	_check(is_equal_approx(g.hq_offer(SOUTH)["resale"], resale), "rivendita include potenziamenti, furgoni e magazzino")
	var prior := g.cash
	_check(g.transfer_hq(SOUTH, "hq_est") and g.cash == prior - 54.0 and not g.hq_offer(SOUTH)["owned"]
		and g.hq_offer("hq_est")["level"] == 6 and g.hq_offer("hq_est")["resources"] == amounts
		and g.hq_offer(CENTER)["resources"] == other, "permuta di livello/risorse, altre sedi intatte")
	g.last_delivery_report = {"day": 1}
	prior = g.cash
	_check(g.sell_hq("hq_est") and is_equal_approx(g.cash, prior + resale) and g.has_hq()
		and not g.last_delivery_report.is_empty(), "vendita parziale mantiene rete e consuntivo")
	_check(g.sell_hq(CENTER) and g.sell_hq(NORTH) and not g.has_hq()
		and g.last_delivery_report.is_empty(), "vendita ultima sede svuota consuntivo")
	g.free()


func _add_machines(g: State, id: String, count: int, stock := 0) -> void:
	var loc := g._location(id)
	g._activate_concession(loc, 60)
	for slot in range(count):
		loc["machines"].append({"product_id": "water" if slot % 2 == 0 else "coffee",
			"stock": stock, "price": 1.0, "condition": 100.0, "broken": false})
	g._sync_machine_alias(loc)


func _team(g: State, id: String) -> void:
	_check(g.buy_hq(id) and g.manage_hq(id, "buy_van") and g.manage_hq(id, "hire"), "squadra " + id)


func _test_deliveries() -> void:
	var g := _game()
	_check(g.hq_road_distance(CENTER, "station") == 53 and g.hq_road_distance(CENTER, "convention") == 166
		and g.hq_road_distance(SOUTH, "convention") == 2, "BFS: distanze nord, attraversamento ponte, sud")
	_check(g.hq_road_distance(CENTER, "inesistente") == -1, "ID senza collegamento")
	for pair in [[25, 1.0], [26, 0.85], [37, 0.85], [38, 0.70], [50, 0.70], [51, 0.55]]:
		_check(Distance.efficiency(pair[0], 25) == pair[1], "confine fascia raggio 25: %d" % pair[0])
	_check(is_equal_approx(Distance.transport_cost(53), 4.74)
		and is_equal_approx(Distance.transport_cost(166), 13.78), "trasporto: €0,50 + €0,08/tile")
	g.cash = 4500.0
	_team(g, NORTH)
	_team(g, SOUTH)
	_add_machines(g, "station", 1)
	_add_machines(g, "convention", 3)
	g.machine_at("convention", 0)["stock"] = 5
	var plan := g.delivery_capacity(g.day)
	_check(plan["teams"] == 2 and plan["max_stops"] == 8 and plan["max_units"] == 320,
		"capacità teorica di rete somma le sedi")
	var stops: Array = plan["stops"]
	_check(stops.size() == 3 and stops[0]["id"] == "convention" and stops[0]["site_id"] == SOUTH
		and stops[0]["units"] == 160 and stops[1]["site_id"] == NORTH and stops[1]["units"] == 75
		and stops[2]["id"] == "station" and stops[2]["site_id"] == NORTH, "split sud→nord e cliente nord servito da nord")
	# Il furgone nord ha già consumato 75 / 0.55 e può servire solo il
	# residuo di capacità alla stazione (distanza 30, efficienza 85%).
	_check(plan["units"] == 255 and plan["missed"].size() == 1 and plan["missed"][0]["units"] == 60
		and plan["sites"][SOUTH]["units"] == 160 and plan["sites"][NORTH]["units"] == 95, "consumo frazionario e residuo unico")
	_check(stops[0]["lines"].back()["slot"] == 2 and stops[0]["lines"].back()["units"] == 5
		and stops[1]["lines"][0]["slot"] == 2 and stops[1]["lines"][0]["units"] == 75, "due quote dello stesso slot senza duplicati")
	_check(is_equal_approx(plan["cost"], plan["stock_cost"] + plan["transport_cost"])
		and plan["sites"][SOUTH]["stops"].size() == 1 and plan["sites"][NORTH]["stops"].size() == 2, "totali e soste per sede")
	var cash_before := g.cash
	g.cash = float(plan["cost"]) - 0.01
	var no_cash := g.delivery_capacity(g.day)
	_check(no_cash["units"] == plan["units"] and not no_cash["can_afford"] and no_cash["effective"]["units"] == 0
		and no_cash["effective"]["cost"] == 0.0 and no_cash["effective"]["missed"].size() == 2
		and no_cash["effective"]["missed"][0]["reason"] == g.MISS_REASON_CASH, "giro effettivo sospeso, teorico invariato")
	g._auto_deliver()
	_check(g.last_delivery_report["stops"].is_empty() and g.machine_at("convention", 0)["stock"] == 5,
		"nessun addebito parziale o consegna con cassa insufficiente")
	g.cash = cash_before
	var next_plan := g.delivery_capacity(g.day + 1)
	var forecast := g.forecast_next_day()
	_check(forecast["deliveries"] == next_plan["cost"] and forecast["transport"] == next_plan["transport_cost"]
		and is_equal_approx(forecast["delta"], forecast["income"] - forecast["deliveries"]
			- forecast["hq_cost"] - forecast["rent"] - forecast["repairs"] - forecast["fines"]), "previsione con quota trasporti")
	g._auto_deliver()
	var summary := g.accounting_summary()
	var weekly := g.weekly_balance()
	_check(g.machine_at("convention", 0)["stock"] == 80 and g.machine_at("convention", 1)["stock"] == 80
		and g.machine_at("convention", 2)["stock"] == 80 and g.machine_at("station", 0)["stock"] == 20,
		"lo split consuma ogni riga una sola volta")
	_check(is_equal_approx(cash_before - g.cash, plan["cost"]) and g.last_delivery_report["cost"] == plan["cost"]
		and summary["stock_cost"] == plan["stock_cost"] and summary["logistics"] == plan["transport_cost"]
		and g.last_delivery_report["stops"][0]["site_id"] == SOUTH, "addebito scorte e logistica, consuntivo per sede")
	_check(is_equal_approx(weekly["logistics"], plan["transport_cost"])
		and is_equal_approx(weekly["variable"], plan["cost"])
		and is_equal_approx(weekly["days"].back()["net"], -float(plan["cost"]))
		and is_equal_approx(weekly["net"], -float(plan["cost"])), "bilancio settimanale include i trasporti")
	g.free()


func _test_snapshots() -> void:
	var g := _game()
	for count in range(3):
		if count > 0:
			var id := [NORTH, SOUTH][count - 1] as String
			_check(g.buy_hq(id) and g.upgrade_hq(id), "round-trip: prepara sede livello 2")
		var snap := g._build_snapshot()
		var loaded := _game()
		_check(SaveSystem.write_snapshot(snap) == OK and loaded.load_saved_game() == OK
			and loaded.owned_hq_ids().size() == count and loaded._build_snapshot() == snap, "round-trip schema 2: %d sedi" % count)
		loaded.free()
	var v1 := g._build_snapshot()
	v1["schema_version"] = 1
	v1.erase("hq_sites")
	v1["contabilita"].erase("logistics")
	for id in SaveSystem.LEGACY_HQ_LEVELS:
		var level := int(SaveSystem.LEGACY_HQ_LEVELS[id])
		v1["hq_site_id"] = id
		for key in GameData.HQ_RESOURCE_KEYS:
			v1["hq_" + key] = level * (2 if key == "machines" else 1)
		var saved := _game()
		_check(SaveSystem.write_snapshot(v1) == OK and saved.load_saved_game() == OK, "migrazione file schema 1: " + id)
		var offer := saved.hq_offer(id)
		_check(offer.get("level") == level and offer.get("resources") ==
			{"vehicles": level, "staff": level, "technicians": level, "machines": 2 * level}
			and saved.accounting_summary()["logistics"] == 0.0
			and saved._build_snapshot()["schema_version"] == 2, "migrazione preserva livello e contatori storici")
		saved.free()
	var bad := g._build_snapshot()
	var site: Dictionary = bad["hq_sites"][0]
	for level in [0, 7, 2.5]:
		site["level"] = level
		_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "livello non valido: %s" % level)
	site["level"] = 2
	site["machines"] = 5
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "contatore oltre capacità")
	site["machines"] = 0
	var site_id: String = site["site_id"]
	site["site_id"] = "hq_inesistente"
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "lotto ignoto")
	site["site_id"] = bad["hq_sites"][1]["site_id"]
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "lotto duplicato")
	site["site_id"] = site_id
	bad["world_version"] = GameData.LEGACY_WORLD
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "mondo legacy senza lotti")
	bad["world_version"] = GameData.CURRENT_WORLD
	bad["schema_version"] = 99
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "schema ignoto")
	g.free()


func _test_network_edge_cases() -> void:
	var disconnected := Distance.build_distances({
		"roads": [Rect2(0, 0, 6, 2), Rect2(20, 0, 6, 2)],
		"hq_sites": [{"id": CENTER, "rect": Rect2(0, 2, 10, 6)}],
		"districts": [{"id": "isola", "rect": Rect2(20, 2, 6, 6)}],
	})
	_check(not disconnected[CENTER].has("isola"), "BFS non collega componenti stradali separate")
	var g := _game()
	_team(g, CENTER)
	_add_machines(g, "station", 2)
	var partial := g.delivery_capacity(g.day + 1)
	var manual_cost := g.stock_purchase_cost(GameData.product_by_id("water"), 80)
	# Il manuale resta un'alternativa senza trasporto e non deve essere
	# indebitamente maggiorato.
	g.cash = manual_cost - 0.01
	var stalled := g.stall_indicator()
	_check(stalled["stuck"] and stalled["needed"] == manual_cost and partial["transport_cost"] > 0.0,
		"stallo: rifornimento manuale più economico del giro con trasporti")
	var loc := g._location("station")
	loc["id"] = "isola"
	var plan := g.delivery_capacity(g.day)
	_check(plan["stops"].is_empty() and plan["missed"].size() == 1
		and plan["missed"][0]["reason"] == g.MISS_REASON_UNREACHABLE, "cliente senza collegamento, non carico esaurito")
	loc["id"] = "station"
	g.cash = 1000.0
	_check(g.buy_hq(SOUTH) and g.manage_hq(CENTER, "hire_tech") and g.manage_hq(SOUTH, "hire_tech"),
		"un tecnico per sede")
	for machine in loc["machines"]:
		machine["broken"] = true
	var before := g.cash
	g._auto_repair_technicians()
	_check(not g.machine_at("station", 0)["broken"] and not g.machine_at("station", 1)["broken"]
		and g.cash == before - 2 * GameData.REPAIR_COST, "entrambi i tecnici riparano sulla stessa concessione")
	g.free()
