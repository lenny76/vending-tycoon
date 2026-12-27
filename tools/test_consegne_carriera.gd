extends SceneTree

# Verifica che la carriera usi la CAPACITÀ AGGREGATA delle squadre di consegna
# (furgoni + operatori) al posto dei percorsi stradali:
#  1. sede senza squadre: capacità zero, nessun giro, nessun costo scorte;
#  2. un furgone senza operatore non forma squadre e non consegna;
#  3. acquisti in sede: preview, limiti del lotto, rivendita furgone,
#     congedo gratuito e costo giornaliero (mantenimento + furgone + stipendio);
#  4. capacità massima di una squadra (160 pezzi, 4 stop) e saturazione:
#     due distributori da 80 coperti, uno scoperto;
#  5. costo scorte esatto con prodotto costoso, nessun costo percorso e
#     blocco del giro se la cassa non basta (con boundary esatta);
#  6. salvataggio dei contatori sede (hq_vehicles/hq_staff) e vendita della
#     sede con azzeramento contatori e distributori che restano attivi;
#  7. (v0.8.3) priorità di consegna: default "normal", validazioni, ordine
#     del piano (alta → normale → bassa, poi scorte, poi id), cambio dei
#     clienti serviti, persistenza nel salvataggio (campo opzionale),
#     azzeramento a nuova partita e alla perdita della concessione;
#  8. (v0.8.3) consuntivo last_delivery_report: soste/missed con ragione in
#     italiano e costo reale, esposto anche senza squadre, svuotato a nuova
#     partita, caricamento e nei giorni senza sede.
#
# La carriera NON usa più delivery_config()/simulate_delivery() (quelli sono
# la prova stradale del laboratorio): qui si verifica delivery_capacity() e
# il giro automatico di advance_day().
#
# Issue #21: i distributori si installano SOLO dal magazzino della sede.
# Qui i fixture riforniscono hq_machines subito prima di ogni buy_machine e
# l'installazione li consuma, così hq_machines resta 0 in ogni punto di
# salvataggio/caricamento (validazione SaveSystem invariata).
#
# Eseguire con: godot --headless --path . --script tools/test_consegne_carriera.gd
# Percorso di salvataggio ISOLATO (univoco per run) con pulizia finale di
# principale/.tmp/.bak (il backup di test non tocca i dati del giocatore).

var _failures := 0
# Prezzo e mantenimento del Garage centrale: da GameData (ritocco issue #21),
# non più cablati nei test.
var hq_price := GameData.HQ_LOT_PRICE
var hq_upkeep := GameData.hq_upkeep(1)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game = root.get_node("Game")
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_consegne_carriera_%d.json" % OS.get_process_id()
	if game.start_new_game(12345) != OK:
		_check(false, "nuova partita avviata")
		_finish(original)
		return
	_check(game.world_version == GameData.LATEST_WORLD, "partita sulla città procedurale v5")
	_sede_senza_squadre(game)
	_furgone_senza_operatore(game)
	_acquisti_e_stipendi(game)
	_saturazione(game)
	_costo_scorte(game)
	_blocco_cassa(game)
	_salvataggio_e_vendita(game)
	_priorita_ordine_e_consuntivo(game)
	_priorita_perdita_e_nuova_partita(game)
	_consuntivo_casi_limite(game)
	_finish(original)


# --- 1. Sede senza squadre -----------------------------------------------------

