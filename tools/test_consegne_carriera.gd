extends SceneTree

# Verifica che la carriera usi la CAPACITÀ AGGREGATA delle squadre di consegna
# (furgoni + operatori) al posto dei percorsi stradali:
#  1. sede senza squadre: capacità zero, nessun giro, nessun costo scorte;
#  2. un furgone senza operatore non forma squadre e non consegna;
#  3. acquisti in sede: preview, limiti del lotto, rivendita furgone,
#     congedo gratuito e costo giornaliero (mantenimento + furgone + stipendio);
#  4. capacità massima di una squadra (80 pezzi, 4 stop) e saturazione:
#     due distributori da 40 coperti, uno scoperto;
#  5. costo scorte esatto con prodotto costoso, nessun costo percorso e
#     blocco del giro se la cassa non basta (con boundary esatta);
#  6. salvataggio dei contatori sede (hq_vehicles/hq_staff) e vendita della
#     sede con azzeramento contatori e distributori che restano attivi.
#
# La carriera NON usa più delivery_config()/simulate_delivery() (quelli sono
# la prova stradale del laboratorio): qui si verifica delivery_capacity() e
# il giro automatico di advance_day().
#
# Eseguire con: godot --headless --path . --script tools/test_consegne_carriera.gd
# Percorso di salvataggio ISOLATO (univoco per run) con pulizia finale di
# principale/.tmp/.bak (il backup di test non tocca i dati del giocatore).

var _failures := 0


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
	_check(game.world_version == 2, "partita sulla città espansa")
	_sede_senza_squadre(game)
	_furgone_senza_operatore(game)
	_acquisti_e_stipendi(game)
	_saturazione(game)
	_costo_scorte(game)
	_blocco_cassa(game)
	_salvataggio_e_vendita(game)
	_finish(original)


# --- 1. Sede senza squadre -----------------------------------------------------

func _sede_senza_squadre(game) -> void:
	_check(not game.manage_hq("buy_van"), "senza sede non si comprano furgoni")
	_check(not game.manage_hq("hire"), "senza sede non si assumono operatori")
	_check(is_zero_approx(game.hq_daily_cost()), "senza sede nessun costo giornaliero")
	_check(game.buy_hq("hq_centro"), "sede acquistata")
	_check(is_equal_approx(game.cash, 600.0 - 330.0), "acquisto sede addebitato 330.00")
	_check(game.hq_vehicles == 0 and game.hq_staff == 0, "sede senza furgoni né operatori")
	_check(is_equal_approx(game.hq_daily_cost(), 11.0), "mantenimento base della sede 11.00/giorno")
	# Distributore attivo ma senza squadre: capacità zero e nessun rifornimento.
	game.cash = 2000.0
	game.sign_agreement("gym")
	game.buy_machine("gym")
	_check(int(game._location("gym")["machine"]["stock"]) == 0, "distributore aperto con scorte a zero")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 0 and int(cap["max_units"]) == 0 and int(cap["max_stops"]) == 0,
			"sede senza squadre: capacità zero")
	_check(int(cap["requested"]) == 1 and int(cap["needed"]) == 40, "Palestra richiesta: 40 unità")
	_check((cap["stops"] as Array).is_empty(), "senza squadre nessuna fermata")
	_check(int((cap["missed"] as Array)[0]["units"]) == 40, "Palestra resta scoperta (40 unità)")
	_check(int(cap["units"]) == 0 and is_zero_approx(float(cap["cost"])), "nessuna unità e nessun costo")
	var deliveries_before := _count_log(game, "Consegna automatica")
	var stock_cost_before := float(game.location_finances("gym")["stock_cost"])
	game.advance_day()
	_check(is_equal_approx(game.hq_cost_7d(), 11.0), "giorno 2: mantenimento sede addebitato 11.00")
	_check(_count_log(game, "Consegna automatica") == deliveries_before, "senza squadre il giorno non consegna")
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), stock_cost_before),
			"senza squadre nessuna scorta addebitata")


