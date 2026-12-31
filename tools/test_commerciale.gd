extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del commerciale aziendale (core). Eseguire con:
#   godot --headless --path . --script res://tools/test_commerciale.gd
# Copre: sblocco persistente (sede operativa + 3 macchine attive in 2
# concessioni attive), assunzione/licenziamento senza fee ne' lock-in,
# stipendio 14 EUR/giorno contabilizzato, incarico unico con due candidate
# non attive e raggiungibili, stime non garantite con ipotesi dichiarate e
# pareggio derivabile, maturazione al giorno successivo, salvataggio legacy,
# autosave/rollback, sede rimossa/riaperta e indagine di mercato invariata.
# Copre inoltre: due opportunita' che rappresentano una decisione (migliore
# stima + alternativa a minore esborso iniziale o piu' vicina, fallback e
# parita' deterministiche), distinzione contratto/macchina e vincoli di cassa,
# base esplicita del canone pubblico, report legacy senza chiavi additive.
# Usa salvataggi isolati sotto tmp/ (ignorato) e li rimuove a fine test.
# ---------------------------------------------------------------------------

const State := preload("res://src/core/GameState.gd")
const Distance := preload("res://src/core/RoadDistance.gd")
const SITE := "hq_centro"

var _failures := 0
var _games: Array[State] = []
var _save_path := ""


func _init() -> void:
	print("=== Test commerciale aziendale ===")
	var tmp_dir := ProjectSettings.globalize_path("res://tmp")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	_save_path = tmp_dir.path_join("vt_test_commerciale_%d.json" % Time.get_ticks_usec())
	SaveSystem.save_path = _save_path
	_cleanup()
	_test_legacy_and_status()
	_test_sblocco_e_persistenza()
	_test_riparazione_manuale_sblocco()
	_test_assunzione_stipendio_licenziamento()
	_test_incarico_stime_e_partenza()
	_test_incarico_risoluzione_candidati()
	_test_candidati_rep_sufficiente()
	_test_incarico_maturazione_e_ripetibilita()
	_test_mercato_invariato()
	_test_sede_rimossa_riapertura_trasferimento()
	_test_licenziamento_annulla_incarico()
	_test_pareggio_non_derivabile()
	_test_salvataggio_roundtrip_e_validazione()
	_test_validazione_commerciale_negativa()
	_test_rollback_nuova_partita()
	_test_due_opportunita_decisione()
	_test_alternativa_contrasto_parita()
	_test_cassa_e_canone_pubblico()
	_test_legacy_rapporti_additivi()
	_test_due_candidati_selezione()
	for game in _games:
		game.free()
	_cleanup()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


func _cleanup() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_save_path + suffix):
			DirAccess.remove_absolute(_save_path + suffix)


func _game() -> State:
	var game := State.new()
	game._ready()
	game._reset_state()
	game.seed = 12345
	_games.append(game)
	return game


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.02


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  OK: ", label)
	else:
		_failures += 1
		print("  FAIL: ", label)


func _team(game: State, site_id := SITE) -> void:
	_check(game.buy_hq(site_id), "fixture: sede " + site_id)
	_check(game.manage_hq(site_id, "buy_van") and game.manage_hq(site_id, "hire"), "fixture: squadra operativa")


func _machine(game: State, loc_id: String, site_id := SITE) -> void:
	_check(game.manage_warehouse(site_id, "buy") and game.buy_machine(loc_id, site_id), "fixture: macchina a " + loc_id)


# Rete completa: sede operativa, due concessioni attive, 3 macchine attive.
func _rete_completa(game: State) -> void:
	game.cash = 6000.0
	_team(game)
	game.submit_bid("station", game.rival_bid("station"))
	game.sign_agreement("gym")
	_machine(game, "station")
	_machine(game, "station")
	_machine(game, "gym")


func _test_legacy_and_status() -> void:
	print("-- Legacy: snapshot senza commerciale e stato di partenza --")
	var g := _game()
	var status: Dictionary = g.commerciale_status()
	_check(not bool(status["unlocked"]) and not bool(status["hired"]) and float(status["daily_salary"]) == 0.0
			and float(status["salary"]) == 14.0 and float(status["fee"]) == 0.0
			and bool(status["requirements"]["met"]) == false and not bool(status["can_hire"])
			and (status["active_assignment"] as Dictionary).is_empty()
			and (status["report"] as Dictionary).is_empty()
			and not status.has("assignment") and not status.has("last_report"),
			"status iniziale documentato e bloccato (senza alias)")
	_check(not g.assumi_commerciale() and not g.avvia_incarico_commerciale(SITE)
			and not g.licenzia_commerciale(), "azioni rifiutate senza sblocco/assunzione")
	var snapshot: Dictionary = g._build_snapshot()
	_check(snapshot.has("commerciale") and SaveSystem.validate_snapshot(snapshot) == OK, "snapshot nuovo valido")
	var legacy: Dictionary = snapshot.duplicate(true)
	legacy.erase("commerciale")
	_check(SaveSystem.validate_snapshot(legacy) == OK, "snapshot legacy senza commerciale valido")
	_check(SaveSystem.write_snapshot(legacy) == OK, "scrittura legacy")
	var loaded := _game()
	_check(loaded.load_saved_game() == OK, "caricamento legacy OK")
	var loaded_status: Dictionary = loaded.commerciale_status()
	_check(not bool(loaded_status["unlocked"]) and not bool(loaded_status["hired"])
			and (loaded_status["active_assignment"] as Dictionary).is_empty()
			and (loaded_status["report"] as Dictionary).is_empty(), "legacy: commerciale bloccato di default")
	# Purezza dello stato: due letture non mutano lo snapshot.
	var before: Dictionary = loaded._build_snapshot()
	var first: Dictionary = loaded.commerciale_status()
	var second: Dictionary = loaded.commerciale_status()
	_check(first == second and loaded._build_snapshot() == before, "commerciale_status puro e deterministico")


func _test_sblocco_e_persistenza() -> void:
	print("-- Sblocco: sede operativa + 3 macchine attive in 2 concessioni --")
	# Requisito mancante: sede senza squadra operativa.
	var a := _game()
	a.cash = 6000.0
	_check(a.buy_hq(SITE), "sede acquistata senza squadra")
	a.submit_bid("station", a.rival_bid("station"))
	a.sign_agreement("gym")
	_machine(a, "station")
	_machine(a, "station")
	_machine(a, "gym")
	var sa: Dictionary = a.commerciale_status()
	_check(not bool(sa["eligible"]) and not bool(sa["unlocked"]) and not bool(sa["can_hire"])
			and int(sa["requirements"]["operational_hq_count"]) == 0
			and int(sa["requirements"]["active_machines"]) == 3
			and int(sa["requirements"]["active_concessions"]) == 2, "sede non operativa: bloccato")
	_check(not a.assumi_commerciale(), "assunzione rifiutata senza sede operativa")
	_check(a.manage_hq(SITE, "buy_van") and a.manage_hq(SITE, "hire"), "squadra aggiunta")
	_check(bool(a.commerciale_status()["unlocked"]) and bool(a.commerciale_status()["can_hire"]),
			"con squadra operativa scatta lo sblocco")

	# Meno di 3 macchine attive.
	var b := _game()
	b.cash = 6000.0
	_team(b)
	b.submit_bid("station", b.rival_bid("station"))
	b.sign_agreement("gym")
	_machine(b, "station")
	_machine(b, "gym")
	var sb: Dictionary = b.commerciale_status()
	_check(not bool(sb["eligible"]) and int(sb["requirements"]["active_machines"]) == 2, "2 macchine: bloccato")
	_machine(b, "station")
	_check(bool(b.commerciale_status()["unlocked"]) and bool(b.commerciale_status()["eligible"]),
			"terza macchina attiva: sblocco")

	# 3 macchine ma in una sola concessione.
	var c := _game()
	c.cash = 6000.0
	_team(c)
	c.sign_agreement("office")
	_machine(c, "office")
	_machine(c, "office")
	_machine(c, "office")
	var sc: Dictionary = c.commerciale_status()
	_check(not bool(sc["eligible"]) and int(sc["requirements"]["active_machines"]) == 3
			and int(sc["requirements"]["active_concessions"]) == 1, "una sola concessione: bloccato")
	# Regressione: una seconda concessione attiva ma VUOTA non deve sbloccare.
	c.sign_agreement("gym")
	var sc_empty: Dictionary = c.commerciale_status()
	_check(not bool(sc_empty["eligible"]) and not bool(sc_empty["unlocked"])
			and int(sc_empty["requirements"]["active_machines"]) == 3
			and int(sc_empty["requirements"]["active_concessions"]) == 1
			and not c.assumi_commerciale(),
			"3 macchine nello stesso lotto + concessione vuota: bloccato")
	_machine(c, "gym")
	var sc_full: Dictionary = c.commerciale_status()
	_check(bool(sc_full["eligible"]) and bool(sc_full["unlocked"])
			and int(sc_full["requirements"]["active_machines"]) == 4
			and int(sc_full["requirements"]["active_concessions"]) == 2,
			"seconda concessione con macchina attiva: sblocco")

	# Una macchina guasta non conta come attiva; una concessione sospesa non conta.
	var d := _game()
	d.cash = 6000.0
	_team(d)
	d.submit_bid("station", d.rival_bid("station"))
	d.sign_agreement("gym")
	_machine(d, "station")
	_machine(d, "gym")
	var station: Dictionary = d._location("station")
	station["machines"].append({"product_id": "water", "stock": 0, "price": 1.0,
		"condition": 100.0, "broken": true})
	d._sync_machine_alias(station)
	var sd: Dictionary = d.commerciale_status()
	_check(not bool(sd["eligible"]) and int(sd["requirements"]["active_machines"]) == 2,
			"macchina guasta esclusa dal conteggio")
	station["machines"][1]["broken"] = false
	(d._location("gym")["concessione"] as Dictionary)["scaduta"] = true
	var sd2: Dictionary = d.commerciale_status()
	_check(not bool(sd2["eligible"]) and int(sd2["requirements"]["active_concessions"]) == 1,
			"concessione sospesa esclusa dal conteggio")
	(d._location("gym")["concessione"] as Dictionary)["scaduta"] = false
	_check(d.assumi_commerciale() and bool(d.commerciale_status()["hired"]),
			"rete ripristinata: assunzione riuscita (sblocco contestuale)")

	# Sblocco persistente: anche se la rete cala resta assunto/assumibile.
	var e := _game()
	_rete_completa(e)
	_check(bool(e.commerciale_status()["unlocked"]), "rete completa: sbloccato")
	for loc in e.locations:
		for machine in loc["machines"]:
			machine["broken"] = true
	var se: Dictionary = e.commerciale_status()
	_check(bool(se["unlocked"]) and not bool(se["eligible"])
			and int(se["requirements"]["active_machines"]) == 0, "rete calata: sblocco conservato")
	_check(bool(se["can_hire"]) and e.assumi_commerciale(), "assumibile anche dopo il calo di rete")
	_check(bool(e.commerciale_status()["unlocked"]) and bool(e.commerciale_status()["hired"]),
			"dopo il calo resta sbloccato e assunto")