func _sede_senza_squadre(game) -> void:
	_check(not game.manage_hq("hq_centro", "buy_van"), "senza sede non si comprano furgoni")
	_check(not game.manage_hq("hq_centro", "hire"), "senza sede non si assumono operatori")
	_check(is_zero_approx(game.hq_daily_cost()), "senza sede nessun costo giornaliero")
	_check(game.buy_hq("hq_centro"), "sede acquistata")
	_check(is_equal_approx(game.cash, GameData.STARTING_CASH - hq_price),
			"acquisto sede addebitato %.2f" % hq_price)
	_check(game._hq_resource_total("vehicles") == 0 and game._hq_resource_total("staff") == 0, "sede senza furgoni né operatori")
	_check(is_equal_approx(game.hq_daily_cost(), hq_upkeep),
			"mantenimento base della sede %.2f/giorno" % hq_upkeep)
	# Distributore attivo ma senza squadre: capacità zero e nessun rifornimento.
	game.cash = 2000.0
	game.sign_agreement("gym")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("gym")
	_check(int(game._location("gym")["machine"]["stock"]) == 0, "distributore aperto con scorte a zero")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 0 and int(cap["max_units"]) == 0 and int(cap["max_stops"]) == 0,
			"sede senza squadre: capacità zero")
	_check(int(cap["requested"]) == 1 and int(cap["needed"]) == GameData.MACHINE_CAPACITY,
			"Palestra richiesta: %d unità" % GameData.MACHINE_CAPACITY)
	_check((cap["stops"] as Array).is_empty(), "senza squadre nessuna fermata")
	_check(int((cap["missed"] as Array)[0]["units"]) == GameData.MACHINE_CAPACITY,
			"Palestra resta scoperta (%d unità)" % GameData.MACHINE_CAPACITY)
	_check(int(cap["units"]) == 0 and is_zero_approx(float(cap["cost"])), "nessuna unità e nessun costo")
	var deliveries_before := _count_log(game, "Consegna automatica")
	var stock_cost_before := float(game.location_finances("gym")["stock_cost"])
	game.advance_day()
	_check(is_equal_approx(game.hq_cost_7d(), hq_upkeep),
			"giorno 2: mantenimento sede addebitato %.2f" % hq_upkeep)
	_check(_count_log(game, "Consegna automatica") == deliveries_before, "senza squadre il giorno non consegna")
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), stock_cost_before),
			"senza squadre nessuna scorta addebitata")


# --- 2. Un furgone senza operatore non consegna ---------------------------------

func _furgone_senza_operatore(game) -> void:
	game.cash = 2000.0
	_check(game.manage_hq("hq_centro", "buy_van"), "furgone acquistato")
	_check(game._hq_resource_total("vehicles") == 1 and game._hq_resource_total("staff") == 0, "un furgone, nessun operatore")
	_check(is_equal_approx(game.hq_daily_cost(), hq_upkeep + GameData.VEHICLE_UPKEEP),
			"costo giornaliero con un furgone: mantenimento + furgone")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 0, "il furgone senza operatore non forma squadre")
	_check((cap["stops"] as Array).is_empty(), "senza operatori nessuna fermata")
	var deliveries_before := _count_log(game, "Consegna automatica")
	var hq_cost_before: float = game.hq_cost_7d()
	game.advance_day()
	_check(_count_log(game, "Consegna automatica") == deliveries_before,
			"un furgone senza operatore non consegna")
	_check(is_equal_approx(game.hq_cost_7d() - hq_cost_before, hq_upkeep + GameData.VEHICLE_UPKEEP),
			"giorno 3: addebitato mantenimento + furgone")


# --- 3. Acquisti, preview, limiti, stipendi ------------------------------------

