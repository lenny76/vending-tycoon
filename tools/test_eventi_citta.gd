extends SceneTree

const State = preload("res://src/core/GameState.gd")
const TEST_SEED := 347
var _failures := 0
var _games: Array[State] = []


func _init() -> void:
	print("=== Test eventi della città e cicli economici ===")
	_test_calendar()
	_test_demand()
	_test_inflation()
	_test_blackout_and_strike()
	_test_inspection()
	for game in _games:
		game.free()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, label: String) -> void:
	print("  %s %s" % ["OK" if ok else "FAIL", label])
	if not ok:
		_failures += 1


func _game(on_day := 1, seed_value := TEST_SEED) -> State:
	var game := State.new()
	game._reset_state()
	game.seed = seed_value
	game.day = on_day
	_games.append(game)
	return game


func _date(game: State, event_id: String, cycle_id: String) -> int:
	for date in range(2, 1501):
		if GameData.city_event_id(game.seed, date) == event_id \
				and GameData.economic_cycle_id(game.seed, date) == cycle_id:
			return date
	_check(false, "data trovata per evento '%s' e ciclo '%s'" % [event_id, cycle_id])
	return 2


func _machine(game: State, id: String, product: String, stock: int, broken := false) -> Dictionary:
	var loc := game._location(id)
	loc["unlocked"] = true
	loc["concessione"].merge({"attiva": true, "scaduta": false,
		"scade_al": game.day + 40, "canone": 0.0}, true)
	var machine := {"product_id": product, "stock": stock, "broken": broken,
		"price": GameData.product_by_id(product)["price"], "condition": 100.0}
	loc["machines"].append(machine)
	game._sync_machine_alias(loc)
	return machine


func _contains(rows: Array, id: String, kind: String) -> Dictionary:
	for row in rows:
		if row["id"] == id and row["kind"] == kind:
			return row
	return {}


func _test_calendar() -> void:
	var a := _game()
	var b := _game(80)
	b.cash = 2.0
	b.reputation = 99.0
	var other := _game(1, TEST_SEED + 1)
	var same := true
	var different := false
	var aligned := true
	var dates: Dictionary = {}
	var event_days := 0
	for date in range(1, 1501):
		var rows := a.active_events(date)
		var mods := a.event_modifiers(date)
		same = same and rows == b.active_events(date) and mods == b.event_modifiers(date)
		different = different or rows != other.active_events(date)
		for row in rows:
			dates[row["id"]] = true
			if row["kind"] == "event":
				event_days += 1
		var has_rain := not _contains(rows, "rain", "event").is_empty()
		aligned = aligned and (has_rain == (absi(hash("%d:%d" % [a.seed, date])) % 4 == 0))
	_check(same and different, "calendario/modificatori dipendono solo da seme e giorno")
	_check(aligned, "pioggia allineata al meteo storico")
	_check(event_days >= 420 and event_days <= 615, "eventi non quotidiani (%d/1500)" % event_days)
	_check(dates.size() == 10, "trovati tutti i sette eventi e i tre cicli")
	for id in ["boom", "crisis", "inflation"]:
		var date := _date(a, "", id)
		var start := date - posmod(date - 1, GameData.CYCLE_DAYS)
		a.day = start - 1
		var announcement := _contains(a.upcoming_events(), id, "cycle")
		var active := _contains(a.active_events(start), id, "cycle")
		var last := _contains(a.active_events(start + 6), id, "cycle")
		_check(announcement.get("starts_day", -1) == start and a.upcoming_events() == a.upcoming_events(start)
				and active.get("days_left", 0) == 7 and last.get("days_left", 0) == 1
				and _contains(a.upcoming_events(start + 1), id, "cycle").is_empty()
				and _contains(a.active_events(start + 7), id, "cycle").is_empty(),
				"%s: annuncio, sette giorni inclusivi, nessun prolungamento" % id)
	_check(a.event_modifiers(_date(a, "", "boom"))["traffic_mult"] == 1.10
			and a.event_modifiers(_date(a, "", "crisis"))["traffic_mult"] == 0.90,
			"boom e crisi agiscono sul traffico")
	var both := _date(a, "rain", "crisis")
	_check(a.active_events(both).size() == 2 and is_equal_approx(a.event_modifiers(both)["traffic_mult"], 0.85 * 0.90),
			"evento e ciclo coesistono e si moltiplicano")
	var path := OS.get_user_data_dir().path_join("vt_test_eventi_%d.json" % Time.get_ticks_usec())
	var original := SaveSystem.save_path
	SaveSystem.save_path = path
	b.cash = GameData.STARTING_CASH
	var snap := b._build_snapshot()
	_check(SaveSystem.write_snapshot(snap) == OK and a.load_saved_game() == OK
			and a.day == b.day and a.active_events() == b.active_events()
			and a.event_modifiers() == b.event_modifiers(), "round-trip: bastano seme e giorno già salvati")
	_check(a.start_new_game(other.seed) == OK and a.day == 1 and a.active_events() == other.active_events(),
			"nuova partita: calendario del nuovo seme, nessun evento residuo")
	SaveSystem.save_path = original
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)


