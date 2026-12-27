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
	_test_split_guard_and_forecast()
	_test_network_edge_cases()
	_test_snapshots()
	_test_world_v3()
	_test_coverage()
	_test_team_mismatch()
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


# Macchine sandwich a prezzo 1,0 con scorte personalizzate (fixture della
# guardia degli split: la domanda prevista a scaffali pieni è deterministica).
func _add_sandwich(g: State, id: String, stocks: Array) -> void:
	var loc := g._location(id)
	g._activate_concession(loc, 60)
	loc["machines"] = []
	for stock in stocks:
		loc["machines"].append({"product_id": "sandwich", "stock": int(stock),
			"price": 1.0, "condition": 100.0, "broken": false})
	g._sync_machine_alias(loc)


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


# Issue #58: guardia contro gli split minimi costosi e previsione con
# scorte post-consegna del piano effettivo.
func _test_split_guard_and_forecast() -> void:
	# Scenario 1: harbor (77) e convention (76) sono entrambi serviti da sud;
	# il residuo di 7 unità di convention richiederebbe una sosta da ovest
	# (distanza 143, trasporto €11,94) ma la prima sosta (69 unità) copre già
	# la domanda prevista (40): lo split è rinviato.
	var g := _game()
	g.cash = 5000.0
	_team(g, SOUTH)
	_team(g, NORTH)
	_add_sandwich(g, "harbor", [3])
	_add_sandwich(g, "convention", [4])
	var plan := g.delivery_capacity(g.day)
	var stops: Array = plan["stops"]
	_check(stops.size() == 2 and stops[0]["id"] == "harbor" and stops[0]["site_id"] == SOUTH
			and stops[0]["units"] == 77 and stops[1]["id"] == "convention"
			and stops[1]["site_id"] == SOUTH and stops[1]["units"] == 69,
			"guardia split: due soste da sud (harbor 77, convention 69), nessuna da ovest")
	_check(plan["units"] == 146 and plan["missed"].size() == 1
			and plan["missed"][0]["id"] == "convention" and plan["missed"][0]["units"] == 7
			and plan["missed"][0]["reason"] == g.MISS_REASON_DEFERRED,
			"guardia split: residuo di 7 unità rinviato con motivo dedicato")
	_check(is_equal_approx(plan["transport_cost"], 3.80) and is_equal_approx(plan["cost"], 179.00)
			and is_equal_approx(plan["cost"], plan["stock_cost"] + plan["transport_cost"])
			and plan["effective"]["units"] == 146 and plan["effective"]["cost"] == plan["cost"],
			"guardia split: trasporti €3,80, totale coerente e giro effettivo invariato")
	g.free()
	# Scenario 2: convention riceve 30 unità da sud e 10 da ovest: la prima
	# sosta (30) NON copre la domanda prevista (40), quindi lo split minimo
	# da 10 unità resta (il furgone ovest ha comunque capacità per 88).
	var g2 := _game()
	g2.cash = 5000.0
	_team(g2, SOUTH)
	_team(g2, NORTH)
	_add_sandwich(g2, "botanical", [30, 0])
	_add_sandwich(g2, "convention", [40])
	var plan2 := g2.delivery_capacity(g2.day)
	var stops2: Array = plan2["stops"]
	_check(stops2.size() == 3 and plan2["units"] == 170 and plan2["missed"].is_empty(),
			"guardia split: split da 10 unità conservato (30 < domanda prevista 40)")
	_check(stops2[0]["id"] == "botanical" and stops2[0]["site_id"] == SOUTH and stops2[0]["units"] == 130
			and stops2[1]["id"] == "convention" and stops2[1]["site_id"] == SOUTH and stops2[1]["units"] == 30
			and stops2[2]["id"] == "convention" and stops2[2]["site_id"] == NORTH and stops2[2]["units"] == 10,
			"guardia split: convention servita da sud (30) e ovest (10), botanical da sud (130)")
	g2.free()
	# Scenario 3: il giro del mattino precede le vendite: la previsione del
	# giorno 2 (seed 55, senza imprevisti) usa le scorte post-consegna del
	# piano effettivo e coincide con l'incasso reale di advance_day().
	var g3 := _game()
	g3.cash = 5000.0
	_team(g3, SOUTH)
	_team(g3, NORTH)
	_add_sandwich(g3, "botanical", [30, 0])
	_add_sandwich(g3, "convention", [40])
	var before := g3._build_snapshot()
	var forecast := g3.forecast_next_day()
	_check(forecast["income"] > 0.0 and is_equal_approx(forecast["income"], 69.0)
			and is_equal_approx(forecast["deliveries"], 218.14)
			and is_equal_approx(forecast["transport"], 14.14),
			"previsione: incassi €69,00 sulle scorte post-consegna, consegne €218,14")
	_check(forecast == g3.forecast_next_day() and before == g3._build_snapshot(),
			"previsione post-consegna: pura e ripetibile")
	g3.advance_day()
	var summary := g3.accounting_summary()
	_check(is_equal_approx(forecast["income"], float(summary["revenue"])),
			"previsione post-consegna: incasso previsto uguale all'incasso reale")
	_check(is_equal_approx(float(summary["stock_cost"]) + float(summary["logistics"]),
			float(forecast["deliveries"])),
			"previsione post-consegna: addebito reale uguale al costo previsto")
	g3.free()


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