func _acquisti_e_stipendi(game) -> void:
	var cash_before: float = game.cash
	_check(game.manage_hq("hq_centro", "hire", true), "assunzione verificabile in preview")
	_check(game._hq_resource_total("staff") == 0 and is_equal_approx(game.cash, cash_before),
			"la preview non muta contatori né cassa")
	_check(game.manage_hq("hq_centro", "sell_van", true), "vendita furgone verificabile in preview")
	_check(game._hq_resource_total("vehicles") == 1, "la preview non vende il furgone")
	_check(not game.manage_hq("hq_centro", "buy_van", true), "limite del lotto: un solo furgone al Garage centrale")
	_check(game.manage_hq("hq_centro", "hire"), "operatore assunto")
	_check(game._hq_resource_total("staff") == 1 and is_equal_approx(game.cash, cash_before - GameData.STAFF_HIRE_COST),
			"costo di assunzione addebitato 25.00")
	_check(not game.manage_hq("hq_centro", "hire"), "limite del lotto: un solo operatore")
	_check(is_equal_approx(game.hq_daily_cost(), hq_upkeep + GameData.VEHICLE_UPKEEP + GameData.STAFF_WAGE),
			"costo giornaliero: mantenimento + furgone + stipendio")
	_check(game.manage_hq("hq_centro", "sell_van"), "furgone venduto")
	_check(game._hq_resource_total("vehicles") == 0 and is_equal_approx(game.cash, cash_before - GameData.STAFF_HIRE_COST + GameData.VEHICLE_RESALE),
			"rivendita furgone 126.00")
	_check(not game.manage_hq("hq_centro", "sell_van"), "nessun furgone da vendere")
	_check(game.manage_hq("hq_centro", "dismiss"), "operatore congedato senza costo")
	_check(game._hq_resource_total("staff") == 0 and is_equal_approx(game.cash, cash_before - GameData.STAFF_HIRE_COST + GameData.VEHICLE_RESALE),
			"il congedo non rimborsa nulla")
	_check(not game.manage_hq("hq_centro", "dismiss"), "nessun operatore da congedare")
	_check(not game.manage_hq("hq_centro", "azione_sconosciuta"), "azione sconosciuta rifiutata")
	game.cash = 10.0
	_check(not game.manage_hq("hq_centro", "buy_van") and not game.manage_hq("hq_centro", "hire"), "cassa insufficiente: nessun acquisto")
	_check(game._hq_resource_total("vehicles") == 0 and game._hq_resource_total("staff") == 0 and is_equal_approx(game.cash, 10.0),
			"senza fondi contatori e cassa intatti")
	game.cash = 2000.0
	_check(game.manage_hq("hq_centro", "buy_van") and game.manage_hq("hq_centro", "hire"), "squadra completa: un furgone e un operatore")
	_check(game._hq_resource_total("vehicles") == 1 and game._hq_resource_total("staff") == 1, "una squadra operativa")


# --- 4. Capacità massima e saturazione ------------------------------------------

func _saturazione(game) -> void:
	game.submit_bid("station", game.rival_bid("station"))
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("station")
	game.sign_agreement("supermarket")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("supermarket")
	_check(game._location("station")["machine"] != null \
			and game._location("supermarket")["machine"] != null, "tre distributori aperti")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 1, "una squadra (un furgone, un operatore)")
	_check(int(cap["max_units"]) == GameData.VEHICLE_CAPACITY,
			"capacità massima: %d pezzi per squadra" % GameData.VEHICLE_CAPACITY)
	_check(int(cap["max_stops"]) == GameData.VEHICLE_STOPS, "capacità massima: 4 stop per squadra")
	_check(int(cap["requested"]) == 3 and int(cap["needed"]) == 3 * GameData.MACHINE_CAPACITY,
			"tre distributori chiedono %d unità" % (3 * GameData.MACHINE_CAPACITY))
	var stops: Array = cap["stops"]
	var missed: Array = cap["missed"]
	var first_eff: float = game.hq_service_info("hq_centro", "gym")["efficiency"]
	var second_eff: float = game.hq_service_info("hq_centro", "station")["efficiency"]
	var remaining := GameData.VEHICLE_CAPACITY - GameData.MACHINE_CAPACITY / first_eff
	var second_units := floori(remaining * second_eff + 1e-8)
	_check(stops.size() == 2 and int(stops[0]["units"]) == GameData.MACHINE_CAPACITY
			and int(stops[1]["units"]) == second_units, "il carico effettivo consente una sosta piena e una parziale")
	_check(String(stops[0]["id"]) == "gym" and String(stops[1]["id"]) == "station",
			"priorità: più povere prima, a parità di scorte per id")
	_check(missed.size() == 2 and int(missed[0]["units"]) == GameData.MACHINE_CAPACITY - second_units
			and String(missed[1]["name"]) == "Supermercato", "residuo Stazione e Supermercato non servito")
	_check(int(cap["units"]) == GameData.MACHINE_CAPACITY + second_units, "unità consegnabili ridotte dalla distanza")
	_check(is_equal_approx(float(cap["stock_cost"]), _full_stock_cost(game, "water", game.day)
			+ game.stock_purchase_cost(GameData.product_by_id("water"), second_units, game.day)), "preventivo scorte")
	_check(cap["transport_cost"] > 0.0 and is_equal_approx(float(cap["cost"]),
			float(cap["stock_cost"]) + float(cap["transport_cost"])), "totale scorte più trasporti")