func _test_demand() -> void:
	var game := _game()
	var neutral := _date(game, "", "")
	var heat := _date(game, "heatwave", "")
	var rain := _date(game, "rain", "")
	var concert := _date(game, "stadium_concert", "")
	var exams := _date(game, "university_exams", "")
	var base := game.location_product_demands("office", neutral)
	var hot := game.location_product_demands("office", heat)
	_check(is_equal_approx(hot["water"]["interested"], base["water"]["interested"] * 1.25)
			and is_equal_approx(hot["coffee"]["interested"], base["coffee"]["interested"] * 0.90),
			"calore: acqua +25%, caffè -10% in domanda")
	var office := game._location("office")
	_check(RoutePlanner._estimate_demand(office, "water", 1.0, game.event_modifiers(neutral)) == 2
			and RoutePlanner._estimate_demand(office, "water", 1.0, game.event_modifiers(heat)) == 3,
			"laboratorio consegne: ritmo medio con domanda prodotto del giorno previsto")
	var wet := game.location_product_demands("office", rain)
	_check(game.traffic_for_day("office", rain) == roundi(85 * 0.85)
			and is_equal_approx(wet["coffee"]["interested"],
				base["coffee"]["interested"] * float(roundi(85 * 0.85)) / 85.0 * 1.20),
			"pioggia: meno passanti ma bonus domanda caffè")
	var wd := posmod(concert - 1, 7)
	var stadium := GameData.location_def("stadium")
	_check(game.traffic_for_day("stadium", concert) == roundi(73 * float(stadium["ritmo"][maxi(0, wd - 4)]) * 2.0)
			and game.traffic_for_day("office", concert) == 85, "concerto: raddoppia solo lo Stadio")
	_check(game.traffic_for_day("office", exams) == 136 and game.traffic_for_day("station", exams) == 120
			and game.event_modifiers(exams)["loc_traffic_mult"] == {"university": 1.6, "office": 1.6, "coworking": 1.6},
			"esami: traffico circoscritto alle tre locazioni")
	game.day = heat - 1
	var water := _machine(game, "office", "water", GameData.MACHINE_CAPACITY)
	var coffee := _machine(game, "office", "coffee", GameData.MACHINE_CAPACITY)
	_check(_contains(game.upcoming_events(), "heatwave", "event").get("starts_day", -1) == heat,
			"annuncio evento di domani")
	var demands := game.location_product_demands("office", game.day + 1)
	var estimate := game.forecast_next_day()
	coffee["price"] = 3.0
	var advice := game.price_advice("office", 1)
	var at_price := roundi(float(demands["coffee"]["interested"]) * pow(2.0 / 3.0, GameData.ELASTICITY))
	_check(advice["too_high"] and str(advice["text"]).contains("%d/%d" % [at_price, demands["coffee"]["sales"]]),
			"consiglio prezzo: confronta i volumi di domani")
	coffee["price"] = 2.0
	_check(demands == game.location_product_demands("office")
			and demands["water"]["sales"] == hot["water"]["sales"]
			and demands["coffee"]["sales"] == hot["coffee"]["sales"]
			and game.city_demand_board()["locations"]["office"]["demands"] == demands,
			"domanda prodotti e quadro città anticipano l'ondata di domani")
	game.advance_day()
	_check(GameData.MACHINE_CAPACITY - int(water["stock"]) == demands["water"]["sales"]
			and GameData.MACHINE_CAPACITY - int(coffee["stock"]) == demands["coffee"]["sales"]
			and is_equal_approx(estimate["income"], game.location_finances("office")["revenue"]),
			"previsioni di domani uguali a vendite/incassi multi-distributore effettivi")