# Issue #62 (fase core): il mondo v3 è una civiltà giocabile completa a livello
# di dati — nuovi lotti sede, distanze su tutta la rete, salvataggi v3 con
# compatibilità totale verso v1/v2.
func _test_world_v3() -> void:
	print("-- world v3: sedi, distanze e salvataggi (issue #62) --")
	var g := _game()
	# Fixture v2: i lotti nuovi sono fuori catalogo.
	_check(g.hq_offer("hq_nord").is_empty(), "v2: hq_nord fuori dal catalogo")
	_check(g.hq_road_distance(CENTER, "station") == 53 and g.hq_road_distance(SOUTH, "convention") == 2,
		"ancore v2 invariate: centro→stazione 53, sud A→convention 2")
	# Fixture storica esplicita: le nuove partite ora sono v5.
	g.world_version = GameData.FIXED_CITY_WORLD
	g._init_locations()
	_check(g.world_version == 3 and g.locations.size() == 72, "v3: mondo 3 con 72 locazioni")
	var offer: Dictionary = g.hq_offer("hq_nord")
	_check(not offer.is_empty() and String(offer["name"]) == "Lotto nord" \
		and int(offer["level"]) == 0 and not bool(offer["owned"]),
		"v3: hq_nord in offerta (nuovo lotto, non posseduto)")
	g.cash = 5000.0
	_check(g.buy_hq("hq_nord") and g.upgrade_hq("hq_nord") and int(g.hq_offer("hq_nord")["level"]) == 2,
		"v3: acquisto e potenziamento di hq_nord")
	# Rete v3: hq_nord raggiunge tutte le 72 locazioni (ponti inclusi).
	var unreachable := 0
	for loc in g.locations:
		if g.hq_road_distance("hq_nord", String(loc["id"])) < 0:
			unreachable += 1
	_check(unreachable == 0, "v3: hq_nord collegata a tutte le 72 locazioni")
	# Cache per mondo: v2 → v3 → v2 non corrompe le distanze di nessuno.
	_check(Distance.distance(2, CENTER, "station") == 53, "cache: v2 centro→stazione 53 (prima del v3)")
	_check(Distance.distance(3, "hq_nord", "station") >= 0, "cache: v3 hq_nord→stazione collegata")
	_check(Distance.distance(2, CENTER, "station") == 53, "cache: v2 intatta dopo la costruzione v3")
	_check(Distance.distance(1, CENTER, "station") == -1, "cache: mondo legacy sempre -1")
	# Permuta tra lotti v3 e seconda sede per il test d'ordine.
	_check(g.transfer_hq("hq_nord", "hq_lungofiume"), "v3: permuta hq_nord → hq_lungofiume")
	_check(g.buy_hq("hq_sud_e"), "v3: seconda sede hq_sud_e")
	_check(g.owned_hq_ids() == ["hq_lungofiume", "hq_sud_e"], "v3: owned_hq_ids in ordine di catalogo")
	# Intel su id v3 e round-trip completo.
	_check(g.buy_market_intel("airport"), "v3: indagine di mercato su aeroporto (id v3)")
	var snap: Dictionary = g._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK and SaveSystem.write_snapshot(snap) == OK,
		"v3: snapshot valido e scritto su file")
	var loaded := _game()
	_check(loaded.load_saved_game() == OK and loaded.world_version == 3 and loaded.locations.size() == 72,
		"v3: round-trip mondo e 72 locazioni")
	_check(loaded.owned_hq_ids() == ["hq_lungofiume", "hq_sud_e"] \
		and int(loaded.hq_offer("hq_lungofiume")["level"]) == 2, "v3: round-trip sedi e livello")
	_check(loaded.has_market_intel("airport"), "v3: round-trip market intel su id v3")
	_check(loaded.seed == 55 and MapData.generate_layout(loaded.seed, loaded.world_version) == MapData.expanded_v3_layout(),
		"v3: il seme salvato non cambia la geometria fissa")
	loaded.free()
	# Normalizzazione: un array sedi riordinato nel file resta valido e viene
	# riordinato in catalogo al load (stesso snapshot dopo il round-trip).
	var reordered: Dictionary = snap.duplicate(true)
	var sites: Array = reordered["hq_sites"]
	var first: Dictionary = sites[0]
	sites[0] = sites[1]
	sites[1] = first
	_check(SaveSystem.validate_snapshot(reordered) == OK, "v3: array sedi riordinato accettato")
	_check(SaveSystem.write_snapshot(reordered) == OK, "v3: scrittura snapshot riordinato")
	var reloaded := _game()
	_check(reloaded.load_saved_game() == OK and reloaded._build_snapshot() == snap,
		"v3: load riordina le sedi in ordine di catalogo")
	reloaded.free()
	# Schema 1 con sede su v3: rifiutato (gli snapshot v3 sono sempre schema 2).
	var legacy_v3: Dictionary = snap.duplicate(true)
	legacy_v3["schema_version"] = 1
	legacy_v3.erase("hq_sites")
	legacy_v3["hq_site_id"] = CENTER
	_check(SaveSystem.validate_snapshot(legacy_v3) == ERR_FILE_CORRUPT, "schema 1 con sede su v3 rifiutato")
	legacy_v3["hq_site_id"] = ""
	_check(SaveSystem.validate_snapshot(legacy_v3) == OK, "schema 1 senza sede su v3 accettato")
	# Rifiuti: mondo ignoto, lotto v3 in snapshot v2, intel v3 in snapshot v2.
	# v5 è ammesso: condivide i cataloghi v3 (72 locazioni, 12 lotti sede).
	var bad: Dictionary = snap.duplicate(true)
	bad["world_version"] = 5
	_check(SaveSystem.validate_snapshot(bad) == OK, "v5: snapshot con cataloghi v3 accettato")
	bad["world_version"] = 0
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "v3: world_version 0 rifiutato")
	var v2g := _game()
	_check(v2g.buy_hq(CENTER), "v2: sede fixture per i rifiuti")
	var v2snap: Dictionary = v2g._build_snapshot()
	var injected: Dictionary = v2snap["hq_sites"][0].duplicate(true)
	injected["site_id"] = "hq_nord"
	v2snap["hq_sites"].append(injected)
	_check(SaveSystem.validate_snapshot(v2snap) == ERR_FILE_CORRUPT, "v2: lotto hq_nord rifiutato")
	v2snap["hq_sites"].pop_back()
	v2snap["market_intel"]["airport"] = 30
	_check(SaveSystem.validate_snapshot(v2snap) == ERR_FILE_CORRUPT, "v2: market intel id v3 rifiutato")
	v2snap["market_intel"].erase("airport")
	v2snap["market_intel"]["station"] = 30
	_check(SaveSystem.validate_snapshot(v2snap) == OK, "v2: market intel id v2 accettato")
	v2g.free()
	g.free()