# --- 5. Costo scorte e trasporti separati --------------------------------------

func _full_stock_cost(game, product_id: String, on_day: int) -> float:
	return snappedf(GameData.MACHINE_CAPACITY * float(GameData.product_by_id(product_id)["cost"])
			* float(game.event_modifiers(on_day)["cost_mult"]), 0.01)


func _costo_scorte(game) -> void:
	for loc_id in ["gym", "station", "supermarket"]:
		game.set_product(loc_id, "sandwich")
	var today_cost := _full_stock_cost(game, "sandwich", game.day)
	var next_cost := _full_stock_cost(game, "sandwich", game.day + 1)
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(is_equal_approx(float(cap["stock_cost"]), today_cost + float(cap["stops"][1]["stock_cost"])),
			"costo scorte esatto con prodotto costoso (prima sosta piena)")
	game.cash = 500.0
	var gym_cost := float(game.location_finances("gym")["stock_cost"])
	var station_cost := float(game.location_finances("station")["stock_cost"])
	var market_cost := float(game.location_finances("supermarket")["stock_cost"])
	var hq_cost: float = game.hq_cost_7d()
	var hq_stock: float = game.hq_delivery_cost_7d()
	var next_plan: Dictionary = game.delivery_capacity(game.day + 1)
	var deliveries_before := _count_log(game, "Consegna automatica")
	game.advance_day()
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]) - gym_cost, next_cost),
			"Palestra: scorte addebitate %.2f" % next_cost)
	_check(is_equal_approx(float(game.location_finances("station")["stock_cost"]) - station_cost, float(next_plan["stops"][1]["stock_cost"])),
			"Stazione: addebitate le scorte di una sosta parziale")
	_check(is_zero_approx(float(game.location_finances("supermarket")["stock_cost"]) - market_cost),
			"Supermercato scoperto: nessuna scorta addebitata")
	_check(is_equal_approx(game.hq_cost_7d() - hq_cost, game.hq_daily_cost()),
			"giorno 4: mantenimento + furgone + stipendio addebitati")
	_check(is_equal_approx(game.hq_delivery_cost_7d() - hq_stock, float(next_plan["transport_cost"])),
			"trasporti nel conto sede")
	_check(_count_log(game, "Consegna automatica") == deliveries_before + 2, "due consegne nel registro")
	_check(_count_log(game, "non coperti del tutto") > 0, "il registro segnala il distributore scoperto")


# --- 6. Blocco se la cassa non basta ---------------------------------------------

func _blocco_cassa(game) -> void:
	if game.start_new_game(777) != OK:
		_check(false, "partita di ripartenza per il test del blocco cassa")
		return
	game.cash = 2000.0
	_check(game.buy_hq("hq_centro") and game.manage_hq("hq_centro", "buy_van") and game.manage_hq("hq_centro", "hire"),
			"sede, furgone e operatore pronti")
	game.sign_agreement("gym")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("gym")
	game.set_product("gym", "sandwich")
	var cap: Dictionary = game.delivery_capacity(game.day)
	var today_cost := _full_stock_cost(game, "sandwich", game.day)
	_check(int(cap["units"]) == GameData.MACHINE_CAPACITY \
			and is_equal_approx(float(cap["stock_cost"]), today_cost),
			"piano del giorno: %d panini al costo del giorno = %.2f" % [GameData.MACHINE_CAPACITY, today_cost])
	var insufficient := float(game.delivery_capacity(game.day + 1)["cost"]) - 0.01
	game.cash = insufficient
	var deliveries_before := _count_log(game, "Consegna automatica")
	game.advance_day()
	_check(int(game._location("gym")["machine"]["stock"]) == 0, "cassa insufficiente: nessuna unità consegnata")
	_check(is_zero_approx(float(game.location_finances("gym")["stock_cost"])),
			"cassa insufficiente: nessuna scorta addebitata")
	_check(_count_log(game, "Consegna automatica") == deliveries_before,
			"cassa insufficiente: nessun giro nel registro")
	_check(_count_log(game, "Consegne sospese") == 1, "il registro spiega il blocco per cassa")
	_check(is_equal_approx(game.cash, insufficient - game.hq_daily_cost()),
			"giornata bloccata: la cassa cala solo dei costi sede")
	# Boundary esatta: con il costo esatto il giro parte.
	var exact := _full_stock_cost(game, "sandwich", game.day + 1)
	var exact_total := float(game.delivery_capacity(game.day + 1)["cost"])
	game.cash = exact_total
	game.advance_day()
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), exact),
			"con %.2f esatti le scorte partono (addebito %.2f)" % [exact, exact])
	_check(_count_log(game, "Consegna automatica a Palestra: +%d unità (-€%.2f incl. trasporto)." \
			% [GameData.MACHINE_CAPACITY, exact_total]) == 1,
			"consegna esatta nel registro")