func _test_inflation() -> void:
	var game := _game()
	var neutral := _date(game, "", "")
	var inflation := _date(game, "", "inflation")
	game.day = inflation
	var m := _machine(game, "office", "water", 0)
	var base := game.forecast_for_product("office", "water", neutral)
	var forecast := game.forecast_for_product("office", "water", inflation)
	_check(is_equal_approx(forecast["interested"], base["interested"] * 0.93),
			"inflazione: meno domanda a prezzo invariato")
	var original := game.cash
	game.restock("office")
	_check(is_equal_approx(original - game.cash, 23.0)
			and is_equal_approx(game.location_finances("office")["stock_cost"], 23.0),
			"inflazione: +15% sul rifornimento manuale e sulla contabilità")
	m["stock"] = 0
	game.cash = 21.0
	var stalled := game.stall_indicator()
	game.restock("office")
	_check(stalled["stuck"] and stalled["needed"] == 23.0 and game.cash == 21.0
			and not game.is_bankrupt() and m["stock"] == 0, "stallo: costo inflazionato e nessun acquisto in perdita")
	var delivery := _game(inflation - 1)
	_machine(delivery, "office", "water", 0)
	delivery.hq_site_id = "hq_centro"
	delivery.hq_vehicles = 1
	delivery.hq_staff = 1
	var plan := delivery.delivery_capacity(inflation)
	_check(plan["cost"] == 23.0 and delivery.forecast_next_day()["deliveries"] == 23.0,
			"inflazione: preventivo scorte automatiche di domani +15%")
	delivery.advance_day()
	_check(delivery.last_delivery_report["cost"] == plan["cost"]
			and delivery.accounting_summary()["stock_cost"] == plan["cost"],
			"inflazione: preventivo uguale al costo effettivo del giro")


func _test_blackout_and_strike() -> void:
	var game := _game()
	var blackout := _date(game, "blackout", "")
	var normal := _date(game, "", "")
	_check(game.traffic_for_day("station", blackout) == 102
			and is_equal_approx(game.breakdown_risk(25.0, blackout), game.breakdown_risk(25.0, normal) * 1.5)
			and is_zero_approx(game.breakdown_risk(60.0, blackout)), "blackout: traffico -15%, rischio ×1,5, macchine sane esenti")
	var roll_diff := false
	for slot in range(100):
		var id := "test#%d" % slot
		var rng := RandomNumberGenerator.new()
		rng.seed = (blackout * 7919 + absi(id.hash())) % 2147483647
		var draw := rng.randf()
		if draw >= 0.15 and draw < 0.225:
			roll_diff = game._breakdown_roll(id, 25.0, blackout)
			break
	_check(roll_diff, "blackout: il sorteggio usa la soglia ampliata")
	var strike := _date(game, "van_strike", "")
	game.day = strike - 1
	game.hq_site_id = "hq_centro"
	game.hq_vehicles = 1
	game.hq_staff = 1
	var m := _machine(game, "office", "water", 0)
	var plan := game.delivery_capacity(strike)
	_check(game.delivery_capacity(normal)["teams"] == 1 and plan["teams"] == 0
			and plan["max_stops"] == 0 and plan["max_units"] == 0 and plan["cost"] == 0.0,
			"sciopero: ultima squadra cancellata, nessuna capacità negativa")
	game.advance_day()
	_check(game.last_delivery_report["stops"].is_empty() and game.last_delivery_report["missed"].size() == 1
			and m["stock"] == 0, "sciopero: consuntivo automatico senza consegne")
	game.restock("office")
	_check(m["stock"] == GameData.MACHINE_CAPACITY, "sciopero: acquisto manuale ancora disponibile")


func _test_inspection() -> void:
	var probe := _game()
	var date := _date(probe, "health_inspection", "")
	for money in [50.0, 25.0, 24.0, 0.0]:
		var game := _game(date - 1)
		_machine(game, "office", "water", 0, true)
		_machine(game, "office", "coffee", 0, true)
		game.cash = money
		var expected := floorf(money / 25.0) * 25.0
		_check(game.forecast_next_day()["fines"] == 50.0, "previsione: due guasti noti in controllo igienico")
		game.advance_day()
		_check(game.cash == money - expected and game.cash >= 0.0
				and game.is_bankrupt() == (game.cash == 0.0)
				and game.location_finances("office")["maintenance"] == expected
				and game.accounting_summary()["result"] == -expected,
				"igiene: €%.0f iniziali, €%.0f di multe, cassa e contabilità coerenti" % [money, expected])
	var healthy := _game(date - 1)
	_machine(healthy, "office", "water", 0)
	healthy.advance_day()
	_check(healthy.cash == GameData.STARTING_CASH and healthy.accounting_summary()["maintenance"] == 0.0
			and healthy.log_lines.has("Controllo igienico superato: nessun distributore guasto."),
			"igiene: nessuna macchina guasta, controllo superato senza addebiti")