func _test_riparazione_manuale_sblocco() -> void:
	print("-- Riparazione manuale: sblocco aggiornato prima di changed --")
	var g := _game()
	g.cash = 6000.0
	_team(g)
	g.submit_bid("station", g.rival_bid("station"))
	g.sign_agreement("gym")
	_machine(g, "station")
	_machine(g, "station")
	var gym: Dictionary = g._location("gym")
	gym["machines"].append({"product_id": "water", "stock": 0, "price": 1.0,
		"condition": 0.0, "broken": true})
	g._sync_machine_alias(gym)
	var before: Dictionary = g.commerciale_status()
	_check(not bool(before["eligible"]) and not bool(before["unlocked"])
			and int(before["requirements"]["active_machines"]) == 2
			and int(before["requirements"]["active_concessions"]) == 1,
			"macchina guasta: requisito non soddisfatto")
	var unlocked_at_changed := [false]
	var changed_count := [0]
	g.changed.connect(func() -> void:
		changed_count[0] += 1
		unlocked_at_changed[0] = bool(g.commerciale_status()["unlocked"])
	)
	g.repair("gym", 0)
	_check(changed_count[0] == 1 and unlocked_at_changed[0],
			"sblocco gia' aggiornato quando scatta changed")
	var after: Dictionary = g.commerciale_status()
	_check(bool(after["unlocked"]) and bool(after["eligible"])
			and int(after["requirements"]["active_machines"]) == 3
			and int(after["requirements"]["active_concessions"]) == 2,
			"rete completa dopo la riparazione: sblocco e requisiti")


func _test_assunzione_stipendio_licenziamento() -> void:
	print("-- Assunzione, stipendio 14/giorno senza fee, licenziamento --")
	var g := _game()
	_rete_completa(g)
	_check(bool(g.commerciale_status()["unlocked"]), "prerequisito sblocco")
	var cash_before: float = g.cash
	var accounting_before: Dictionary = g.accounting_summary()
	var site_cost := 0.0
	for id in g.owned_hq_ids():
		site_cost += g.hq_site_daily_cost(id)
	_check(g.assumi_commerciale(), "assunzione")
	_check(is_equal_approx(g.cash, cash_before) and is_equal_approx(g.accounting_summary()["investments"], accounting_before["investments"]),
			"nessuna fee ne' addebito all'assunzione")
	var status: Dictionary = g.commerciale_status()
	_check(bool(status["hired"]) and float(status["daily_salary"]) == 14.0
			and float(status["salary"]) == 14.0 and not bool(status["can_hire"])
			and bool(status["can_fire"]), "status assunto e stipendio")
	_check(not g.assumi_commerciale(), "seconda assunzione rifiutata")
	_check(_near(g.hq_daily_cost(), site_cost + GameData.COMMERCIAL_SALARY), "hq_daily_cost include lo stipendio")
	_check(_near(g.forecast_next_day()["hq_cost"], g.hq_daily_cost()), "previsione include lo stipendio")
	g.cash = 5000.0
	var hq_before_advance: float = float(g.accounting_summary()["hq_cost"])
	var daily: float = g.hq_daily_cost()
	var sede_before: float = float(g.location_finances(State.HQ_FINANCE_ID)["maintenance"])
	g.advance_day()
	var after: Dictionary = g.accounting_summary()
	_check(_near(float(after["hq_cost"]) - hq_before_advance, daily), "stipendio rendicontato in hq_cost")
	_check(_near(float(g.location_finances(State.HQ_FINANCE_ID)["maintenance"]) - sede_before, daily),
			"stipendio rendicontato nel conto @sede")
	_check(_near(float(g.weekly_balance()["hq_cost"]) - float(g.hq_cost_7d()), 0.0)
			and float(g.weekly_balance()["hq_cost"]) >= 14.0, "bilancio settimanale include lo stipendio")
	_check(_near(float(g.accounting_summary()["result"]),
			float(g.accounting_summary()["income_total"]) - float(g.accounting_summary()["expenses_total"])),
			"identita' contabile con stipendio")
	# Licenziamento: niente lock-in, stipendio sospeso, sblocco conservato.
	_check(g.licenzia_commerciale(), "licenziamento")
	_check(not g.licenzia_commerciale(), "secondo licenziamento rifiutato")
	var fired: Dictionary = g.commerciale_status()
	_check(not bool(fired["hired"]) and float(fired["daily_salary"]) == 0.0
			and bool(fired["unlocked"]) and bool(fired["can_hire"]), "licenziato: sblocco resta e riassumibile")
	_check(_near(g.hq_daily_cost(), site_cost), "stipendio rimosso dal costo giornaliero")
	g.cash = 5000.0
	hq_before_advance = float(g.accounting_summary()["hq_cost"])
	g.advance_day()
	_check(_near(float(g.accounting_summary()["hq_cost"]) - hq_before_advance, site_cost),
			"nessuno stipendio dopo il licenziamento")
	_check(g.assumi_commerciale() and bool(g.commerciale_status()["hired"]), "riassunzione senza lock-in")