# Issue #64: copertura stradale per sede, fasce/conteggi e anteprime livello.
func _test_coverage() -> void:
	print("-- copertura sedi e anteprime (issue #64) --")
	var g := _game()
	g.cash = 5000.0
	var free_v2 := g.hq_coverage(CENTER)
	_check(not free_v2.is_empty() and not bool(free_v2["owned"]) and int(free_v2["level"]) == 1
			and int(free_v2["radius"]) == 25 and int(free_v2["teams"]) == 0 and not bool(free_v2["no_teams"]),
			"v2: lotto libero in anteprima Liv. 1 (R25, non posseduto, senza allarme squadre)")
	_check(g.hq_coverage("hq_nord").is_empty(), "v2: hq_nord fuori catalogo => nessuna copertura")
	_check(g.buy_hq(CENTER), "copertura: acquisto sede")
	var cov: Dictionary = g.hq_coverage(CENTER)
	_check(bool(cov["owned"]) and int(cov["level"]) == 1 and int(cov["radius"]) == 25
			and int(cov["teams"]) == 0 and bool(cov["no_teams"]) and not bool(cov["active"])
			and not bool(cov["preview"]), "sede senza squadre: no_teams segnalato, non attiva")
	var bands: Dictionary = cov["bands"]
	_check(bands.has(100) and bands.has(85) and bands.has(70) and bands.has(55)
			and int(bands[100]) + int(bands[85]) + int(bands[70]) + int(bands[55]) == int(cov["reachable"])
			and int(cov["reachable"]) <= int(cov["locations"]) and int(cov["locations"]) == 48,
			"fasce 100/85/70/55 coerenti: somma = locazioni raggiungibili (su 48 v2)")
	var consistent := true
	for loc in g.locations:
		var lid := String(loc["id"])
		var info: Dictionary = g.hq_service_info(CENTER, lid)
		if not is_equal_approx(float(cov["by_location"][lid]), float(info["efficiency"])):
			consistent = false
	_check(consistent, "by_location coincide con hq_service_info (efficienza stradale reale)")
	_check(int(bands[100]) == int(g.hq_service_info(CENTER, "station")["distance"]) * 0 + int(bands[100]) \
			and int(bands[100]) > 0, "la fascia 100% contiene almeno una locazione")
	_check(g.manage_hq(CENTER, "buy_van") and g.manage_hq(CENTER, "hire"), "copertura: squadra attiva")
	var active_cov: Dictionary = g.hq_coverage(CENTER)
	_check(int(active_cov["teams"]) == 1 and bool(active_cov["active"]) and not bool(active_cov["no_teams"]),
			"con furgone e operatore la sede è attiva")
	var up: Dictionary = g.hq_coverage_next(CENTER)
	_check(not up.is_empty() and int(up["level"]) == 2 and int(up["radius"]) == 30
			and bool(up["preview"]) and int(up["current"]["level"]) == 1
			and int(up["improved"]) > 0 and int(up["gained_100"]) >= 0
			and int(up["improved"]) <= int(up["locations"]),
			"anteprima upgrade: R25→R30, locazioni migliorate e fascia 100%")
	var l6: Dictionary = g.hq_coverage(CENTER, 6)
	_check(int(l6["radius"]) == 50 and int(l6["reachable"]) >= int(cov["reachable"])
			and bool(l6["preview"]), "anteprima Liv. 6: raggio 50 e copertura non inferiore")
	g.free()
	# World v3: nuovo lotto libero e livello trasferito.
	var g3 := _game()
	g3.world_version = GameData.FIXED_CITY_WORLD
	g3._init_locations()
	var prev: Dictionary = g3.hq_coverage("hq_nord", 1)
	_check(not prev.is_empty() and not bool(prev["owned"]) and int(prev["level"]) == 1
			and int(prev["radius"]) == 25 and int(prev["teams"]) == 0 and not bool(prev["no_teams"])
			and int(prev["locations"]) == 72 and int(prev["reachable"]) > 0,
			"anteprima acquisto su hq_nord: 72 locazioni nel mondo v3")
	var tr: Dictionary = g3.hq_coverage("hq_nord", 4)
	_check(int(tr["radius"]) == 40 and int(tr["reachable"]) >= int(prev["reachable"])
			and bool(tr["preview"]), "anteprima trasferimento: livello 4 => R40")
	g3.free()
	# Livello massimo: niente anteprima successiva.
	var g4 := _game()
	g4.cash = 99999.0
	_check(g4.buy_hq(CENTER), "copertura: sede per livello massimo")
	for i in range(GameData.HQ_MAX_LEVEL - 1):
		g4.upgrade_hq(CENTER)
	_check(int(g4.hq_coverage(CENTER)["level"]) == GameData.HQ_MAX_LEVEL
			and g4.hq_coverage_next(CENTER).is_empty() and g4.hq_coverage_next("hq_nord").is_empty(),
			"livello massimo: nessuna anteprima successiva; id ignoto => {}")
	g4.free()