# --- 7. Salvataggio contatori e vendita sede --------------------------------------

func _salvataggio_e_vendita(game) -> void:
	_check(game._hq_resource_total("vehicles") == 1 and game._hq_resource_total("staff") == 1, "contatori sede: un furgone, un operatore")
	_check(game.save_game() == OK, "salvataggio esplicito")
	var text := _read_file(SaveSystem.save_path)
	_check(text.find("\"vehicles\":1") != -1, "furgoni persistiti nel file di salvataggio")
	_check(text.find("\"staff\":1") != -1, "operatori persistiti nel file di salvataggio")
	_check(game.load_saved_game() == OK, "ripresa della partita salvata")
	_check(game._hq_resource_total("vehicles") == 1 and game._hq_resource_total("staff") == 1 and game.owned_hq_ids() == ["hq_centro"],
			"contatori e sede ripristinati dal salvataggio")
	# I contatori non possono superare i posti del lotto sede.
	var snap: Dictionary = game._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK, "snapshot con contatori nei limiti: valido")
	snap["hq_sites"][0]["vehicles"] = 2
	_check(SaveSystem.validate_snapshot(snap) != OK, "furgoni oltre i posti del lotto: snapshot rifiutato")
	snap["hq_sites"][0]["vehicles"] = 1
	snap["hq_sites"][0]["staff"] = 2
	_check(SaveSystem.validate_snapshot(snap) != OK, "operatori oltre i posti del lotto: snapshot rifiutato")
	snap["hq_sites"][0]["staff"] = -1
	_check(SaveSystem.validate_snapshot(snap) != OK, "contatori negativi: snapshot rifiutato")
	# Vendita sede: rivendita al 70% più il furgone, contatori azzerati.
	var cash_before: float = game.cash
	_check(game.sell_hq("hq_centro"), "sede venduta")
	_check(not game.has_hq() and game._hq_resource_total("vehicles") == 0 and game._hq_resource_total("staff") == 0,
			"vendita: sede e contatori azzerati")
	var expected := snappedf(GameData.HQ_LOT_PRICE * GameData.HQ_RESALE_FRACTION, 0.01) \
			+ GameData.VEHICLE_RESALE
	_check(is_equal_approx(game.cash, cash_before + expected),
			"rivendita sede: %.2f (70%% + furgone)" % expected)
	_check(is_zero_approx(game.hq_daily_cost()), "sede venduta: nessun costo giornaliero")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 0 and (cap["stops"] as Array).is_empty(),
			"sede venduta: nessuna squadra, nessuna fermata")
	_check(game._location("gym")["machine"] != null and bool(game._location("gym")["unlocked"]),
			"sede venduta: il distributore resta attivo")
	var deliveries_before := _count_log(game, "Consegna automatica")
	var hq_cost_before: float = game.hq_cost_7d()
	game.advance_day()
	_check(_count_log(game, "Consegna automatica") == deliveries_before,
			"sede venduta: il giorno non consegna più")
	_check(is_zero_approx(game.hq_cost_7d() - hq_cost_before), "sede venduta: nessun costo sede nel giorno")
	_check(game.save_game() == OK and game.load_saved_game() == OK, "salvataggio dopo la vendita")
	_check(game._hq_resource_total("vehicles") == 0 and game._hq_resource_total("staff") == 0 and not game.has_hq(),
			"contatori azzerati persistono nel salvataggio")