func _test_incarico_stime_e_partenza() -> void:
	print("-- Incarico: avvio leggero, risoluzione con stime non garantite e pareggio --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale(), "commerciale assunto")
	var target_day: int = g.day + 1
	var status_before: Dictionary = g.commerciale_status()
	_check((status_before["active_assignment"] as Dictionary).is_empty(), "nessun incarico iniziale")
	var before_snapshot: Dictionary = g._build_snapshot()
	_check(not g.avvia_incarico_commerciale("hq_inesistente"), "sede ignota rifiutata")
	_check(not g.avvia_incarico_commerciale("hq_ovest"), "sede non posseduta rifiutata")
	_check(g._build_snapshot() == before_snapshot, "rifiuti senza mutazioni")
	# Sede posseduta ma non operativa (senza squadra): rifiutata.
	var g_no_team := _game()
	_rete_completa(g_no_team)
	_check(g_no_team.assumi_commerciale(), "assunto per prova sede non operativa")
	g_no_team.manage_hq(SITE, "dismiss")
	_check(not g_no_team.avvia_incarico_commerciale(SITE), "sede senza squadra rifiutata per l'incarico")
	var expected_start: Array = g._commercial_candidates_for_site(SITE, target_day)
	_check(g.avvia_incarico_commerciale(SITE), "incarico avviato dalla sede scelta")
	var status: Dictionary = g.commerciale_status()
	_check(not status.has("assignment") and not status.has("last_report"), "status senza alias")
	var active: Dictionary = status["active_assignment"]
	_check(not active.is_empty() and not bool(active["ready"]) and not bool(active["completed"])
			and String(active["site_id"]) == SITE and int(active["started_day"]) == g.day
			and int(active["due_day"]) == target_day and int(active["day"]) == target_day,
			"incarico in attesa con scadenza al prossimo giorno")
	_check((active["candidates"] as Array).is_empty() and String(active["recommended_id"]).is_empty()
			and int(active["considered"]) == 0 and not bool(active["guaranteed"])
			and not String(active["disclaimer"]).is_empty(),
			"in attesa: nessuna stima precomputata, avvertenza non garanzia")
	var start_log := ""
	for line in g.log_lines:
		if String(line).find("Incarico commerciale avviato") != -1:
			start_log = String(line)
	_check(not start_log.is_empty()
			and start_log.find(String((expected_start[0] as Dictionary)["name"])) == -1
			and start_log.find(String((expected_start[1] as Dictionary)["name"])) == -1,
			"log di avvio senza nomi delle candidate")
	# Un solo incarico alla volta: il secondo tentativo e' un no-op.
	var with_assignment: Dictionary = g._build_snapshot()
	var changes := [0]
	g.changed.connect(func() -> void: changes[0] += 1)
	_check(not g.avvia_incarico_commerciale(SITE), "secondo incarico rifiutato finche' il primo e' attivo")
	_check(g._build_snapshot() == with_assignment and changes[0] == 0, "rifiuto senza mutazioni ne' notifiche")
	# Maturazione: candidate e stime si calcolano adesso, sul giorno corrente.
	g.advance_day()
	var after: Dictionary = g.commerciale_status()
	_check((after["active_assignment"] as Dictionary).is_empty(), "incarico chiuso dopo la maturazione")
	var report: Dictionary = after["report"]
	_check(not report.is_empty() and bool(after["report_ready"]) and bool(report["ready"])
			and bool(report["completed"]) and int(report["started_day"]) == target_day - 1
			and int(report["due_day"]) == g.day and int(report["day"]) == g.day
			and int(report["resolved_day"]) == g.day and String(report["reason"]).is_empty()
			and not bool(report["guaranteed"]) and not String(report["disclaimer"]).is_empty(),
			"report pronto e datato al giorno di risoluzione")
	var candidates: Array = report["candidates"]
	_check(candidates.size() == 2
			and String(report["recommended_id"]) == String((candidates[0] as Dictionary)["id"])
			and float((candidates[0] as Dictionary)["estimated_daily_margin"])
				>= float((candidates[1] as Dictionary)["estimated_daily_margin"]),
			"esattamente due candidate ordinate con raccomandazione")
	var offered: Array = g._commercial_candidates_for_site(SITE, g.day)
	var selected: Dictionary = g._commercial_select_pair(offered)
	var picked: Array = selected["candidates"]
	_check(offered.size() >= 2 and picked.size() == 2
			and String((offered[0] as Dictionary)["id"]) == String((candidates[0] as Dictionary)["id"])
			and String((picked[0] as Dictionary)["id"]) == String((candidates[0] as Dictionary)["id"])
			and String((picked[1] as Dictionary)["id"]) == String((candidates[1] as Dictionary)["id"])
			and int(report["considered"]) == offered.size(),
			"candidate = migliore + alternativa selezionate alla risoluzione")
	var radius := GameData.hq_radius(int(g.hq_sites[SITE]["level"]))
	var seen := {}
	for raw in candidates:
		var c: Dictionary = raw
		var id := String(c["id"])
		_check(not seen.has(id), "candidato distinto: " + id)
		seen[id] = true
		var loc: Dictionary = g._location(id)
		_check(not loc.is_empty() and not bool(loc["unlocked"]), "candidato non attivo: " + id)
		var distance: int = g.hq_road_distance(SITE, id)
		var service: Dictionary = g.hq_service_info(SITE, id)
		_check(distance >= 0 and int(c["distance"]) == distance and bool(service["reachable"]),
				"candidato raggiungibile dalla sede: " + id)
		_check(_near(float(c["efficiency"]), Distance.efficiency(distance, radius))
				and _near(float(c["transport_cost"]), Distance.transport_cost(distance)),
				"efficienza e trasporto coerenti: " + id)
		_check(not bool(c["guaranteed"]) and not bool(c["assumptions"]["guaranteed"])
				and int(c["assumptions"]["day"]) == g.day
				and not String(c["assumptions"]["break_even_formula"]).is_empty()
				and not String(c["assumptions"]["rent_basis"]).is_empty()
				and String(c["assumptions"].get("excluded_costs", "")).find("ammortamento") != -1
				and String(c["assumptions"].get("excluded_costs", "")).find("stipendi") != -1,
				"ipotesi dichiarate (esclusioni incluse): " + id)
		_check(int(c["rep_min"]) <= int(g.reputation), "candidata con reputazione sufficiente: " + id)
		var expected_rent := 0.0
		var expected_entry := 0.0
		if String(loc["tipo"]) == "pubblico":
			expected_rent = snappedf(g._rival_bid_on_day(id, g.day), 0.01)
			expected_entry = snappedf(float(loc["canone_base"]), 0.01)
		else:
			expected_entry = snappedf(float(loc["patto"]), 0.01)
			expected_rent = snappedf(float(loc["patto"]) / float(loc["durata"]), 0.01)
		_check(_near(float(c["daily_rent"]), expected_rent) and _near(float(c["entry_cost"]), expected_entry),
				"canone/patto riusati: " + id)
		var product := GameData.product_by_id(String(c["product_id"]))
		_check(not product.is_empty() and _near(float(c["sale_price"]), float(product["price"]))
				and _near(float(c["stock_unit_cost"]), g.stock_unit_cost(product, g.day))
				and _near(float(c["unit_margin"]), float(c["sale_price"]) - float(c["stock_unit_cost"])),
				"prezzo e costo unitario riusati: " + id)
		var demand: Dictionary = c["demand"]
		var demand_ok := demand.size() == GameData.PRODUCTS.size()
		for p in GameData.PRODUCTS:
			var pid := String(p["id"])
			var f: Dictionary = g.forecast_for_product(id, pid, g.day)
			if not demand.has(pid) or int(demand[pid]["sales"]) != int(f["sales"]) \
					or not _near(float(demand[pid]["interested"]), float(f["interested"])) \
					or not _near(float(demand[pid]["revenue"]), float(f["revenue"])):
				demand_ok = false
		_check(demand_ok and int(c["estimated_sales"]) == int(demand[String(c["product_id"])]["sales"]),
				"domanda da forecast_for_product: " + id)
		_check(_near(float(c["estimated_revenue"]), float(c["estimated_sales"]) * float(c["sale_price"]))
				and _near(float(c["estimated_stock_cost"]),
					float(c["estimated_sales"]) * float(c["stock_unit_cost"]))
				and _near(float(c["estimated_daily_cost"]),
					float(c["daily_rent"]) + float(c["transport_cost"]) + float(c["estimated_stock_cost"]))
				and _near(float(c["estimated_daily_margin"]),
					float(c["estimated_revenue"]) - float(c["estimated_daily_cost"])),
				"stima giornaliera coerente: " + id)
		_check(c["break_even_sales"] != null and c["break_even_units"] != null,
				"pareggio derivato con ipotesi valide: " + id)
		if c["break_even_sales"] != null:
			var daily_fixed: float = float(c["daily_rent"]) + float(c["transport_cost"])
			var margin: float = float(c["unit_margin"])
			var expected_break: float = snappedf(daily_fixed / margin, 0.01)
			_check(_near(float(c["break_even_sales"]), expected_break)
					and int(c["break_even_units"]) == int(ceili(daily_fixed / margin - 1e-9)),
					"pareggio = costi giornalieri / margine: " + id)


func _test_incarico_risoluzione_candidati() -> void:
	print("-- Incarico: candidate ricalcolate alla risoluzione, annullamenti --")
	# Una candidata diventata attiva nel frattempo viene esclusa dal report.
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "incarico avviato")
	var before_options: Array = g._commercial_candidates_for_site(SITE, g.day + 1)
	var activated_id := String((before_options[0] as Dictionary)["id"])
	g._activate_concession(g._location(activated_id), 30)
	_check(bool(g._location(activated_id)["unlocked"]), "candidata resa attiva prima della risoluzione")
	g.advance_day()
	var report: Dictionary = g.commerciale_status()["report"]
	var candidates: Array = report["candidates"]
	var expected: Array = g._commercial_candidates_for_site(SITE, g.day)
	var expected_pair: Array = g._commercial_select_pair(expected)["candidates"]
	var ids: Array = []
	for entry in candidates:
		ids.append(String((entry as Dictionary)["id"]))
	_check(bool(report["completed"]) and candidates.size() == 2 and not ids.has(activated_id)
			and ids.has(String((expected_pair[0] as Dictionary)["id"]))
			and ids.has(String((expected_pair[1] as Dictionary)["id"]))
			and String(report["recommended_id"]) == String((expected[0] as Dictionary)["id"]),
			"candidata attivata esclusa; report scelto alla risoluzione")

	# Se restano meno di 2 candidate, l'incarico si annulla con motivo.
	var h := _game()
	_rete_completa(h)
	_check(h.assumi_commerciale() and h.avvia_incarico_commerciale(SITE), "secondo incarico avviato")
	var start_options: Array = h._commercial_candidates_for_site(SITE, h.day + 1)
	var keep: Array = [String((start_options[0] as Dictionary)["id"]),
		String((start_options[1] as Dictionary)["id"])]
	for loc in h.locations:
		if not bool(loc["unlocked"]) and not keep.has(String(loc["id"])):
			h._activate_concession(loc, 30)
	h._activate_concession(h._location(keep[0]), 30)
	h.advance_day()
	var hs: Dictionary = h.commerciale_status()
	var canceled: Dictionary = hs["report"]
	_check((hs["active_assignment"] as Dictionary).is_empty() and not bool(canceled["completed"])
			and bool(canceled["ready"]) and not String(canceled["reason"]).is_empty()
			and (canceled["candidates"] as Array).is_empty()
			and String(canceled["reason"]).find("2") != -1,
			"meno di 2 candidate alla risoluzione: annullamento con motivo")

	# Sede non più operativa alla risoluzione: annullamento con motivo.
	var j := _game()
	_rete_completa(j)
	_check(j.assumi_commerciale() and j.avvia_incarico_commerciale(SITE), "terzo incarico avviato")
	_check(j.manage_hq(SITE, "dismiss"), "operatore congedato dopo l'avvio")
	j.advance_day()
	var js: Dictionary = j.commerciale_status()
	_check((js["active_assignment"] as Dictionary).is_empty()
			and not bool(js["report"]["completed"])
			and String(js["report"]["reason"]).find("operativa") != -1
			and (js["report"]["candidates"] as Array).is_empty(),
			"sede non più operativa: incarico annullato con motivo")