# --- 2. Un furgone senza operatore non consegna ---------------------------------

func _furgone_senza_operatore(game) -> void:
	game.cash = 2000.0
	_check(game.manage_hq("buy_van"), "furgone acquistato")
	_check(game.hq_vehicles == 1 and game.hq_staff == 0, "un furgone, nessun operatore")
	_check(is_equal_approx(game.hq_daily_cost(), 11.0 + GameData.VEHICLE_UPKEEP),
			"costo giornaliero con un furgone: mantenimento + furgone")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 0, "il furgone senza operatore non forma squadre")
	_check((cap["stops"] as Array).is_empty(), "senza operatori nessuna fermata")
	var deliveries_before := _count_log(game, "Consegna automatica")
	var hq_cost_before: float = game.hq_cost_7d()
	game.advance_day()
	_check(_count_log(game, "Consegna automatica") == deliveries_before,
			"un furgone senza operatore non consegna")
	_check(is_equal_approx(game.hq_cost_7d() - hq_cost_before, 11.0 + GameData.VEHICLE_UPKEEP),
			"giorno 3: addebitato mantenimento + furgone")


# --- 3. Acquisti, preview, limiti, stipendi ------------------------------------

func _acquisti_e_stipendi(game) -> void:
	var cash_before: float = game.cash
	_check(game.manage_hq("hire", true), "assunzione verificabile in preview")
	_check(game.hq_staff == 0 and is_equal_approx(game.cash, cash_before),
			"la preview non muta contatori né cassa")
	_check(game.manage_hq("sell_van", true), "vendita furgone verificabile in preview")
	_check(game.hq_vehicles == 1, "la preview non vende il furgone")
	_check(not game.manage_hq("buy_van", true), "limite del lotto: un solo furgone al Garage centrale")
	_check(game.manage_hq("hire"), "operatore assunto")
	_check(game.hq_staff == 1 and is_equal_approx(game.cash, cash_before - GameData.STAFF_HIRE_COST),
			"costo di assunzione addebitato 25.00")
	_check(not game.manage_hq("hire"), "limite del lotto: un solo operatore")
	_check(is_equal_approx(game.hq_daily_cost(), 11.0 + GameData.VEHICLE_UPKEEP + GameData.STAFF_WAGE),
			"costo giornaliero: mantenimento + furgone + stipendio")
	_check(game.manage_hq("sell_van"), "furgone venduto")
	_check(game.hq_vehicles == 0 and is_equal_approx(game.cash, cash_before - GameData.STAFF_HIRE_COST + GameData.VEHICLE_RESALE),
			"rivendita furgone 126.00")
	_check(not game.manage_hq("sell_van"), "nessun furgone da vendere")
	_check(game.manage_hq("dismiss"), "operatore congedato senza costo")
	_check(game.hq_staff == 0 and is_equal_approx(game.cash, cash_before - GameData.STAFF_HIRE_COST + GameData.VEHICLE_RESALE),
			"il congedo non rimborsa nulla")
	_check(not game.manage_hq("dismiss"), "nessun operatore da congedare")
	_check(not game.manage_hq("azione_sconosciuta"), "azione sconosciuta rifiutata")
	game.cash = 10.0
	_check(not game.manage_hq("buy_van") and not game.manage_hq("hire"), "cassa insufficiente: nessun acquisto")
	_check(game.hq_vehicles == 0 and game.hq_staff == 0 and is_equal_approx(game.cash, 10.0),
			"senza fondi contatori e cassa intatti")
	game.cash = 2000.0
	_check(game.manage_hq("buy_van") and game.manage_hq("hire"), "squadra completa: un furgone e un operatore")
	_check(game.hq_vehicles == 1 and game.hq_staff == 1, "una squadra operativa")


# --- 4. Capacità massima e saturazione ------------------------------------------

