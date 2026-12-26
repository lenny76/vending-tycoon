extends SceneTree

# Test headless core delle issue #30, #34 e #35. Salvataggi isolati.
const State := preload("res://src/core/GameState.gd")
var _failures := 0
var _games: Array[State] = []


func _init() -> void:
	print("=== Test prestigio, mercato e gazzetta ===")
	SaveSystem.save_path = OS.get_user_data_dir() + "/vt_test_prestigio_%d.json" % Time.get_ticks_usec()
	_test_service_and_traffic()
	_test_market()
	_test_save()
	_test_balance_and_briefing()
	_test_pending()
	for game in _games:
		game.free()
	for path in [SaveSystem.save_path, SaveSystem.save_path + ".bak", SaveSystem.save_path + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		print("  FAIL: " + message)


func _game() -> State:
	var game := State.new()
	game._reset_state()
	game.seed = 12345
	_games.append(game)
	return game


func _open(game: State, id: String, product: String, stock: int = 80) -> void:
	var loc := game._location(id)
	game._activate_concession(loc, 30)
	loc["concessione"]["canone"] = float(loc["canone_base"])
	_fixture_warehouse(game, 1, true)
	_check(game.buy_machine(id), "installazione fixture: " + id)
	game.set_product(id, product)
	game._machine_at(loc, 0)["stock"] = stock


func _test_service_and_traffic() -> void:
	print("-- Prestigio: servizio, ritmo e vendite --")
	var game := _game()
	for loc in game.locations:
		var prestige := game.location_prestige(loc["id"])
		_check(prestige["score"] == 50.0 and prestige["multiplier"] == 1.0, "partenza neutra")
	_open(game, "station", "coffee")
	_open(game, "gym", "water")
	_open(game, "supermarket", "water", 2)
	_open(game, "office", "coffee")
	_open(game, "factory", "coffee", 0)
	game._location("gym")["machine"]["broken"] = true
	game.set_price("office", 3.0)
	game.advance_day()
	_check(game.location_prestige("station")["score"] == 51.0, "servizio buono con 1/2 preferiti: +1")
	for id in ["gym", "supermarket", "office", "factory"]:
		_check(game.location_prestige(id)["score"] == 48.5, "disservizio: -1,5 a " + id)
	_check(game.location_prestige("park")["score"] == 50.0, "lotto non servito invariato")
	var actual: Array = []
	for score in [0.0, 100.0, 100.0]:
		var sim := _game()
		_open(sim, "station", "coffee")
		sim._location("station")["prestige"] = score
		sim._location("stadium")["prestige"] = score
		var multiplier := 0.88 if score == 0.0 else 1.12
		_check(sim.location_prestige("station")["delta_pct"] == (-12 if score == 0.0 else 12), "limiti %")
		var weekday := sim.event_modifiers(2)
		var weekend := sim.event_modifiers(6)
		_check(sim.traffic_for_day("station", 2) == roundi(120.0 * multiplier
				* float(weekday["traffic_mult"])), "traffico senza ritmo, con calendario città")
		_check(sim.traffic_for_day("stadium", 6) == roundi(73.0 * 1.85 * multiplier
				* float(weekend["traffic_mult"]) * float(weekend["loc_traffic_mult"].get("stadium", 1.0))),
				"traffico × ritmo × prestigio × calendario città")
		var forecast := sim.forecast_for_product("station", "coffee")
		_check(sim.location_product_demands("station")["coffee"]["sales"] == forecast["sales"], "domanda coerente")
		_check(sim.forecast_next_day()["income"] == forecast["revenue"], "stima rete coerente")
		sim.advance_day()
		_check(sim.location_finances("station")["revenue"] == forecast["revenue"], "vendite effettive coerenti")
		actual.append(forecast["sales"])
	_check(actual[0] < actual[1] and actual[1] == actual[2], "vendite sensibili al prestigio e deterministiche")


func _test_market() -> void:
	print("-- Mercato: aggregazione, nebbia, cassa, scadenza --")
	var game := _game()
	_open(game, "station", "coffee")
	var original := game._build_snapshot()
	var raw := game.location_product_demands("gym")
	var board := game.city_demand_board()
	_check(not board["locations"]["gym"]["known"] and board["locations"]["gym"]["demands"].is_empty(),
			"nebbia nei luoghi non conosciuti, non nelle stime core")
	_check(board["hidden_count"] == game.locations.size() - 1 and raw["water"]["sales"] > 0, "conteggio nascosti")
	_check(board["products"]["coffee"]["covered"] == game.location_product_demands("station")["coffee"]["sales"],
			"copertura per prodotto")
	var hidden_water := 0
	for loc in game.locations:
		if not game.has_market_intel(loc["id"]) and game.location_product_demands(loc["id"])["water"]["sales"] > 0:
			hidden_water += 1
	_check(board["products"]["water"]["hidden_locations"] == hidden_water, "conteggio nascosti per prodotto")
	var changes := [0]
	game.changed.connect(func() -> void: changes[0] += 1)
	_check(game.market_intel_cost("station") == 0.0 and not game.buy_market_intel("station")
			and not game.buy_market_intel("unknown") and original == game._build_snapshot(), "rifiuti atomici")
	game.cash = 39.0
	var poor := game._build_snapshot()
	_check(not game.buy_market_intel("gym") and poor == game._build_snapshot(), "fondi insufficienti: no-op")
	game.cash = GameData.STARTING_CASH
	_check(game.market_intel_cost("gym") == GameData.MARKET_SURVEY_COST and game.buy_market_intel("gym"), "acquisto")
	_check(changes[0] == 1, "solo l'acquisto valido notifica il cambiamento")
	_check(game.cash == GameData.STARTING_CASH - GameData.MARKET_SURVEY_COST
			and game.accounting_summary()["market_survey"] == GameData.MARKET_SURVEY_COST
			and game.accounting_summary()["result"] == -GameData.MARKET_SURVEY_COST, "cassa e contabilità")
	_check(game.city_demand_board()["locations"]["gym"]["demands"] == raw, "sondaggio rivela le stime senza cambiarle")
	var expiry: int = game.market_intel["gym"]
	_check(expiry == game.day + GameData.MARKET_INTEL_DAYS and game.has_market_intel("gym", expiry)
			and not game.has_market_intel("gym", expiry + 1), "scadenza inclusiva")
	game.day = expiry
	game.advance_day()
	_check(not game.market_intel.has("gym") and not game.has_market_intel("gym"), "pulizia dopo scadenza")
	game.reputation = GameData.MARKET_INTEL_REP_FREE
	_check(game.has_market_intel("gym") and game.market_intel_cost("gym") == 0.0
			and not game.has_market_intel("unknown"), "visibilità gratuita dalla soglia")
	board = game.city_demand_board()
	var potential := 0
	var covered := 0
	for pid in board["products"]:
		var aggregate: Dictionary = board["products"][pid]
		var p := 0
		var c := 0
		for loc in game.locations:
			var demand: Dictionary = game.location_product_demands(loc["id"])[pid]
			p += int(demand["sales"])
			if int(demand["machines"]) > 0:
				c += int(demand["sales"])
		_check(aggregate["potential"] == p and aggregate["covered"] == c and aggregate["uncovered"] == p-c
				and aggregate["hidden_locations"] == 0, "aggregazione prodotto " + str(pid))
		potential += p
		covered += c
	_check(board["potential"] == potential and board["covered"] == covered
			and board["uncovered"] == potential-covered and board["hidden_count"] == 0, "totali della città")


func _test_save() -> void:
	print("-- Compatibilità snapshot, validazione e reset --")
	var game := _game()
	_open(game, "station", "coffee")
	game.advance_day()
	_check(game.buy_market_intel("gym"), "indagine fixture")
	var snapshot := game._build_snapshot()
	_check(SaveSystem.write_snapshot(snapshot) == OK, "scrittura snapshot")
	var loaded := _game()
	_check(loaded.load_saved_game() == OK, "lettura snapshot")
	_check(loaded.location_prestige("station") == game.location_prestige("station")
			and loaded.market_intel == game.market_intel and loaded.has_market_intel("gym")
			and loaded.accounting_summary()["market_survey"] == GameData.MARKET_SURVEY_COST, "round-trip")
	var legacy := snapshot.duplicate(true)
	legacy.erase("market_intel")
	legacy["contabilita"].erase("market_survey")
	for loc in legacy["locations"]:
		loc.erase("prestige")
	_check(SaveSystem.validate_snapshot(legacy) == OK, "campi opzionali")
	loaded._apply_loaded_snapshot(legacy)
	_check(loaded.location_prestige("station")["score"] == 50.0 and loaded.market_intel.is_empty()
			and loaded.accounting_summary()["market_survey"] == 0.0, "default legacy")
	var corrupt := snapshot.duplicate(true)
	for score in [-0.01, 100.01, true, null, "50", NAN, INF]:
		corrupt["locations"][0]["prestige"] = score
		_check(SaveSystem.validate_snapshot(corrupt) == ERR_FILE_CORRUPT, "prestigio non valido: " + str(score))
	corrupt = snapshot.duplicate(true)
	for intel in [null, [], {"unknown": 5}, {"gym": 0}, {"gym": 1.5}, {"gym": "5"}, {"gym": INF}]:
		corrupt["market_intel"] = intel
		_check(SaveSystem.validate_snapshot(corrupt) == ERR_FILE_CORRUPT, "indagine non valida: " + str(intel))
	_check(game.start_new_game(12345) == OK and game.location_prestige("station")["score"] == 50.0
			and game.market_intel.is_empty(), "reset nuova partita")


func _test_balance_and_briefing() -> void:
	print("-- Bilancio e gazzetta dallo storico --")
	var game := _game()
	_check(not game.daily_briefing()["available"], "gazzetta non disponibile al giorno 1")
	_check(game.buy_hq("hq_centro"), "sede fixture")
	_open(game, "station", "coffee")
	_open(game, "gym", "water", 0)
	game.advance_day()
	var second_day_revenue := float(game.location_finances("station")["revenue"])
	# Il carburante registrato sul conto sede resta una spesa variabile.
	game._finance_record("@sede")["stock_cost"] = 2.75
	game.restock("gym")
	game._location("gym")["machine"]["broken"] = true
	game.repair("gym")
	game.advance_day()
	var briefing := game.daily_briefing()
	var weekly := game.weekly_balance()
	var rows: Array = weekly["days"]
	_check(rows.size() == 7 and rows[0]["day"] == -3 and rows[0]["net"] == 0.0
			and rows[6]["day"] == 3, "finestra esatta inclusiva e giorni vuoti")
	_check(briefing["available"] and briefing["day"] == 2 and briefing["revenue"] == second_day_revenue
			and briefing["best"]["loc_id"] == "station" and briefing["weakest"]["loc_id"] == "gym", "gazzetta, giorno e clienti")
	for key in ["revenue", "stock_cost", "rent", "maintenance", "hq_cost", "net"]:
		var sum := 0.0
		for row in rows:
			sum += float(row[key])
		_check(is_equal_approx(sum, weekly[key]) and briefing[key] == rows[5][key], "coerenza voce: " + key)
	_check(briefing["hq_cost"] == game.hq_daily_cost() and weekly["hq_cost"] == game.hq_cost_7d()
			and briefing["maintenance"] == GameData.REPAIR_COST and briefing["stock_cost"] > 2.75, "separazione spese sede")
	for key in ["revenue", "stock_cost", "rent", "maintenance"]:
		var expected := 0.0
		for id in ["station", "gym", "@sede"]:
			expected += game.location_finances(id)[key]
		if key == "maintenance":
			expected -= game.hq_cost_7d()
		_check(is_equal_approx(expected, weekly[key]), "coerenza con location_finances: " + key)
	_check(weekly["fixed"] == weekly["rent"] + weekly["hq_cost"]
			and weekly["variable"] == weekly["stock_cost"] + weekly["maintenance"]
			and weekly["net"] == weekly["revenue"] - weekly["fixed"] - weekly["variable"], "classificazione spese e netto")


func _test_pending() -> void:
	print("-- Pendenti e consigli --")
	var game := _game()
	game.day = 10
	_open(game, "station", "coffee")
	_open(game, "gym", "water", 0)
	_open(game, "office", "coffee")
	_open(game, "factory", "coffee")
	game._location("station")["concessione"]["scaduta"] = true
	game._location("station")["machine"]["broken"] = true
	game._location("gym")["machine"]["broken"] = true
	game._location("office")["concessione"]["scade_al"] = 13
	game.set_price("factory", 3.0)
	_fixture_warehouse(game, 1, false)
	var snapshot := game._build_snapshot()
	var pending := game.pending_decisions()
	_check(pending.size() == 5 and pending[0]["kind"] == "expired" and pending[1]["kind"] == "broken"
			and pending[2]["kind"] == "expiring" and pending[3]["kind"] == "warehouse" and pending[4]["kind"] == "hq_no_team", "priorità, scadenze e deduplica")
	var advice := game.price_advice("factory")
	_check(advice["too_high"] and advice["ratio"] == 1.5 and not advice["text"].is_empty()
			and not game.price_advice("unknown")["too_high"]
			and not game.price_advice("office")["too_high"], "consiglio prezzo")
	_check(game.daily_briefing()["notes"].has(advice["text"]) and game.pending_decisions() == pending
			and game._build_snapshot() == snapshot, "note deterministiche, letture senza effetti")


# Prepara le scorte di magazzino senza alterare la cassa del test.
func _fixture_warehouse(game, count: int, add := false) -> void:
	if not GameData.is_expanded_world(game.world_version):
		return  # Il mondo storico compra il distributore in cassa.
	var site: Dictionary = game.hq_sites.get_or_add("hq_centro", game._new_hq(1))
	if add:
		count += int(site["machines"])
	if count > 2 * int(site["level"]):
		site["level"] = ceili(count / 2.0)
	site["machines"] = count