func _test_candidati_rep_sufficiente() -> void:
	print("-- Candidate: esclusi i bandi con reputazione insufficiente --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale(), "assunto")
	g.reputation = 0.0
	_check(g.avvia_incarico_commerciale(SITE), "incarico avviato con reputazione bassa")
	g.advance_day()
	var report: Dictionary = g.commerciale_status()["report"]
	_check(bool(report["completed"]) and (report["candidates"] as Array).size() == 2,
			"due candidate ammissibili con reputazione bassa")
	var all_ok := true
	for entry in report["candidates"]:
		if int((entry as Dictionary)["rep_min"]) > int(g.reputation):
			all_ok = false
	_check(all_ok, "nessuna candidata con rep_min oltre la reputazione")
	# Anche l'elenco completo delle candidate usa la stessa esclusione.
	var list_ok := true
	for entry in g._commercial_candidates_for_site(SITE, g.day):
		if int((entry as Dictionary)["rep_min"]) > int(g.reputation):
			list_ok = false
	_check(list_ok and g._commercial_has_two_candidates(SITE),
			"elenco e controllo leggero coerenti con i bandi ammissibili")


func _test_incarico_maturazione_e_ripetibilita() -> void:
	print("-- Incarico: matura al prossimo giorno simulato, un incarico alla volta --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "incarico avviato")
	var pending: Dictionary = g.commerciale_status()["active_assignment"].duplicate(true)
	_check((pending["candidates"] as Array).is_empty(), "in attesa senza candidate precomputate")
	var start_day: int = g.day
	g.advance_day()
	_check(g.day == start_day + 1, "giorno simulato avanzato")
	var status: Dictionary = g.commerciale_status()
	_check((status["active_assignment"] as Dictionary).is_empty(), "incarico chiuso dopo la maturazione")
	var report: Dictionary = status["report"]
	_check(not report.is_empty() and bool(status["report_ready"])
			and bool(report["ready"]) and bool(report["completed"])
			and int(report["day"]) == g.day and int(report["resolved_day"]) == g.day
			and int(report["started_day"]) == start_day and int(report["due_day"]) == g.day
			and String(report["reason"]).is_empty(), "report pronto e maturato al giorno successivo")
	var expected: Array = g._commercial_candidates_for_site(SITE, g.day)
	var expected_pair: Array = g._commercial_select_pair(expected)["candidates"]
	_check(report["candidates"].size() == 2
			and String((report["candidates"][0] as Dictionary)["id"]) == String((expected_pair[0] as Dictionary)["id"])
			and String((report["candidates"][1] as Dictionary)["id"]) == String((expected_pair[1] as Dictionary)["id"])
			and String(report["site_id"]) == SITE and not bool(report["guaranteed"]),
			"report con le stime calcolate al momento della risoluzione")
	# Nuovo incarico possibile nello stesso nuovo giorno, con nuovo orizzonte.
	_check(g.avvia_incarico_commerciale(SITE), "nuovo incarico avviabile dopo la maturazione")
	var next_active: Dictionary = g.commerciale_status()["active_assignment"]
	_check(int(next_active["started_day"]) == g.day and int(next_active["due_day"]) == g.day + 1
			and (next_active["candidates"] as Array).is_empty(),
			"nuovo incarico in attesa con orizzonte aggiornato")
	# Se l'incarico viene annullato (sede venduta) non matura e non si duplica.
	var active_snapshot: Dictionary = g._build_snapshot()
	_check((active_snapshot["commerciale"]["assignment"] as Dictionary).is_empty() == false,
			"incarico persistito nello snapshot")


func _test_mercato_invariato() -> void:
	print("-- Indagine di mercato manuale invariata --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale(), "assunto")
	g.reputation = 50.0
	var before_intel: Dictionary = g.market_intel.duplicate(true)
	var before_board: Dictionary = g.city_demand_board()
	_check(before_board["hidden_count"] > 0, "nebbia presente prima dell'incarico")
	_check(g.avvia_incarico_commerciale(SITE), "incarico avviato")
	_check(g.market_intel == before_intel, "l'avvio non tocca l'indagine di mercato")
	_check(g.city_demand_board()["hidden_count"] == before_board["hidden_count"],
			"bacheca domanda invariata dopo l'avvio")
	g.advance_day()
	var candidates: Array = g.commerciale_status()["report"]["candidates"]
	_check(candidates.size() == 2, "report pronto con due candidate")
	var candidate_id := String((candidates[0] as Dictionary)["id"])
	_check(g.market_intel == before_intel and not g.has_market_intel(candidate_id),
			"il report non concede l'indagine di mercato")
	_check(g.city_demand_board()["hidden_count"] == before_board["hidden_count"],
			"bacheca domanda invariata dopo il report")
	_check(g.market_intel_cost(candidate_id) == GameData.MARKET_SURVEY_COST
			and g.buy_market_intel(candidate_id)
			and int(g.market_intel[candidate_id]) == g.day + GameData.MARKET_INTEL_DAYS
			and _near(float(g.accounting_summary()["market_survey"]), GameData.MARKET_SURVEY_COST),
			"indagine manuale resta a pagamento con gli stessi termini")
	var intel_after: Dictionary = g.market_intel.duplicate(true)
	g.advance_day()
	_check(g.market_intel == intel_after, "avanzamento non tocca l'indagine acquistata")
	_check(g.has_market_intel(candidate_id) and not g.has_market_intel(String((candidates[1] as Dictionary)["id"])),
			"indagine valida solo per il lotto acquistato")
	_check(g.market_intel_cost(candidate_id) == 0.0, "costo indagine gia' nota = 0 come prima")


func _test_sede_rimossa_riapertura_trasferimento() -> void:
	print("-- Sede rimossa e riaperta, trasferimento: nessun bypass storico --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "incarico attivo sulla sede")
	var cash_before: float = g.cash
	_check(g.sell_hq(SITE), "sede venduta durante l'incarico")
	var status: Dictionary = g.commerciale_status()
	_check((status["active_assignment"] as Dictionary).is_empty(), "incarico annullato dalla vendita della sede")
	var report: Dictionary = status["report"]
	_check(not report.is_empty() and bool(report["ready"]) and not bool(report["completed"])
			and not String(report["reason"]).is_empty() and int(report["resolved_day"]) == g.day,
			"report di annullamento pronto con motivo")
	_check(bool(status["hired"]) and bool(status["unlocked"]) and (status["owned_sites"] as Array).is_empty(),
			"commerciale resta assunto e sbloccato senza sede")
	# Lo stipendio aziendale continua anche senza sede.
	_check(_near(g.hq_daily_cost(), GameData.COMMERCIAL_SALARY), "stipendio aziendale anche senza sede")
	var changes := [0]
	g.changed.connect(func() -> void: changes[0] += 1)
	g.advance_day()
	var after_advance: Dictionary = g.commerciale_status()
	_check((after_advance["active_assignment"] as Dictionary).is_empty()
			and after_advance["report"] == report, "nessuna maturazione storica dopo la rimozione")
	# Riapertura: la sede torna disponibile, ma il vecchio incarico non risorge.
	g.cash = 2000.0
	_check(g.buy_hq(SITE), "sede riaperta")
	g.cash = 6000.0
	_check(g.manage_hq(SITE, "buy_van") and g.manage_hq(SITE, "hire"), "squadra sulla sede riaperta")
	_check((g.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
			"vecchio incarico non riattivato dalla riapertura")
	_check(g.avvia_incarico_commerciale(SITE), "nuovo incarico possibile dopo la riapertura")
	_check(int(g.commerciale_status()["active_assignment"]["started_day"]) == g.day
			and int(g.commerciale_status()["active_assignment"]["due_day"]) == g.day + 1,
			"nuovo incarico con nuovo orizzonte")
	# Trasferimento sede: annulla l'incarico sulla sede di origine.
	var h := _game()
	_rete_completa(h)
	h.cash = 6000.0
	_check(h.assumi_commerciale() and h.avvia_incarico_commerciale(SITE), "incarico su hq_centro")
	_check(h.transfer_hq(SITE, "hq_ovest"), "trasferimento sede")
	var hs: Dictionary = h.commerciale_status()
	_check((hs["active_assignment"] as Dictionary).is_empty()
			and not bool(hs["report"]["completed"])
			and not String(hs["report"]["reason"]).is_empty()
			and (hs["owned_sites"] as Array) == ["hq_ovest"], "trasferimento annulla incarico della sede rimossa")
	_check(h.avvia_incarico_commerciale("hq_ovest"), "nuovo incarico dalla sede trasferita")


func _test_licenziamento_annulla_incarico() -> void:
	print("-- Licenziamento durante un incarico --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "incarico attivo")
	_check(g.licenzia_commerciale(), "licenziamento")
	var status: Dictionary = g.commerciale_status()
	_check((status["active_assignment"] as Dictionary).is_empty()
			and not bool(status["hired"]) and bool(status["unlocked"]), "incarico annullato, sblocco conservato")
	_check(not bool(status["report"]["completed"])
			and not String(status["report"]["reason"]).is_empty(), "report annullamento da licenziamento")
	var before_day: int = g.day
	g.advance_day()
	_check((g.commerciale_status()["active_assignment"] as Dictionary).is_empty()
			and int(g.commerciale_status()["report"]["resolved_day"]) <= before_day,
			"nessuna maturazione dopo il licenziamento")
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE),
			"riassunzione e nuovo incarico senza lock-in")


func _test_pareggio_non_derivabile() -> void:
	print("-- Vendite per pareggio solo con ipotesi dichiarabili --")
	var g := _game()
	_rete_completa(g)
	var loc: Dictionary = g._location("gym")
	loc["durata"] = 0
	var estimate: Dictionary = g._commercial_candidate_estimate(SITE, loc, g.day + 1)
	_check(estimate["break_even_sales"] == null and estimate["break_even_units"] == null,
			"ipotesi non dichiarabile (durata 0): pareggio nullo")
	_check(String(estimate["assumptions"]["break_even_formula"]).find("non derivabile") != -1
			and not bool(estimate["assumptions"]["guaranteed"])
			and not bool(estimate["guaranteed"]), "motivo esplicito e stime non garantite")
	# Con durata valida lo stesso candidato ha un pareggio derivato.
	loc["durata"] = int(GameData.location_def("gym")["durata"])
	var valid: Dictionary = g._commercial_candidate_estimate(SITE, loc, g.day + 1)
	_check(valid["break_even_sales"] != null and valid["break_even_units"] != null,
			"ipotesi valide: pareggio derivato")


func _test_salvataggio_roundtrip_e_validazione() -> void:
	print("-- Salvataggio: incarico, report, legacy e validazione --")
	var g := _game()
	_check(g.start_new_game(31415) == OK, "nuova partita persistita")
	_rete_completa(g)
	_check(bool(g.commerciale_status()["unlocked"]) and g.assumi_commerciale(), "rete e assunzione")
	_check(g.avvia_incarico_commerciale(SITE), "incarico avviato prima del salvataggio")
	var snap_active: Dictionary = g._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap_active) == OK and SaveSystem.write_snapshot(snap_active) == OK,
			"snapshot con incarico attivo valido")
	var loaded := _game()
	_check(loaded.load_saved_game() == OK, "caricamento con incarico attivo")
	_check(loaded._build_snapshot() == snap_active, "round-trip esatto con incarico attivo")
	var ls: Dictionary = loaded.commerciale_status()
	_check(bool(ls["unlocked"]) and bool(ls["hired"]) and not (ls["active_assignment"] as Dictionary).is_empty()
			and String(ls["active_assignment"]["site_id"]) == SITE
			and (ls["active_assignment"]["candidates"] as Array).is_empty()
			and int(ls["active_assignment"]["due_day"]) == int(g.commerciale_status()["active_assignment"]["due_day"]),
			"stato commerciale e incarico in attesa persistiti")
	loaded.advance_day()
	_check((loaded.commerciale_status()["active_assignment"] as Dictionary).is_empty()
			and bool(loaded.commerciale_status()["report"]["completed"])
			and (loaded.commerciale_status()["report"]["candidates"] as Array).size() == 2,
			"incarico maturato dopo il load con candidate ricalcolate")
	var snap_report: Dictionary = loaded._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap_report) == OK and SaveSystem.write_snapshot(snap_report) == OK,
			"snapshot con report pronto valido")
	var loaded2 := _game()
	_check(loaded2.load_saved_game() == OK
			and loaded2._build_snapshot()["commerciale"] == snap_report["commerciale"],
			"round-trip commerciale esatto con report pronto")
	_check(loaded2.commerciale_status()["report"] == loaded.commerciale_status()["report"]
			and bool(loaded2.commerciale_status()["report_ready"]), "report pronto conservato al load")
	# Legacy con rete gia' idonea: il caricamento abilita il commerciale.
	var legacy_net: Dictionary = snap_active.duplicate(true)
	legacy_net.erase("commerciale")
	_check(SaveSystem.validate_snapshot(legacy_net) == OK and SaveSystem.write_snapshot(legacy_net) == OK,
			"legacy con rete idonea valido")
	var legacy_loaded := _game()
	_check(legacy_loaded.load_saved_game() == OK and bool(legacy_loaded.commerciale_status()["unlocked"])
			and not bool(legacy_loaded.commerciale_status()["hired"])
			and (legacy_loaded.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
			"legacy con rete idonea: sblocco senza incarico/assunzione storici")
	# Validazione strutturale del campo opzionale.
	var base: Dictionary = loaded2._build_snapshot()
	var invalid_values: Array = [
		5,
		[],
		{"unlocked": "si"},
		{"hired": 1},
		{"assignment": []},
		{"assignment": {"site_id": 7}},
		{"last_report": {"site_id": "gym", "candidates": [{"id": "sconosciuta"}]}},
		{"assignment": {"site_id": SITE, "candidates": [{"id": "gym", "guaranteed": "no"}]}},
		{"assignment": {"site_id": SITE, "due_day": -1}},
	]
	for bad in invalid_values:
		var broken: Dictionary = base.duplicate(true)
		broken["commerciale"] = bad
		_check(SaveSystem.validate_snapshot(broken) == ERR_FILE_CORRUPT,
				"commerciale invalido rifiutato: " + str(bad))
	var partial_ok: Dictionary = base.duplicate(true)
	partial_ok["commerciale"] = {"unlocked": true}
	_check(SaveSystem.validate_snapshot(partial_ok) == OK, "commerciale parziale valido (campi opzionali)")
	var partial_loaded := _game()
	_check(SaveSystem.write_snapshot(partial_ok) == OK and partial_loaded.load_saved_game() == OK
			and bool(partial_loaded.commerciale_status()["unlocked"])
			and not bool(partial_loaded.commerciale_status()["hired"])
			and (partial_loaded.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
			"commerciale parziale caricato con default puliti")


func _validated_after_mutation(base: Dictionary, path: Array, value: Variant) -> Error:
	var snap: Dictionary = base.duplicate(true)
	var node: Variant = snap
	for i in range(path.size() - 1):
		var key: Variant = path[i]
		if typeof(node) == TYPE_DICTIONARY:
			node = (node as Dictionary)[key]
		else:
			node = (node as Array)[int(key)]
	var last: Variant = path[path.size() - 1]
	if typeof(node) == TYPE_DICTIONARY:
		(node as Dictionary)[last] = value
	else:
		(node as Array)[int(last)] = value
	return SaveSystem.validate_snapshot(snap)


func _test_validazione_commerciale_negativa() -> void:
	print("-- Validazione: assumptions, interi bounded, coerenza stato --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "fixture incarico")
	g.advance_day()
	var base: Dictionary = g._build_snapshot()
	_check(SaveSystem.validate_snapshot(base) == OK, "snapshot di riferimento con report valido")
	var report_path := ["commerciale", "last_report"]
	var cand_path := ["commerciale", "last_report", "candidates", 0]
	var assumptions_path := ["commerciale", "last_report", "candidates", 0, "assumptions"]
	for key in ["rent_basis", "price_basis", "stock_cost_basis", "transport_basis",
			"break_even_formula", "excluded_costs", "entry_cost_basis", "cash_basis"]:
		for bad in [null, [], {}, 3, true]:
			_check(_validated_after_mutation(base, assumptions_path + [key], bad) == ERR_FILE_CORRUPT,
					"assumptions.%s invalido rifiutato: %s" % [key, str(bad)])
	for key in ["contract_cost", "machine_cost", "total_entry_cost", "minimum_winning_bid",
			"contract_cash_required", "total_cash_required", "cash_shortfall"]:
		for bad in ["3", null, -1.0]:
			_check(_validated_after_mutation(base, cand_path + [key], bad) == ERR_FILE_CORRUPT,
					"candidate.%s invalido rifiutato: %s" % [key, str(bad)])
	for bad in ["3", null, -0.5]:
		_check(_validated_after_mutation(base, cand_path + ["cash_available"], bad) == ERR_FILE_CORRUPT,
				"candidate.cash_available invalido rifiutato: " + str(bad))
	for key in ["affordable_contract", "affordable_total"]:
		for bad in ["no", 1, null]:
			_check(_validated_after_mutation(base, cand_path + [key], bad) == ERR_FILE_CORRUPT,
					"candidate.%s invalido rifiutato: %s" % [key, str(bad)])
	for key in ["recommended_accessible", "recommended_contract_affordable", "alternative_accessible"]:
		for bad in ["si", 1, null]:
			_check(_validated_after_mutation(base, report_path + [key], bad) == ERR_FILE_CORRUPT,
					"report.%s invalido rifiutato: %s" % [key, str(bad)])
	for key in ["recommendation_note", "alternative_reason"]:
		for bad in [7, [], {}, true]:
			_check(_validated_after_mutation(base, report_path + [key], bad) == ERR_FILE_CORRUPT,
					"report.%s invalido rifiutato: %s" % [key, str(bad)])
	_check(_validated_after_mutation(base, assumptions_path + ["guaranteed"], false) == OK
			and _validated_after_mutation(base, assumptions_path + ["guaranteed"], "no") == ERR_FILE_CORRUPT
			and _validated_after_mutation(base, assumptions_path + ["guaranteed"], null) == ERR_FILE_CORRUPT,
			"assumptions.guaranteed solo bool")
	var int_bounds := {
		"distance": [0, 1000000],
		"durata": [0, 100000],
		"rep_min": [0, 100],
		"max_machines": [0, 64],
		"estimated_sales": [0, GameData.MACHINE_DAILY_CAP],
	}
	for key in int_bounds:
		var max_v: int = int(int_bounds[key][1])
		for bad in [-1, max_v + 1, 1.5, "3", null]:
			_check(_validated_after_mutation(base, cand_path + [key], bad) == ERR_FILE_CORRUPT,
					"candidate.%s invalido rifiutato: %s" % [key, str(bad)])
		_check(_validated_after_mutation(base, cand_path + [key], 0) == OK
				and _validated_after_mutation(base, cand_path + [key], max_v) == OK,
				"candidate.%s accetta estremi validi" % key)
	for bad in [-1, 1000001, 1.5, "3"]:
		_check(_validated_after_mutation(base, cand_path + ["break_even_units"], bad) == ERR_FILE_CORRUPT,
				"break_even_units invalido rifiutato: " + str(bad))
	_check(_validated_after_mutation(base, cand_path + ["break_even_units"], null) == OK
			and _validated_after_mutation(base, cand_path + ["break_even_units"], 0) == OK
			and _validated_after_mutation(base, cand_path + ["break_even_units"], 1000000) == OK,
			"break_even_units ammette null e interi nel range")
	_check(_validated_after_mutation(base, cand_path + ["break_even_sales"], -1.0) == ERR_FILE_CORRUPT
			and _validated_after_mutation(base, cand_path + ["break_even_sales"], null) == OK,
			"break_even_sales non negativo o null")
	var demand_sales_path := cand_path + ["demand", "water", "sales"]
	for bad in [-1, GameData.MACHINE_DAILY_CAP + 1, 1.5, "3", null]:
		_check(_validated_after_mutation(base, demand_sales_path, bad) == ERR_FILE_CORRUPT,
				"demand.sales invalido rifiutato: " + str(bad))
	_check(_validated_after_mutation(base, demand_sales_path, 0) == OK
			and _validated_after_mutation(base, demand_sales_path, GameData.MACHINE_DAILY_CAP) == OK,
			"demand.sales accetta estremi validi")
	_check(_validated_after_mutation(base, cand_path + ["product_id"], "prodotto_ignoto") == ERR_FILE_CORRUPT
			and _validated_after_mutation(base, cand_path + ["product_id"], "") == OK
			and _validated_after_mutation(base, cand_path + ["product_id"], "water") == OK,
			"product_id noto se non vuoto")
	for key in ["started_day", "due_day", "day", "resolved_day"]:
		for bad in [-1, 2147483648, 1.5, "3"]:
			_check(_validated_after_mutation(base, report_path + [key], bad) == ERR_FILE_CORRUPT,
					"report.%s invalido rifiutato: %s" % [key, str(bad)])
		_check(_validated_after_mutation(base, report_path + [key], 0) == OK
				and _validated_after_mutation(base, report_path + [key], 2147483647) == OK,
				"report.%s accetta estremi validi" % key)
	for bad in [-1, 2147483648, 1.5, "3", null]:
		_check(_validated_after_mutation(base, assumptions_path + ["day"], bad) == ERR_FILE_CORRUPT,
				"assumptions.day invalido rifiutato: " + str(bad))
	_check(_validated_after_mutation(base, assumptions_path + ["day"], 2147483647) == OK,
			"assumptions.day accetta il massimo")
	_check(_validated_after_mutation(base, ["commerciale", "unlocked"], false) == ERR_FILE_CORRUPT,
			"hired=true con unlocked=false rifiutato")
	var no_unlocked: Dictionary = base.duplicate(true)
	(no_unlocked["commerciale"] as Dictionary).erase("unlocked")
	_check(SaveSystem.validate_snapshot(no_unlocked) == ERR_FILE_CORRUPT,
			"hired=true senza unlocked rifiutato")
	var pending := _game()
	_rete_completa(pending)
	_check(pending.assumi_commerciale() and pending.avvia_incarico_commerciale(SITE), "fixture pending")
	var base_pending: Dictionary = pending._build_snapshot()
	_check(SaveSystem.validate_snapshot(base_pending) == OK, "snapshot pending valido")
	_check(_validated_after_mutation(base_pending, ["commerciale", "hired"], false) == ERR_FILE_CORRUPT,
			"incarico attivo con hired=false rifiutato")
	var cleared: Dictionary = base_pending.duplicate(true)
	var cdict: Dictionary = cleared["commerciale"]
	cdict["hired"] = false
	cdict["assignment"] = {}
	_check(SaveSystem.validate_snapshot(cleared) == OK,
			"commerciale non assunto senza incarico valido (anche con sblocco storico)")
	# Un salvataggio con assumptions composto viene rifiutato prima del load.
	var corrupt_assumptions: Dictionary = base.duplicate(true)
	(((corrupt_assumptions["commerciale"]["last_report"]["candidates"] as Array)[0] as Dictionary)["assumptions"] as Dictionary)["rent_basis"] = []
	_cleanup()
	_check(SaveSystem.validate_snapshot(corrupt_assumptions) == ERR_FILE_CORRUPT
			and SaveSystem.write_snapshot(corrupt_assumptions) == OK, "scrittura snapshot corrotto per load")
	var rejected := _game()
	_check(rejected.load_saved_game() == ERR_FILE_CORRUPT, "load rifiuta assumptions composto senza crash")


func _test_rollback_nuova_partita() -> void:
	print("-- Autosave e rollback: start_new_game fallito ripristina il commerciale --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "stato commerciale attivo")
	var before_status: Dictionary = g.commerciale_status()
	var before_commercial: Dictionary = g._build_snapshot()["commerciale"].duplicate(true)
	var good_path: String = SaveSystem.save_path
	SaveSystem.save_path = _save_path + "/cartella_inesistente/save.json"
	_check(g.start_new_game(99) != OK, "start_new_game fallisce su percorso non scrivibile")
	SaveSystem.save_path = good_path
	var after_status: Dictionary = g.commerciale_status()
	_check(after_status == before_status and g._build_snapshot()["commerciale"] == before_commercial,
			"rollback ripristina sblocco, assunzione, incarico e report")
	_check(bool(after_status["hired"]) and not (after_status["active_assignment"] as Dictionary).is_empty(),
			"incarico attivo ancora presente dopo il rollback")
	# Autosave normale: una mutazione valida scrive lo stato commerciale.
	var auto := _game()
	_check(auto.start_new_game(2718) == OK, "nuova partita con autosave")
	_rete_completa(auto)
	_check(auto.assumi_commerciale(), "assunzione con autosave")
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SaveSystem.save_path))
	_check(raw is Dictionary and raw.has("commerciale")
			and bool((raw["commerciale"] as Dictionary)["unlocked"])
			and bool((raw["commerciale"] as Dictionary)["hired"]),
			"autosave persiste sblocco e assunzione")

func _cand_decision(id: String, margin: float, total_cash: float, distance: int, revenue := 100.0) -> Dictionary:
	return {
		"id": id,
		"name": id,
		"estimated_daily_margin": margin,
		"estimated_revenue": revenue,
		"total_cash_required": total_cash,
		"distance": distance,
	}


func _resolve_now(game: State) -> Dictionary:
	if (game.commerciale["assignment"] as Dictionary).is_empty():
		if not game.avvia_incarico_commerciale(SITE):
			return {}
	var active: Dictionary = game.commerciale["assignment"]
	active["due_day"] = game.day
	game._resolve_commercial_assignment()
	return game.commerciale_status()["report"]


func _test_due_opportunita_decisione() -> void:
	print("-- Due opportunita': migliore stima + alternativa di decisione --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "incarico avviato")
	g.advance_day()
	var report: Dictionary = g.commerciale_status()["report"]
	var candidates: Array = report["candidates"]
	_check(bool(report["completed"]) and candidates.size() == 2, "report completato con due opportunita'")
	var best: Dictionary = candidates[0]
	var alt: Dictionary = candidates[1]
	_check(String(report["recommended_id"]) == String(best["id"])
			and String(best["id"]) != String(alt["id"]), "prima = migliore stima, seconda distinta")
	var offered: Array = g._commercial_candidates_for_site(SITE, g.day)
	var selected: Array = g._commercial_select_pair(offered)["candidates"]
	_check(String(selected[0]["id"]) == String(best["id"])
			and String(selected[1]["id"]) == String(alt["id"])
			and int(report["considered"]) == offered.size(),
			"report = selezione deterministica sull'elenco completo")
	# Alternativa reale: nel fixture la seconda ha minore esborso iniziale.
	_check(_near(float(alt["total_cash_required"]), float(alt["contract_cash_required"]) + float(alt["machine_cost"]))
			and float(alt["total_cash_required"]) < float(best["total_cash_required"])
			and String(report["alternative_reason"]).find("minore esborso") != -1,
			"alternativa a minore esborso iniziale con motivazione")
	_check(_near(float(best["entry_cost"]), float(best["contract_cost"]))
			and _near(float(best["machine_cost"]), GameData.MACHINE_COST)
			and _near(float(best["total_entry_cost"]),
				float(best["contract_cost"]) + float(best["machine_cost"])),
			"costo contratto e macchina distinti; entry_cost invariato")
	_check(_near(float(best["total_cash_required"]),
			float(best["contract_cash_required"]) + float(best["machine_cost"]))
			and _near(float(best["cash_available"]), g.cash)
			and bool(best["affordable_contract"]) == (float(best["cash_available"]) + 0.001 >= float(best["contract_cash_required"]))
			and bool(best["affordable_total"]) == (float(best["cash_available"]) + 0.001 >= float(best["total_cash_required"]))
			and _near(float(best["cash_shortfall"]),
				maxf(0.0, snappedf(float(best["total_cash_required"]) - float(best["cash_available"]), 0.01))),
			"vincoli di cassa coerenti con contratto + macchina")
	_check(bool(report["recommended_accessible"]) == bool(best["affordable_total"])
			and bool(report["recommended_contract_affordable"]) == bool(best["affordable_contract"])
			and bool(report["alternative_accessible"]) == bool(alt["affordable_total"])
			and not String(report["recommendation_note"]).is_empty()
			and String(report["recommendation_note"]).find("Migliore stima accessibile") != -1,
			"trasparenza: raccomandazione accessibile dichiarata e cassa coerente")
	_check(String(best["assumptions"]["entry_cost_basis"]).find("contratto") != -1
			and String(best["assumptions"]["cash_basis"]).find("macchina") != -1,
			"ipotesi dichiarano contratto/macchina e cassa")


func _test_alternativa_contrasto_parita() -> void:
	print("-- Alternativa: contrasto, fallback, parita' deterministica, due candidati --")
	var g := _game()
	# Minore esborso: vince il totale cassa piu' basso tra i margini positivi.
	var p1: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 900.0, 100),
		_cand_decision("mid", 80.0, 700.0, 110),
		_cand_decision("cheap", 60.0, 500.0, 120)])
	var c1: Array = p1["candidates"]
	_check(c1.size() == 2 and String(c1[0]["id"]) == "best" and String(c1[1]["id"]) == "cheap"
			and String(p1["alternative_reason"]).find("minore esborso") != -1,
			"contrasto: seconda a minore esborso iniziale")
	# Un'alternativa piu' economica ma in perdita non e' una decisione valida.
	var p2: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 900.0, 100),
		_cand_decision("solid", 80.0, 950.0, 120),
		_cand_decision("toxic", -5.0, 200.0, 50)])
	var c2: Array = p2["candidates"]
	_check(String(c2[1]["id"]) == "solid"
			and String(p2["alternative_reason"]).find("seconda migliore stima") != -1,
			"alternativa in perdita scartata, fallback alla seconda migliore")
	# Piu' vicina quando nessuna ha esborso minore sensato.
	var p3: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 500.0, 120),
		_cand_decision("farish", 80.0, 700.0, 90),
		_cand_decision("close", 70.0, 650.0, 30)])
	var c3: Array = p3["candidates"]
	_check(String(c3[1]["id"]) == "close"
			and String(p3["alternative_reason"]).find("vicina") != -1,
			"contrasto: seconda piu' vicina")
	# Fallback alla seconda migliore quando non c'e' alternativa utile.
	var p4: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 500.0, 50),
		_cand_decision("second", 80.0, 600.0, 80),
		_cand_decision("third", 60.0, 700.0, 90)])
	var c4: Array = p4["candidates"]
	_check(String(c4[1]["id"]) == "second"
			and String(p4["alternative_reason"]).find("seconda migliore stima") != -1,
			"fallback: seconda migliore stima")
	# Parita' deterministica su esborso e vicinanza: id crescente.
	var p5: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 900.0, 100),
		_cand_decision("zeta", 60.0, 500.0, 120),
		_cand_decision("alfa", 60.0, 500.0, 120)])
	_check(String(p5["candidates"][1]["id"]) == "alfa", "parita' esborso: id crescente")
	var p6: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 100.0, 100),
		_cand_decision("zeta", 60.0, 200.0, 30),
		_cand_decision("alfa", 60.0, 200.0, 30)])
	_check(String(p6["candidates"][1]["id"]) == "alfa", "parita' distanza: id crescente")
	# Comparatore canonico delle stime: margine, ricavo, id.
	var a_c: Dictionary = _cand_decision("alfa", 50.0, 500.0, 10, 200.0)
	var z_c: Dictionary = _cand_decision("zeta", 50.0, 500.0, 10, 200.0)
	var hi_rev: Dictionary = _cand_decision("beta", 50.0, 500.0, 10, 300.0)
	var hi_margin: Dictionary = _cand_decision("gamma", 60.0, 500.0, 10, 100.0)
	_check(g._commercial_candidate_before(hi_margin, hi_rev)
			and g._commercial_candidate_before(hi_rev, a_c)
			and g._commercial_candidate_before(a_c, z_c)
			and not g._commercial_candidate_before(z_c, a_c),
			"ordinamento stime deterministico (margine, ricavo, id)")
	# Con due sole candidate la seconda e' l'unica alternativa disponibile.
	var p7: Dictionary = g._commercial_select_pair([
		_cand_decision("best", 100.0, 500.0, 50),
		_cand_decision("only", 80.0, 400.0, 70)])
	_check(p7["candidates"].size() == 2 and String(p7["candidates"][1]["id"]) == "only"
			and not String(p7["alternative_reason"]).is_empty(),
			"due candidati: migliore + alternativa con motivazione")