# --- 8. Priorità di consegna: ordine, validazioni, consuntivo (v0.8.3) ----------

func _priorita_ordine_e_consuntivo(game) -> void:
	if game.start_new_game(4242) != OK:
		_check(false, "partita per il test priorità/consuntivo")
		return
	game.cash = 5000.0
	_check(game.buy_hq("hq_centro") and game.manage_hq("hq_centro", "buy_van") and game.manage_hq("hq_centro", "hire"),
			"sede, furgone e operatore pronti")
	_check(game.upgrade_hq("hq_centro") and game.manage_hq("hq_centro", "buy_van")
			and game.manage_hq("hq_centro", "hire"), "seconda squadra per completare entrambe le consegne")
	game.sign_agreement("gym")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("gym")
	game.sign_agreement("factory")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("factory")
	_check(game.delivery_priority("gym") == "normal" and game.delivery_priority("factory") == "normal",
			"priorità di default: normal")
	_check(game.delivery_priority("locazione_sconosciuta") == "normal", "id sconosciuto: default normal")
	_check(not game.set_delivery_priority("locazione_sconosciuta", "high"), "locazione sconosciuta rifiutata")
	_check(not game.set_delivery_priority("gym", "urgentissima"), "valore non ammesso rifiutato")
	_check(not game.set_delivery_priority("gym", "normal"), "ridondante: nessun cambio, nessun evento")
	_check(not game.set_delivery_priority("office", "high"), "senza distributore installato: rifiutato")
	# Piano di default: a parità di scorte vince l'ordine alfabetico (factory < gym).
	var cap: Dictionary = game.delivery_capacity(game.day)
	var stops: Array = cap["stops"]
	_check(stops.size() == 2 and String(stops[0]["id"]) == "factory" and String(stops[1]["id"]) == "gym",
			"senza priorità: più povere di scorte, a parità per id")
	# "high" su gym ribalta l'ordine: cambiano i clienti serviti.
	_check(game.set_delivery_priority("gym", "high"), "priorità alta impostata su Palestra")
	_check(game.delivery_priority("gym") == "high", "priorità letta da delivery_priority")
	cap = game.delivery_capacity(game.day)
	stops = cap["stops"]
	_check(stops.size() == 2 and String(stops[0]["id"]) == "gym" and String(stops[1]["id"]) == "factory",
			"priorità alta: Palestra servita prima della Fabbrica")
	# Il cliente ipotetico del preventivo conta come "normal".
	var cap_candidate: Dictionary = game.delivery_capacity(game.day, "mall")
	var found := false
	for customer in cap_candidate["customers"]:
		if String(customer["id"]) == "mall":
			found = true
			_check(String(customer["priority"]) == "normal", "cliente ipotetico del preventivo: normal")
	_check(found, "preventivo con candidate_id: locazione inclusa")
	# Giro reale: consuntivo, scorte addebitate e cassa.
	var water := float(GameData.product_by_id("water")["cost"])
	var cash_before: float = game.cash
	var hq_cost: float = game.hq_daily_cost()
	game.advance_day()
	var report: Dictionary = game.last_delivery_report
	_check(int(report.get("day", 0)) == game.day, "consuntivo del giorno corrente")
	_check((report.get("stops", []) as Array).size() == 2, "consuntivo: due soste reali")
	_check(String((report.get("stops", []) as Array)[0]["id"]) == "gym", "consuntivo: ordine segue la priorità")
	_check((report.get("missed", []) as Array).is_empty(), "consuntivo: nessun cliente scoperto")
	_check(is_equal_approx(float(report.get("stock_cost", -1.0)), 2.0 * GameData.MACHINE_CAPACITY * water),
			"consuntivo: costo reale %d × %.2f = %.2f" \
					% [2 * GameData.MACHINE_CAPACITY, water, 2.0 * GameData.MACHINE_CAPACITY * water])
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), GameData.MACHINE_CAPACITY * water),
			"Palestra: scorte addebitate %.2f" % (GameData.MACHINE_CAPACITY * water))
	_check(is_equal_approx(float(game.location_finances("factory")["stock_cost"]), GameData.MACHINE_CAPACITY * water),
			"Fabbrica: scorte addebitate %.2f" % (GameData.MACHINE_CAPACITY * water))
	var revenue := float(game.location_finances("gym")["revenue"]) \
			+ float(game.location_finances("factory")["revenue"])
	_check(is_equal_approx(cash_before - game.cash, float(report.get("cost", 0.0)) + hq_cost - revenue),
			"cassa: cala di scorte + costi sede, meno gli incassi del giorno")
	# Persistenza: il campo opzionale "priorita" finisce nel file, il
	# consuntivo no; al caricamento le priorità tornano, il report si svuota.
	_check(game.save_game() == OK, "salvataggio con priorità")
	var text := _read_file(SaveSystem.save_path)
	_check(text.find("\"priorita\"") != -1 and text.find("\"gym\":\"high\"") != -1,
			"priorità persistite nel file di salvataggio")
	_check(text.find("last_delivery_report") == -1, "il consuntivo non viene persistito")
	_check(game.load_saved_game() == OK, "ripresa della partita salvata")
	_check(game.delivery_priority("gym") == "high" and game.delivery_priority("factory") == "normal",
			"priorità ripristinate dal salvataggio")
	_check((game.last_delivery_report as Dictionary).is_empty(), "consuntivo svuotato dal caricamento")
	# Validazione snapshot: priorità invalida rifiutata, legacy (senza i campi
	# nuovi) ancora accettato — schema 2 con priorità opzionali.
	var snap: Dictionary = game._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK, "snapshot con priorità: valido")
	snap["priorita"]["gym"] = "urgentissima"
	_check(SaveSystem.validate_snapshot(snap) != OK, "valore priorità sconosciuto: snapshot rifiutato")
	snap["priorita"]["gym"] = "high"
	snap["hq_sites"][0]["machines"] = -1
	_check(SaveSystem.validate_snapshot(snap) != OK, "magazzino negativo: snapshot rifiutato")
	snap["hq_sites"][0]["machines"] = 0
	snap.erase("priorita")
	_check(SaveSystem.validate_snapshot(snap) == OK, "snapshot senza priorità: ancora valido")


