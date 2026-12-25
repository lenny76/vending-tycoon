extends SceneTree

const State = preload("res://src/core/GameState.gd")
const TEST_SEED := 347
const SURPRISE_HORIZON := 10000
const SURPRISE_SEARCH := 30000
var _failures := 0
var _games: Array[State] = []


func _init() -> void:
	print("=== Test eventi della città e cicli economici ===")
	_test_calendar()
	_test_demand()
	_test_inflation()
	_test_blackout_and_strike()
	_test_inspection()
	_test_surprise_calendar()
	_test_surprise_traffic()
	_test_surprise_machines()
	_test_surprise_cash_and_reputation()
	_test_surprise_tiers()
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
				and GameData.economic_cycle_id(game.seed, date) == cycle_id \
				and GameData.surprise_id(game.seed, date).is_empty():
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
		# Il calendario annunciabile resta visibile a prescindere dal giorno corrente.
		var rows := _scheduled_rows(a.active_events(date))
		var mods := a.event_modifiers(date)
		same = same and rows == _scheduled_rows(b.active_events(date)) and mods == b.event_modifiers(date)
		different = different or rows != _scheduled_rows(other.active_events(date))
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
	delivery.hq_sites.get_or_add("hq_centro", delivery._new_hq(1))
	delivery.hq_sites["hq_centro"]["vehicles"] = 1
	delivery.hq_sites["hq_centro"]["staff"] = 1
	var plan := delivery.delivery_capacity(inflation)
	_check(plan["stock_cost"] == 23.0 and delivery.forecast_next_day()["deliveries"] == plan["cost"]
			and delivery.forecast_next_day()["transport"] == plan["transport_cost"],
			"inflazione: preventivo scorte automatiche di domani +15%")
	delivery.advance_day()
	_check(delivery.last_delivery_report["cost"] == plan["cost"]
			and delivery.accounting_summary()["stock_cost"] == plan["stock_cost"]
			and delivery.accounting_summary()["logistics"] == plan["transport_cost"],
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
	game.hq_sites.get_or_add("hq_centro", game._new_hq(1))
	game.hq_sites["hq_centro"]["vehicles"] = 1
	game.hq_sites["hq_centro"]["staff"] = 1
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


func _surprise_rows(rows: Array) -> Array:
	return rows.filter(func(row: Dictionary) -> bool: return row["kind"] == "surprise")


func _scheduled_rows(rows: Array) -> Array:
	return rows.filter(func(row: Dictionary) -> bool: return row["kind"] != "surprise")


func _test_surprise_calendar() -> void:
	var a := _game()
	var twin := _game()
	var other := _game(1, TEST_SEED + 1)
	var seen := {}
	var hits := 0
	var lucky := 0
	var differences := 0
	var stable := true
	var secret := true
	var together := false
	var last_hit := -1000
	var min_gap := 1000000
	var per_block := {}
	var max_per_block := 0
	var tier_counts := {1: 0, 2: 0, 3: 0}
	for date in range(2, 2 + SURPRISE_HORIZON):
		a.day = date - 1
		twin.day = date + 1  # stessa data consultata anche dal futuro
		other.day = date
		secret = secret and _surprise_rows(a.active_events(date)).is_empty() \
				and _surprise_rows(a.upcoming_events()).is_empty() \
				and a.event_modifiers(date, true) == a.event_modifiers(date)
		a.day = date
		var active := a.active_events()
		var rows := _surprise_rows(active)
		stable = stable and rows.size() <= 1 and rows == _surprise_rows(twin.active_events(date)) \
				and rows.is_empty() == GameData.surprise_id(a.seed, date).is_empty()
		secret = secret and _surprise_rows(a.upcoming_events(date)).is_empty()
		if rows != _surprise_rows(other.active_events()):
			differences += 1
		if not rows.is_empty():
			min_gap = mini(min_gap, date - last_hit)
			last_hit = date
			@warning_ignore("integer_division")
			var block := (date - 2) / GameData.SURPRISE_BLOCK_DAYS
			per_block[block] = int(per_block.get(block, 0)) + 1
			max_per_block = maxi(max_per_block, int(per_block[block]))
		for row in rows:
			seen[row["id"]] = true
			hits += 1
			lucky += int(row["lucky"])
			together = together or active.size() == 3
			var tier := int(row.get("tier", 0))
			var tier_name := String(row.get("tier_name", ""))
			var base_name := String(GameData.SURPRISES[row["id"]]["name"])
			tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
			var name_ok: bool = String(row["name"]) == base_name if tier == 1 \
					else String(row["name"]) == "%s (%s)" % [base_name, tier_name]
			stable = stable and row["lucky"] is bool and row["days_left"] == 1 \
					and tier >= 1 and tier <= 3 and tier == GameData.surprise_tier(a.seed, date) \
					and tier_name == GameData.surprise_tier_name(tier) and name_ok \
					and not row["name"].is_empty() and not row["description"].is_empty() \
					and not row["effects"].is_empty()
	_check(stable and differences > 100, "imprevisti: al massimo uno, determinismo e calendari diversi per seme")
	# Ancora più rari: ~1% dei giorni (≈1 ogni 100) e mai ravvicinati.
	var rate := float(hits) / float(SURPRISE_HORIZON)
	_check(hits >= 60 and hits <= 150 and lucky >= hits * 0.40 and lucky <= hits * 0.60,
			"imprevisti: molto rari ~1%% dei giorni (%d/%d, %.2f%%), circa metà fortunati (%d/%d)" \
			% [hits, SURPRISE_HORIZON, rate * 100.0, lucky, hits])
	_check(min_gap >= GameData.SURPRISE_BLOCK_DAYS - GameData.SURPRISE_WINDOW_DAYS + 1 and max_per_block <= 1,
			"imprevisti: distanza minima %d giorni (≥ %d) e al massimo uno per blocco" \
			% [min_gap, GameData.SURPRISE_BLOCK_DAYS - GameData.SURPRISE_WINDOW_DAYS + 1])
	# Magnitudine legata alla rarità: Minore più frequente, Eccezionale rarissimo.
	_check(int(tier_counts[1]) > int(tier_counts[2]) and int(tier_counts[2]) > int(tier_counts[3]) \
			and int(tier_counts[3]) >= 1 and int(tier_counts[1]) >= hits * 0.42 \
			and int(tier_counts[3]) <= hits * 0.22,
			"imprevisti: magnitudine legata alla rarità — Minore %d, Maggiore %d, Eccezionale %d" \
			% [int(tier_counts[1]), int(tier_counts[2]), int(tier_counts[3])])
	_check(seen.size() == GameData.SURPRISES.size() and seen.size() == 9 and together,
			"imprevisti: tutti e nove raggiungibili, anche insieme a evento e ciclo")
	_check(secret, "nessuno spoiler nelle date future o in upcoming_events (anche con data esplicita)")


# Isola l'imprevisto dagli eventi/cicli e lo confronta con una simulazione
# identica, stessa data, il cui seme cambia solo il calendario non annunciato.
func _surprise_game(id: String, tier: int = 1) -> State:
	var game := _game()
	for date in range(2, 2 + SURPRISE_SEARCH):
		if GameData.surprise_id(game.seed, date) == id \
				and GameData.surprise_tier(game.seed, date) == tier \
				and GameData.city_event_id(game.seed, date).is_empty() \
				and GameData.economic_cycle_id(game.seed, date).is_empty():
			game.day = date - 1
			return game
	_check(false, "data neutra per l'imprevisto %s (livello %d)" % [id, tier])
	return game


func _surprise_free_seed(date: int) -> int:
	for seed_value in range(TEST_SEED + 1, TEST_SEED + 501):
		if GameData.surprise_id(seed_value, date).is_empty() \
				and GameData.city_event_id(seed_value, date).is_empty() \
				and GameData.economic_cycle_id(seed_value, date).is_empty():
			return seed_value
	_check(false, "seme neutro senza imprevisti per il giorno %d" % date)
	return TEST_SEED


func _test_surprise_traffic() -> void:
	# Testa il ramo mono-macchina e quello multi-macchina.
	for spec in [["viral_post", 1.50, false], ["roadworks", 0.75, true]]:
		var game := _surprise_game(spec[0])
		var date := game.day + 1
		var control := _game(game.day, _surprise_free_seed(date))
		# La meta della notizia deve restare identica prima e dopo l'installazione.
		var probe := _game(date, game.seed)
		var row := _contains(probe.active_events(), spec[0], "surprise")
		var ids: Array = row.get("loc_ids", [])
		_check(ids.size() == 1 and not GameData.location_def(str(ids[0]) if not ids.is_empty() else "").is_empty(),
				"%s: bersaglio reale" % spec[0])
		if ids.is_empty():
			continue
		var lid: String = ids[0]
		# Il bersaglio varia con la dimensione del catalogo. Il test core
		# esercita il planner su una strada con sede e bersaglio reali,
		# indipendentemente da dove il lotto sia collocato nella mappa.
		var layout := {
			"roads": [Rect2(0, 0, 24, 2)],
			"hq_sites": [{"id": "hq_centro", "rect": Rect2(0, 2, 6, 8)}],
			"districts": [{"id": lid, "rect": Rect2(12, 2, 12, 8)}],
		}
		for fixture in [game, control]:
			_machine(fixture, lid, "water", GameData.MACHINE_CAPACITY)
			if spec[2]:
				_machine(fixture, lid, "coffee", GameData.MACHINE_CAPACITY)
			fixture.set_price(lid, 3.0)
			fixture.hq_sites.get_or_add("hq_centro", fixture._new_hq(1))
		var plan := RoutePlanner.build_config(layout, game)
		var clients: Array = plan.get("clients", [])
		_check(not plan.has("error") and plan == RoutePlanner.build_config(layout, control)
				and clients.size() == 1 and clients[0]["id"] == lid
				and game.price_advice(lid)["too_high"] and game.price_advice(lid) == control.price_advice(lid),
				"%s: RoutePlanner e consiglio prezzo senza spoiler" % spec[0])
		for fixture in [game, control]:
			fixture.set_price(lid, 1.0)
		var forecast := game.forecast_next_day()
		var demands := game.location_product_demands(lid)
		var product := game.forecast_for_product(lid, "water")
		_check(forecast == control.forecast_next_day() and demands == control.location_product_demands(lid)
				and product == control.forecast_for_product(lid, "water")
				and game.city_demand_board() == control.city_demand_board()
				and game.event_modifiers(date, true) == control.event_modifiers(date),
				"%s: incassi, domanda, bacheca e modificatori di domani senza spoiler" % spec[0])
		var base_traffic := game.traffic_for_day(lid, date)
		var loc := game._location(lid)
		var new_traffic := probe._traffic_for(loc, date, probe.event_modifiers(date, true))
		# Data neutra e prestigio iniziale: il moltiplicatore precede l'arrotondamento.
		var rhythm: Array = loc["ritmo"]
		var rhythm_mult := 1.0 if rhythm.is_empty() else float(rhythm[maxi(0, posmod(date - 1, 7) - 4)])
		_check(new_traffic == roundi(float(loc["traffic"]) * rhythm_mult * float(spec[1]))
				and new_traffic != base_traffic and probe.event_modifiers(date, true)["loc_traffic_mult"] == {lid: spec[1]},
				"%s: traffico circoscritto alla meta (×%.2f)" % [spec[0], spec[1]])
		var expected := 0.0
		for pid in (["water", "coffee"] if spec[2] else ["water"]):
			var sales := mini(roundi(float(demands[pid]["interested"]) * new_traffic / base_traffic),
					GameData.MACHINE_DAILY_CAP)
			expected += sales * float(GameData.product_by_id(pid)["price"])
		game.advance_day()
		control.advance_day()
		_check(game.active_events() == probe.active_events() and _surprise_logged(game, row["name"])
				and game.location_finances(lid)["revenue"] == expected
				and control.location_finances(lid)["revenue"] == forecast["income"]
				and (expected > forecast["income"] if spec[1] > 1.0 else expected < forecast["income"])
				and _surprise_rows(game.active_events(date + 1)).is_empty(),
				"%s: vendite effettive modificate nel solo turno, previsione e log coerenti" % spec[0])


func _surprise_logged(game: State, name: String, detail := "") -> bool:
	var hits := 0
	for line in game.log_lines:
		if line.begins_with("Imprevisto: %s — " % name) and (detail.is_empty() or line.contains(detail)):
			hits += 1
	return hits == 1


func _test_surprise_machines() -> void:
	var cap := GameData.MACHINE_CAPACITY
	for item in [["supplier_gift", 0, 20], ["supplier_gift", cap - 4, cap], ["supplier_gift", cap, cap],
			["spoilage", 31, 11], ["spoilage", 8, 0], ["spoilage", 0, 0]]:
		var game := _surprise_game(item[0])
		# I guasti preesistenti isolano lo stock dalle vendite.
		var main := _machine(game, "office", "coffee", item[1], true)
		var other := _machine(game, "office", "water", cap if item[0] == "supplier_gift" else 0, true)
		var other_stock: int = other["stock"]
		game.advance_day()
		var definition: Dictionary = GameData.SURPRISES[item[0]]
		var detail := "nessun effetto" if item[0] == "spoilage" and item[1] == 0 else "%+d unità" % (item[2] - item[1])
		_check(main["stock"] == item[2] and other["stock"] == other_stock \
				and game.accounting_summary()["stock_cost"] == 0.0 and _surprise_logged(game, definition["name"], detail),
				"%s: stock %d → %d, preferenza, capienza e log" % [item[0], item[1], item[2]])
	var gift := _surprise_game("supplier_gift")
	_machine(gift, "office", "water", 0)
	gift.advance_day()
	_check(gift.location_finances("office")["revenue"] > 0.0, "omaggio disponibile prima delle vendite")
	var spoilage := _surprise_game("spoilage")
	_machine(spoilage, "office", "coffee", 8)
	var forecast := spoilage.forecast_next_day()
	spoilage.advance_day()
	_check(forecast["income"] > 0.0 and spoilage.location_finances("office")["revenue"] == 0.0,
			"scorte deteriorate sottratte prima delle vendite")
	var vandalism := _surprise_game("vandalism")
	var broken := _machine(vandalism, "office", "water", 20, true)
	var eligible := _machine(vandalism, "office", "coffee", 20)
	vandalism.advance_day()
	_check(broken["broken"] and eligible["broken"] and eligible["stock"] == 20
			and vandalism.location_finances("office")["revenue"] == 0.0
			and _surprise_logged(vandalism, "Atto vandalico", "distributore 2: guasto"),
			"vandalismo: salta i guasti, colpisce prima delle vendite")
	var no_target := _surprise_game("vandalism")
	_machine(no_target, "office", "water", 10, true)
	no_target.advance_day()
	_check(_surprise_logged(no_target, "Atto vandalico", "nessun effetto"), "vandalismo senza bersaglio: log neutro")
	var first := _surprise_game("vandalism")
	var twin := _game(first.day, first.seed)
	for game in [first, twin]:
		_machine(game, "office", "water", 20)
		_machine(game, "office", "coffee", 20)
		game.advance_day()
	_check(first._location("office")["machines"] == twin._location("office")["machines"]
			and first.machine_at("office", 0)["broken"] != first.machine_at("office", 1)["broken"],
			"vandalismo: scelta ripetibile fra due macchine idonee, una sola colpita")


# Magnitudine legata alla rarità: più l'imprevisto è raro (Minore 60%,
# Maggiore 30%, Eccezionale 10%), più è grosso l'effetto.
func _test_surprise_tiers() -> void:
	print("-- Imprevisti: magnitudine legata alla rarità --")
	var t1 := GameData.surprise_effects("tax_refund", 1)
	var t2 := GameData.surprise_effects("tax_refund", 2)
	var t3 := GameData.surprise_effects("tax_refund", 3)
	_check(is_equal_approx(float(t1["cash_delta"]), 60.0) and is_equal_approx(float(t2["cash_delta"]), 96.0) \
			and is_equal_approx(float(t3["cash_delta"]), 144.0),
			"magnitudine: rimborso 60 → 96 → 144 €")
	_check(is_equal_approx(float(GameData.surprise_effects("cash_theft", 2)["cash_delta"]), -64.0) \
			and is_equal_approx(float(GameData.surprise_effects("cash_theft", 3)["cash_delta"]), -96.0),
			"magnitudine: furto -64 / -96 €")
	_check(int(GameData.surprise_effects("supplier_gift", 2)["stock_delta"]) == 32 \
			and int(GameData.surprise_effects("supplier_gift", 3)["stock_delta"]) == 48 \
			and int(GameData.surprise_effects("spoilage", 3)["stock_delta"]) == -48,
			"magnitudine: omaggio/scorte ±32 / ±48 unità")
	_check(is_equal_approx(float(GameData.surprise_effects("good_press", 2)["reputation_delta"]), 5.0) \
			and is_equal_approx(float(GameData.surprise_effects("bad_press", 3)["reputation_delta"]), -7.0),
			"magnitudine: reputazione ±5 / ±7")
	_check(is_equal_approx(float(GameData.surprise_effects("viral_post", 2)["traffic_mult"]), 1.80) \
			and is_equal_approx(float(GameData.surprise_effects("viral_post", 3)["traffic_mult"]), 2.20) \
			and is_equal_approx(float(GameData.surprise_effects("roadworks", 2)["traffic_mult"]), 0.60) \
			and is_equal_approx(float(GameData.surprise_effects("roadworks", 3)["traffic_mult"]), 0.40),
			"magnitudine: traffico ×1,8/×2,2 e ×0,6/×0,4")
	_check(int(GameData.surprise_effects("vandalism", 1)["break_count"]) == 1 \
			and int(GameData.surprise_effects("vandalism", 2)["break_count"]) == 2 \
			and int(GameData.surprise_effects("vandalism", 3)["break_count"]) == 3,
			"magnitudine: atto vandalico colpisce 1 / 2 / 3 distributori")
	var refund := _surprise_game("tax_refund", 2)
	var date := refund.day + 1
	var probe := _game(date, refund.seed)
	var row := _contains(probe.active_events(date), "tax_refund", "surprise")
	_check(int(row.get("tier", 0)) == 2 and String(row.get("tier_name", "")) == "Maggiore" \
			and String(row.get("name", "")).ends_with(" (Maggiore)") \
			and String(row.get("description", "")).contains("96"),
			"magnitudine: nome, livello e descrizione coerenti (Maggiore, €96)")
	refund.cash = GameData.STARTING_CASH
	refund.advance_day()
	_check(is_equal_approx(refund.cash, GameData.STARTING_CASH + 96.0) \
			and is_equal_approx(refund.accounting_summary()["resale"], 96.0),
			"magnitudine: rimborso Maggiore applica +96 €")
	var big := _surprise_game("vandalism", 3)
	var big_date := big.day + 1
	var big_probe := _game(big_date, big.seed)
	var big_row := _contains(big_probe.active_events(big_date), "vandalism", "surprise")
	for product in ["water", "coffee", "water"]:
		_machine(big, "office", product, 20)
	big.advance_day()
	var broken_count := 0
	for m in big._location("office")["machines"]:
		if bool(m["broken"]):
			broken_count += 1
	_check(int(big_row.get("tier", 0)) == 3 and String(big_row.get("description", "")).contains("3 distributori") \
			and broken_count == 3 and _surprise_logged(big, "Atto vandalico (Eccezionale)", "guasti"),
			"magnitudine: Atto vandalico Eccezionale danneggia 3 distributori")


func _test_surprise_cash_and_reputation() -> void:
	for spec in [["tax_refund", GameData.STARTING_CASH, 60.0], ["cash_theft", GameData.STARTING_CASH, -40.0],
			["cash_theft", 10.0, -10.0]]:
		var game := _surprise_game(spec[0])
		game.cash = spec[1]
		game.advance_day()
		var summary := game.accounting_summary()
		_check(game.cash == spec[1] + spec[2] and game.cash >= 0.0 and game.is_bankrupt() == (game.cash == 0.0)
				and summary["resale"] == maxf(0.0, spec[2]) and summary["other_expenses"] == maxf(0.0, -spec[2])
				and summary["income_total"] == summary["resale"] and summary["expenses_total"] == summary["other_expenses"]
				and summary["result"] == spec[2] and spec[1] + summary["result"] == summary["cash"],
				"%s: entrate, uscite e identità contabile con cassa iniziale %.2f" % [spec[0], spec[1]])
		var loaded := _game()
		var snap := game._build_snapshot()
		_check(SaveSystem.validate_snapshot(snap) == OK, "snapshot compatibile dopo %s" % spec[0])
		loaded._apply_loaded_snapshot(snap)
		loaded._session_active = false
		_check(loaded.active_events() == game.active_events() and loaded.accounting_summary() == summary,
				"%s ancora visibile al load, senza riapplicarlo" % spec[0])
		loaded.advance_day()
		_check(loaded.accounting_summary()["resale" if spec[2] > 0.0 else "other_expenses"]
				== absf(spec[2]), "%s applicato una sola volta" % spec[0])
	var legacy := _game()
	var legacy_snap := legacy._build_snapshot()
	legacy_snap["contabilita"].erase("other_expenses")
	_check(SaveSystem.validate_snapshot(legacy_snap) == OK, "salvataggio precedente senza other_expenses ancora valido")
	legacy._apply_loaded_snapshot(legacy_snap)
	_check(legacy.accounting_summary()["other_expenses"] == 0.0, "other_expenses assente ripristinato a zero")
	var refund := _surprise_game("tax_refund")
	refund.cash = 1.0
	refund.hq_sites.get_or_add("hq_centro", refund._new_hq(1))
	var hq_cost := refund.hq_daily_cost()
	refund.advance_day()
	_check(refund.cash == 61.0 - hq_cost and refund.accounting_summary()["hq_cost"] == hq_cost,
			"rimborso prima degli addebiti giornalieri")
	var theft := _surprise_game("cash_theft")
	theft.cash = 10.0
	_machine(theft, "office", "water", GameData.MACHINE_CAPACITY)
	theft.advance_day()
	_check(theft.cash == theft.location_finances("office")["revenue"] and theft.cash > 0.0
			and theft.accounting_summary()["other_expenses"] == 10.0,
			"furto limitato alla cassa iniziale, prima di incassi e addebiti")
	for spec in [["good_press", 50.0, 53.0], ["good_press", 99.0, 100.0],
			["bad_press", 50.0, 47.0], ["bad_press", 1.0, 0.0]]:
		var game := _surprise_game(spec[0])
		game.reputation = spec[1]
		game.advance_day()
		_check(game.reputation == spec[2], "%s: reputazione %.0f → %.0f" % [spec[0], spec[1], spec[2]])