func _test_cassa_e_canone_pubblico() -> void:
	print("-- Cassa, contratto/macchina e base esplicita del canone pubblico --")
	var g := _game()
	_rete_completa(g)
	g.reputation = 100.0
	g.assumi_commerciale()
	var options: Array = g._commercial_candidates_for_site(SITE, g.day)
	var pub: Dictionary = {}
	var priv: Dictionary = {}
	for entry in options:
		if String((entry as Dictionary)["tipo"]) == "pubblico" and pub.is_empty():
			pub = entry
		if String((entry as Dictionary)["tipo"]) == "privato" and priv.is_empty():
			priv = entry
	_check(not pub.is_empty() and not priv.is_empty(), "fixture con opportunita' pubblica e privata")
	if not pub.is_empty():
		var pub_loc: Dictionary = g._location(String(pub["id"]))
		var base_rent: float = snappedf(float(pub_loc["canone_base"]), 0.01)
		var min_bid: float = snappedf(g._rival_bid_on_day(String(pub["id"]), g.day), 0.01)
		_check(_near(float(pub["entry_cost"]), base_rent)
				and _near(float(pub["contract_cost"]), float(pub["entry_cost"])),
				"pubblico: entry_cost resta canone_base di riferimento")
		_check(_near(float(pub["minimum_winning_bid"]), min_bid)
				and _near(float(pub["contract_cash_required"]), min_bid)
				and _near(float(pub["daily_rent"]), min_bid)
				and _near(float(pub["machine_cost"]), GameData.MACHINE_COST)
				and _near(float(pub["total_entry_cost"]), base_rent + GameData.MACHINE_COST)
				and _near(float(pub["total_cash_required"]), min_bid + GameData.MACHINE_COST),
				"pubblico: cassa e margine usano la stessa offerta minima, distinta dal canone base")
		_check(String(pub["assumptions"]["rent_basis"]).find("riferimento") != -1
				and String(pub["assumptions"]["rent_basis"]).find("rivale") != -1
				and String(pub["assumptions"]["rent_basis"]).find("canone_base") != -1
				and String(pub["assumptions"]["entry_cost_basis"]).find("offerta minima vincente") != -1,
				"pubblico: base canone, rivale e offerta minima dichiarati")
	if not priv.is_empty():
		_check(_near(float(priv["entry_cost"]), float(priv["contract_cost"]))
				and _near(float(priv["contract_cash_required"]), float(priv["entry_cost"]))
				and float(priv["minimum_winning_bid"]) == 0.0
				and _near(float(priv["total_entry_cost"]),
					float(priv["contract_cost"]) + float(priv["machine_cost"])),
				"privato: patto = costo contratto, nessun rivale")
	# La selezione non dipende dalla cassa: cambia solo accessibilita'.
	var first_options: Array = g._commercial_candidates_for_site(SITE, g.day)
	var pair: Array = g._commercial_select_pair(first_options)["candidates"]
	var best_id := String(pair[0]["id"])
	var alt_id := String(pair[1]["id"])
	var best_est: Dictionary = pair[0]
	var alt_est: Dictionary = pair[1]
	# Cassa zero: raccomandazione non accessibile, mai spacciata per accessibile.
	g.cash = 0.0
	var r0: Dictionary = _resolve_now(g)
	var b0: Array = r0["candidates"]
	_check(String(r0["recommended_id"]) == best_id and String(b0[1]["id"]) == alt_id,
			"cassa zero: raccomandazione e alternativa invariate")
	_check(not bool(r0["recommended_accessible"]) and not bool(r0["recommended_contract_affordable"])
			and String(r0["recommendation_note"]).find("non accessibile") != -1
			and String(r0["recommendation_note"]).find("mancano") != -1
			and float(b0[0]["cash_shortfall"]) > 0.0,
			"cassa zero: raccomandazione dichiarata non accessibile con mancanza")
	# Cassa sufficiente per il solo contratto: contratto ok, macchina no.
	g.cash = float(best_est["contract_cash_required"])
	var r1: Dictionary = _resolve_now(g)
	var b1: Dictionary = r1["candidates"][0]
	_check(not bool(r1["recommended_accessible"]) and bool(r1["recommended_contract_affordable"])
			and String(r1["recommendation_note"]).find("non del tutto accessibile") != -1
			and bool(b1["affordable_contract"]) and not bool(b1["affordable_total"]),
			"cassa = contratto: macchina nuova non coperta, raccomandazione non accessibile")
	# Cassa pari all'alternativa piu' economica: best non accessibile, alternativa si.
	g.cash = float(alt_est["total_cash_required"])
	var r2: Dictionary = _resolve_now(g)
	var b2: Array = r2["candidates"]
	_check(String(b2[0]["id"]) == best_id and not bool(r2["recommended_accessible"])
			and bool(r2["alternative_accessible"]) and bool(b2[1]["affordable_total"])
			and String(r2["recommendation_note"]).find("Alternativa accessibile") != -1
			and String(r2["recommendation_note"]).find(String(alt_est["name"])) != -1,
			"cassa insufficiente per la migliore: alternativa accessibile indicata")
	# Cassa sufficiente per tutto: raccomandazione accessibile.
	g.cash = float(best_est["total_cash_required"]) + 10.0
	var r3: Dictionary = _resolve_now(g)
	_check(bool(r3["recommended_accessible"]) and bool(r3["recommended_contract_affordable"])
			and String(r3["recommendation_note"]).find("Migliore stima accessibile") != -1
			and String(r3["recommendation_note"]).find("non accessibile") == -1
			and float(r3["candidates"][0]["cash_shortfall"]) == 0.0,
			"cassa sufficiente: raccomandazione accessibile")