# --- 9. Priorità: perdita concessione e nuova partita (v0.8.3) -------------------

func _priorita_perdita_e_nuova_partita(game) -> void:
	if game.start_new_game(99) != OK:
		_check(false, "partita per il test perdita concessione")
		return
	game.cash = 2000.0
	_check(game.buy_hq("hq_centro"), "sede acquistata")
	game.sign_agreement("gym")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("gym")
	_check(game.set_delivery_priority("gym", "high"), "priorità alta sulla Palestra")
	# Concessione persa: scaduta oltre la grazia => il distributore è rimosso.
	var c: Dictionary = game._location("gym")["concessione"]
	c["scaduta"] = true
	c["scade_al"] = game.day - GameData.GRACE_DAYS - 1
	game.advance_day()
	_check(game._location("gym")["machine"] == null and not bool(game._location("gym")["unlocked"]),
			"concessione persa: distributore rimosso")
	_check(game.delivery_priority("gym") == "normal", "priorità azzerata alla perdita della concessione")
	# Nuovo distributore sulla stessa locazione: riparte da "normal", nessuna eredità.
	game.cash = 2000.0
	game.sign_agreement("gym")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("gym")
	_check(game.delivery_priority("gym") == "normal", "il nuovo distributore non eredita la priorità")
	# Nuova partita: priorità e consuntivo azzerati.
	_check(game.set_delivery_priority("gym", "low"), "priorità low impostata")
	_check(game.delivery_priority("gym") == "low", "priorità low letta")
	if game.start_new_game(100) != OK:
		_check(false, "nuova partita per il reset")
		return
	_check(game.delivery_priorities.is_empty() and game.delivery_priority("gym") == "normal",
			"nuova partita: priorità azzerate")
	_check((game.last_delivery_report as Dictionary).is_empty(), "nuova partita: consuntivo vuoto")