func _saturazione(game) -> void:
	game.submit_bid("station", game.rival_bid("station"))
	game.buy_machine("station")
	game.sign_agreement("supermarket")
	game.buy_machine("supermarket")
	_check(game._location("station")["machine"] != null \
			and game._location("supermarket")["machine"] != null, "tre distributori aperti")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["teams"]) == 1, "una squadra (un furgone, un operatore)")
	_check(int(cap["max_units"]) == GameData.VEHICLE_CAPACITY, "capacità massima: 80 pezzi per squadra")
	_check(int(cap["max_stops"]) == GameData.VEHICLE_STOPS, "capacità massima: 4 stop per squadra")
	_check(int(cap["requested"]) == 3 and int(cap["needed"]) == 3 * GameData.MACHINE_CAPACITY,
			"tre distributori chiedono 120 unità")
	var stops: Array = cap["stops"]
	var missed: Array = cap["missed"]
	_check(stops.size() == 2, "80 pezzi saturano esattamente due distributori da 40")
	_check(int(stops[0]["units"]) == 40 and int(stops[1]["units"]) == 40, "due fermate piene da 40")
	_check(String(stops[0]["id"]) == "gym" and String(stops[1]["id"]) == "station",
			"priorità: più povere prima, a parità di scorte per id")
	_check(missed.size() == 1 and int(missed[0]["units"]) == 40 \
			and String(missed[0]["name"]) == "Supermercato", "il terzo distributore resta scoperto")
	_check(int(cap["units"]) == 80, "unità consegnabili: 80")
	_check(is_equal_approx(float(cap["cost"]), 80.0 * float(GameData.product_by_id("water")["cost"])),
			"costo del piano: solo scorte (acqua 0.25/unità)")
	_check(not cap.has("travel_cost"), "nessun costo percorso nel piano di carriera")


# --- 5. Costo scorte esatto, nessun costo percorso -------------------------------

func _costo_scorte(game) -> void:
	for loc_id in ["gym", "station", "supermarket"]:
		game.set_product(loc_id, "sandwich")
	var sandwich := GameData.product_by_id("sandwich")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(is_equal_approx(float(cap["cost"]), 80.0 * float(sandwich["cost"])),
			"costo scorte esatto con prodotto costoso: 80 × 1.20 = 96.00")
	game.cash = 500.0
	var gym_cost := float(game.location_finances("gym")["stock_cost"])
	var station_cost := float(game.location_finances("station")["stock_cost"])
	var market_cost := float(game.location_finances("supermarket")["stock_cost"])
	var hq_cost: float = game.hq_cost_7d()
	var hq_stock: float = game.hq_delivery_cost_7d()
	var deliveries_before := _count_log(game, "Consegna automatica")
	game.advance_day()
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]) - gym_cost,
			40.0 * float(sandwich["cost"])), "Palestra: scorte addebitate 48.00")
	_check(is_equal_approx(float(game.location_finances("station")["stock_cost"]) - station_cost,
			40.0 * float(sandwich["cost"])), "Stazione: scorte addebitate 48.00")
	_check(is_zero_approx(float(game.location_finances("supermarket")["stock_cost"]) - market_cost),
			"Supermercato scoperto: nessuna scorta addebitata")
	_check(is_equal_approx(game.hq_cost_7d() - hq_cost, game.hq_daily_cost()),
			"giorno 4: mantenimento + furgone + stipendio addebitati")
	_check(is_zero_approx(game.hq_delivery_cost_7d() - hq_stock),
			"nessun costo percorso nel conto sede")
	_check(_count_log(game, "Consegna automatica") == deliveries_before + 2, "due consegne nel registro")
	_check(_count_log(game, "non coperti del tutto") > 0, "il registro segnala il distributore scoperto")


# --- 6. Blocco se la cassa non basta ---------------------------------------------