func _test_legacy_rapporti_additivi() -> void:
	print("-- Legacy: report senza chiavi additive valido e caricabile --")
	var g := _game()
	_rete_completa(g)
	_check(g.assumi_commerciale() and g.avvia_incarico_commerciale(SITE), "fixture report")
	g.advance_day()
	var snapshot: Dictionary = g._build_snapshot()
	var legacy: Dictionary = snapshot.duplicate(true)
	var report: Dictionary = legacy["commerciale"]["last_report"]
	for key in ["recommended_accessible", "recommended_contract_affordable",
			"alternative_accessible", "recommendation_note", "alternative_reason"]:
		report.erase(key)
	for raw_candidate in report["candidates"]:
		var candidate: Dictionary = raw_candidate
		for key in ["contract_cost", "machine_cost", "total_entry_cost", "minimum_winning_bid",
				"contract_cash_required", "total_cash_required", "cash_available",
				"cash_shortfall", "affordable_contract", "affordable_total"]:
			candidate.erase(key)
		(candidate["assumptions"] as Dictionary).erase("entry_cost_basis")
		(candidate["assumptions"] as Dictionary).erase("cash_basis")
	_check(SaveSystem.validate_snapshot(legacy) == OK, "report legacy senza chiavi additive valido")
	_check(SaveSystem.write_snapshot(legacy) == OK, "scrittura report legacy")
	var loaded := _game()
	_check(loaded.load_saved_game() == OK, "caricamento report legacy")
	var lr: Dictionary = loaded.commerciale_status()["report"]
	var lc: Array = lr.get("candidates", [])
	_check(bool(lr.get("completed", false)) and lc.size() == 2
			and String(lr["recommended_id"]) == String(report["recommended_id"])
			and not bool(lr.get("recommended_accessible", true))
			and String(lr.get("recommendation_note", "x")) == ""
			and String(lr.get("alternative_reason", "x")) == "",
			"report legacy caricato con default espliciti (non accessibile di default)")
	if lc.size() == 2:
		var old_c: Dictionary = (report["candidates"] as Array)[0]
		var new_c: Dictionary = lc[0]
		_check(_near(float(new_c["entry_cost"]), float(old_c["entry_cost"]))
				and _near(float(new_c["contract_cost"]), float(new_c["entry_cost"]))
				and float(new_c["machine_cost"]) == 0.0
				and not bool(new_c["affordable_total"])
				and String(new_c["assumptions"].get("entry_cost_basis", "x")) == "",
				"candidato legacy: entry_cost conservato e nuove chiavi con default")
	_check(SaveSystem.validate_snapshot(loaded._build_snapshot()) == OK, "snapshot normalizzato post-load valido")