# --- 10. Consuntivo: senza squadre, cassa bloccante, senza sede (v0.8.3) ---------

func _consuntivo_casi_limite(game) -> void:
	if game.start_new_game(55) != OK:
		_check(false, "partita per il test casi limite del consuntivo")
		return
	game.cash = 2000.0
	_check(game.buy_hq("hq_centro"), "sede senza squadre")
	game.sign_agreement("gym")
	game.hq_sites["hq_centro"]["machines"] += 1  # fixture: distributore pronto in magazzino (issue #21)
	game.buy_machine("gym")
	game.advance_day()
	var report: Dictionary = game.last_delivery_report
	_check(not report.is_empty() and int(report.get("day", 0)) == game.day,
			"consuntivo esposto anche senza squadre (sede presente)")
	var missed: Array = report.get("missed", [])
	_check((report.get("stops", []) as Array).is_empty() and missed.size() == 1 \
			and String(missed[0]["id"]) == "gym" and int(missed[0]["units"]) == GameData.MACHINE_CAPACITY \
			and String(missed[0]["reason"]) == game.MISS_REASON_NO_TEAM,
			"senza squadre: cliente scoperto con ragione 'nessuna squadra operativa'")
	_check(is_zero_approx(float(report.get("cost", -1.0))), "senza squadre: costo zero")
	# Squadra pronta ma cassa insufficiente: 0 consegne reali, tutte le unità
	# richieste scoperte con la ragione "cassa".
	_check(game.manage_hq("hq_centro", "buy_van") and game.manage_hq("hq_centro", "hire"), "squadra pronta")
	var cost := float(game.delivery_capacity(game.day + 1)["cost"])
	game.cash = cost - 0.01
	game.advance_day()
	report = game.last_delivery_report
	missed = report.get("missed", [])
	_check((report.get("stops", []) as Array).is_empty() and missed.size() == 1 \
			and int(missed[0]["units"]) == GameData.MACHINE_CAPACITY \
			and String(missed[0]["reason"]) == game.MISS_REASON_CASH,
			"cassa insufficiente: unità richieste scoperte, ragione 'cassa'")
	_check(is_zero_approx(float(report.get("cost", -1.0))), "cassa insufficiente: costo zero")
	_check(int(game._location("gym")["machine"]["stock"]) == 0, "cassa insufficiente: nessuna scorta consegnata")
	# Cassa esatta (scorte più trasporti): il giro parte e il
	# consuntivo è reale.
	cost = float(game.delivery_capacity(game.day + 1)["cost"])
	game.cash = cost
	game.advance_day()
	report = game.last_delivery_report
	_check((report.get("stops", []) as Array).size() == 1 \
			and (report.get("missed", []) as Array).is_empty() \
			and is_equal_approx(float(report.get("cost", 0.0)), cost),
			"con %.2f esatti il giro parte: consuntivo 1 sosta, €%.2f" \
					% [cost, cost])
	# Sede venduta: consuntivo svuotato subito e nei giorni senza sede.
	_check(game.sell_hq("hq_centro"), "sede venduta")
	_check((game.last_delivery_report as Dictionary).is_empty(), "vendita sede: consuntivo svuotato")
	game.advance_day()
	_check((game.last_delivery_report as Dictionary).is_empty(), "giorno senza sede: consuntivo vuoto")


# --- Helper ----------------------------------------------------------------------

func _count_log(game, text: String) -> int:
	var n := 0
	for line in game.log_lines:
		if String(line).contains(text):
			n += 1
	return n


func _read_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func _finish(original: String) -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var path := SaveSystem.save_path + String(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveSystem.save_path = original
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		_failures += 1
		push_error(message)