# Diagnostica squadre: una sede con 5 operatori e 0 furgoni non ha squadre e
# non serve clienti; i messaggi devono spiegare il motivo.
func _test_team_mismatch() -> void:
	print("-- squadre: operatori senza furgoni / furgoni senza operatori --")
	var g := _game()
	g.cash = 5000.0
	_check(g.buy_hq(CENTER) and g.buy_hq(SOUTH), "squadre: due sedi")
	for i in range(4):
		g.upgrade_hq(SOUTH)
	_check(int(g.hq_offer(SOUTH)["level"]) == 5, "squadre: sede sud portata al livello 5")
	_add_sandwich(g, "gym", [0])
	g.hq_sites[SOUTH]["staff"] = 5  # fixture: 5 operatori spostati qui, 0 furgoni
	_check(int(g.hq_offer(SOUTH)["teams"]) == 0 and g.hq_team_shortage(SOUTH) == "mancano furgoni",
			"5 operatori e 0 furgoni: squadre 0, motivo «mancano furgoni»")
	_check(g.hq_team_issue(SOUTH).contains("5 operatori ma nessun furgone")
			and g.hq_team_issue(SOUTH).contains("squadre attive sono 0"),
			"messaggio esplicito: 5 operatori ma nessun furgone")
	var cap: Dictionary = g.delivery_capacity(g.day + 1)
	_check(int(cap["teams"]) == 0 and (cap["stops"] as Array).is_empty()
			and not (cap["missed"] as Array).is_empty()
			and String(cap["missed"][0]["reason"]) == g.MISS_REASON_NO_TEAM,
			"giro: 0 squadre => nessuna sosta, cliente scoperto per «nessuna squadra operativa»")
	g.hq_sites[SOUTH]["vehicles"] = 1
	_check(int(g.hq_offer(SOUTH)["teams"]) == 1 and g.hq_team_shortage(SOUTH).is_empty()
			and g.hq_team_issue(SOUTH).is_empty()
			and int(g.delivery_capacity(g.day + 1)["teams"]) == 1,
			"con un furgone nella sede: 1 squadra attiva e giro operativo")
	g.hq_sites[SOUTH]["staff"] = 0
	_check(int(g.hq_offer(SOUTH)["teams"]) == 0 and g.hq_team_shortage(SOUTH) == "manca un operatore"
			and g.hq_team_issue(SOUTH).contains("1 furgoni ma nessun operatore"),
			"1 furgone e 0 operatori: squadre 0, motivo «manca un operatore»")
	_check(g.hq_team_shortage(CENTER).is_empty() and g.hq_team_shortage("hq_nord").is_empty()
			and g.hq_team_issue(CENTER).is_empty(),
			"sede vuota (0/0) o id ignoto: nessun avviso di squilibrio")
	g.free()