func _test_due_candidati_selezione() -> void:
	print("-- Due soli candidati: selezione senza terze opzioni --")
	var g := _game()
	_rete_completa(g)
	g.reputation = 0.0
	_check(g.assumi_commerciale(), "commerciale assunto")
	var options: Array = g._commercial_candidates_for_site(SITE, g.day)
	_check(options.size() >= 2, "fixture con almeno due candidate")
	var keep: Array = [String((options[0] as Dictionary)["id"]),
		String((options[1] as Dictionary)["id"])]
	for loc in g.locations:
		if not bool(loc["unlocked"]) and not keep.has(String(loc["id"])):
			g._activate_concession(loc, 30)
	_check(g._commercial_candidates_for_site(SITE, g.day).size() == 2, "restano esattamente due candidate")
	_check(g.avvia_incarico_commerciale(SITE), "incarico avviato con due candidate")
	g.advance_day()
	var report: Dictionary = g.commerciale_status()["report"]
	var cands: Array = report.get("candidates", [])
	_check(bool(report.get("completed", false)) and cands.size() == 2
			and int(report["considered"]) == 2
			and String(report["recommended_id"]) == String((cands[0] as Dictionary)["id"])
			and String((cands[0] as Dictionary)["id"]) != String((cands[1] as Dictionary)["id"])
			and not String(report["alternative_reason"]).is_empty(),
			"report con due candidati, migliore e alternativa motivata")