func _blocco_cassa(game) -> void:
	if game.start_new_game(777) != OK:
		_check(false, "partita di ripartenza per il test del blocco cassa")
		return
	game.cash = 2000.0
	_check(game.buy_hq("hq_centro") and game.manage_hq("buy_van") and game.manage_hq("hire"),
			"sede, furgone e operatore pronti")
	game.sign_agreement("gym")
	game.buy_machine("gym")
	game.set_product("gym", "sandwich")
	var cap: Dictionary = game.delivery_capacity(game.day)
	_check(int(cap["units"]) == 40 and is_equal_approx(float(cap["cost"]), 48.0),
			"piano del giorno: 40 panini da 1.20 = 48.00")
	var cash_before: float = game.cash
	game.cash = 47.99
	var deliveries_before := _count_log(game, "Consegna automatica")
	game.advance_day()
	_check(int(game._location("gym")["machine"]["stock"]) == 0, "cassa insufficiente: nessuna unità consegnata")
	_check(is_zero_approx(float(game.location_finances("gym")["stock_cost"])),
			"cassa insufficiente: nessuna scorta addebitata")
	_check(_count_log(game, "Consegna automatica") == deliveries_before,
			"cassa insufficiente: nessun giro nel registro")
	_check(_count_log(game, "Consegne sospese") == 1, "il registro spiega il blocco per cassa")
	_check(is_equal_approx(game.cash, 47.99 - game.hq_daily_cost()),
			"giornata bloccata: la cassa cala solo dei costi sede (18.99)")
	# Boundary esatta: con 48.00 il giro parte.
	game.cash = 48.0
	game.advance_day()
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), 48.0),
			"con 48.00 esatti le scorte partono (addebito 48.00)")
	_check(_count_log(game, "Consegna automatica a Palestra: +40 unità (-€48.00)") == 1,
			"consegna esatta nel registro")


# --- 7. Salvataggio contatori e vendita sede --------------------------------------

func _salvataggio_e_vendita(game) -> void:
	_check(game.hq_vehicles == 1 and game.hq_staff == 1, "contatori sede: un furgone, un operatore")
	_check(game.save_game() == OK, "salvataggio esplicito")
	var text := _read_file(SaveSystem.save_path)
	_check(text.find("\"hq_vehicles\":1") != -1, "furgoni persistiti nel file di salvataggio")
	_check(text.find("\"hq_staff\":1") != -1, "operatori persistiti nel file di salvataggio")
	_check(game.load_saved_game() == OK, "ripresa della partita salvata")
	_check(game.hq_vehicles == 1 and game.hq_staff == 1 and game.hq_site_id == "hq_centro",
			"contatori e sede ripristinati dal salvataggio")
	# I contatori non possono superare i posti del lotto sede.
	var snap: Dictionary = game._build_snapshot()
	_check(SaveSystem.validate_snapshot(snap) == OK, "snapshot con contatori nei limiti: valido")
	snap["hq_vehicles"] = 2
	_check(SaveSystem.validate_snapshot(snap) != OK, "furgoni oltre i posti del lotto: snapshot rifiutato")
	snap["hq_vehicles"] = 1
	snap["hq_staff"] = 2
	_check(SaveSystem.validate_snapshot(snap) != OK, "operatori oltre i posti del lotto: snapshot rifiutato")
	snap["hq_staff"] = -1
	_check(SaveSystem.validate_snapshot(snap) != OK, "contatori negativi: snapshot rifiutato")
	# Vendita sede: rivendita al 70% più il furgone, contatori azzerati.
	var cash_before: float = game.cash
	_check(game.sell_hq("hq_centro"), "sede venduta")
	_check(game.hq_site_id.is_empty() and game.hq_vehicles == 0 and game.hq_staff == 0,
			"vendita: sede e contatori azzerati")
	var expected := snappedf(330.0 * GameData.HQ_RESALE_FRACTION, 0.01) + GameData.VEHICLE_RESALE
	_check(is_equal_approx(game.cash, cash_before + expected), "rivendita sede: 357.00 (70% + furgone)")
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
	_check(game.hq_vehicles == 0 and game.hq_staff == 0 and game.hq_site_id.is_empty(),
			"contatori azzerati persistono nel salvataggio")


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
