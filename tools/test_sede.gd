extends SceneTree

const MAIN := preload("res://src/Main.tscn")
const MapView := preload("res://src/map/CityMap.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game = root.get_node("Game")
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_sede_%d.json" % OS.get_process_id()
	var app: MainApp = MAIN.instantiate()
	root.add_child(app)
	_check(game.hq_offer("hq_centro").is_empty(), "nessuna sede acquistabile nella mappa storica")
	app.seed_input.text = "12345"
	app._start_new_game()
	_check(game.world_version == 2, "nuova partita sulla città espansa")
	var map = app.city_map
	var camera = map.camera
	var sites: Array = map._layout.get("hq_sites", [])
	_check(sites.size() == GameData.HQ_SITES.size(), "tre lotti sede visibili nella mappa attiva")
	var districts: Array = map._layout["districts"]
	_check(districts.size() == 48, "impronta compatta verificata su tutti i 48 quartieri")
	for candidate in sites + districts:
		var tiles: Rect2 = candidate["rect"]
		var bounds := Rect2(tiles.position * MapData.TILE, tiles.size * MapData.TILE)
		var roof := MapView.compact_footprint(bounds, String(candidate["id"]))
		_check(bounds.encloses(roof) and roof.has_area() and roof.get_area() <= bounds.get_area() * 0.30,
				"edificio compatto nel lotto: " + String(candidate["id"]))
	for candidate in sites:
		var id := String(candidate["id"])
		_check(GameData.HQ_SITES.has(id), "lotto con offerta: " + id)
		var lot: Rect2 = candidate["rect"]
		# Anche il terreno libero vicino al bordo apre il lotto.
		var world := (lot.position + Vector2(1.0, 1.0)) * float(MapData.TILE)
		camera.position = world
		map._clamp_camera()
		map._handle_click(root.get_visible_rect().size / 2.0 + (world - camera.position) * camera.zoom.x)
		_check(app.modal_panel.visible and _button(app, "Acquista sede") != null, "clic apre il preventivo: " + id)
		app._hide_modal()

	game.cash = 100.0
	_check(not game.buy_hq("hq_centro") and game.hq_site_id.is_empty() and game.cash == 100.0, "fondi insufficienti senza addebiti")
	game.cash = 600.0
	app._on_hq_site_clicked("hq_quartiere")
	var buy := _button(app, "Acquista sede")
	if buy != null:
		buy.pressed.emit()
	_check(game.hq_site_id == "hq_quartiere" and game.cash == 200.0, "acquisto con addebito e una sola sede")
	_check(not game.buy_hq("hq_centro"), "secondo lotto non acquistabile")
	_check(is_zero_approx(game.hq_cost_7d()), "il prezzo d'acquisto non è costo operativo")
	_check(game.load_saved_game() == OK and game.hq_site_id == "hq_quartiere", "la sede acquistata persiste")
	app._hide_modal()
	game.advance_day()
	_check(game.cash == 192.0 and game.hq_cost_7d() == 8.0, "mantenimento giornaliero addebitato una volta")
	_check(is_equal_approx(float(game.location_finances("@sede")["maintenance"]), 8.0) \
			and is_equal_approx(float(game.location_finances("@sede")["net"]), -8.0), \
			"il conto della sede include il mantenimento nel margine")
	app._on_hq_site_clicked("hq_quartiere")
	var sell := _button(app, "Vendi sede")
	if sell != null:
		sell.pressed.emit()
	_check(game.hq_site_id == "hq_quartiere", "la vendita richiede conferma")
	var confirm := _button(app, "Conferma vendita")
	if confirm != null:
		confirm.pressed.emit()
	_check(game.hq_site_id.is_empty() and game.cash == 472.0, "rivendita al 70%")
	app._hide_modal()
	game.advance_day()
	_check(game.cash == 472.0 and game.hq_cost_7d() == 8.0, "la sede venduta non costa più, storico conservato")
	game.cash = 2000.0
	game.buy_hq("hq_centro")
	app._on_hq_site_clicked("hq_centro")
	var preview := _button(app, "Squadra e capacità consegne")
	_check(preview != null, "la sede acquistata apre la gestione della squadra")
	if preview != null:
		preview.pressed.emit()
		_check(_has_label(app, "Nessun distributore da rifornire"), "la capacità spiega perché non ci sono consegne")
		# Issue #25: il riepilogo squadra conta i tecnici e li assume/congeda
		# dal medesimo modal (assunzione → verifica → congedo, per non sporcare
		# i controlli successivi sulla cassa).
		_check(_has_label(app, "Tecnici 0/1"), "il riepilogo della squadra mostra i tecnici del Garage centrale")
		var tech_cash := float(game.cash)
		var hire_tech := _button(app, "Assumi tecnico")
		_check(hire_tech != null and not hire_tech.disabled, "si può assumere un tecnico dalla sede")
		if hire_tech != null:
			hire_tech.pressed.emit()
		_check(game.hq_technicians == 1 and is_equal_approx(game.cash, tech_cash - GameData.TECHNICIAN_HIRE_COST),
				"il tecnico si assume una volta sola e addebita il costo di assunzione")
		_check(_has_label(app, "tecnici €%.2f" % GameData.TECHNICIAN_WAGE),
				"la riga dei costi della sede include la componente tecnici")
		_check(_has_label(app, "€%.2f/giorno" % game.hq_daily_cost()),
				"il totale testuale dei costi coincide con hq_daily_cost()")
		var hire_tech_again := _button(app, "Assumi tecnico")
		_check(hire_tech_again != null and hire_tech_again.disabled,
				"il Garage centrale non può ospitare due tecnici")
		var dismiss_tech := _button(app, "Congeda tecnico")
		_check(dismiss_tech != null and not dismiss_tech.disabled,
				"con un tecnico in forza il congedo è disponibile")
		if dismiss_tech != null:
			dismiss_tech.pressed.emit()
		_check(game.hq_technicians == 0, "il tecnico si congeda dalla sede")
		var back := _button(app, "Torna alla sede")
		_check(back != null, "si può tornare alla sede dalla squadra")
		if back != null:
			back.pressed.emit()
	game.sign_agreement("gym")
	game.manage_warehouse("buy")  # issue #21: distributore pronto in magazzino
	game.buy_machine("gym")
	app._on_hq_site_clicked("hq_centro")
	preview = _button(app, "Squadra e capacità consegne")
	_check(preview != null, "il pannello si riapre dopo aver installato un distributore")
	if preview != null:
		var before: Dictionary = game._build_snapshot()
		preview.pressed.emit()
		_check(_has_label(app, "Palestra") and _has_label(app, "0/1 clienti coperti"), "la sede senza squadra segnala il cliente scoperto")
		_check(game._build_snapshot() == before, "aprire la gestione non modifica la partita")
		for action in ["Compra furgone", "Assumi operatore"]:
			var button := _button(app, action)
			_check(button != null and not button.disabled, "azione sede disponibile: " + action)
			if button != null:
				button.pressed.emit()
		_check(_has_label(app, "1/1 clienti coperti") and _has_label(app, "stipendi €14.00"),
				"una squadra copre la Palestra e la sede mostra lo stipendio")
		var more := _button(app, "Compra furgone")
		_check(more != null and more.disabled, "il garage centrale non può ospitare due furgoni")
		var legacy: Dictionary = game._build_snapshot()
		legacy.erase("hq_staff")
		legacy.erase("hq_vehicles")
		_check(SaveSystem.validate_snapshot(legacy) == OK, "il salvataggio senza squadra resta compatibile")
		legacy["hq_vehicles"] = 2
		_check(SaveSystem.validate_snapshot(legacy) == ERR_FILE_CORRUPT, "salvataggio respinto se supera i posti della sede")
		app._on_district_clicked("office")
		_check(_has_label(app, "da 1/1 a 2/2 clienti"), "il contratto mostra come cambia la copertura con un nuovo distributore")
	app._hide_modal()
	app._on_machine_clicked("gym")
	var priority_found := false
	for node in app.panel.find_children("*", "OptionButton", true, false):
		var opt := node as OptionButton
		if opt.item_count == 3 and opt.get_item_text(0) == "Priorità alta":
			priority_found = true
			opt.item_selected.emit(0)
			break
	_check(priority_found and game.delivery_priority("gym") == "high", "la priorità si cambia dalla scheda del cliente")
	app._hide_panel()
	game.advance_day()
	app._on_hq_site_clicked("hq_centro")
	var report_button := _button(app, "Squadra e capacità consegne")
	if report_button != null:
		report_button.pressed.emit()
	_check(_has_label(app, "ULTIME CONSEGNE") \
			and _has_label(app, "Palestra · Consegnate %d" % GameData.MACHINE_CAPACITY),
			"la sede mostra quanto il furgone ha consegnato davvero")

	app._hide_modal()
	game.cash = 3000.0
	game.sign_agreement("office")
	app._on_hq_site_clicked("hq_centro")
	var warehouse := _button(app, "Magazzino distributori")
	_check(warehouse != null, "la sede apre il magazzino distributori")
	if warehouse != null:
		warehouse.pressed.emit()
		var purchase := _button(app, "Compra distributore")
		if purchase != null:
			var cash_before := float(game.cash)
			purchase.pressed.emit()
			_check(game.hq_machines == 1 and is_equal_approx(game.cash, cash_before - GameData.MACHINE_COST),
					"l'acquisto anticipato aggiunge un distributore e addebita il prezzo una volta")
			_check(game.load_saved_game() == OK and game.hq_machines == 1, "il magazzino sopravvive al caricamento")
			var install := _button(app, "Installa: Ufficio")
			if install != null:
				install.pressed.emit()
			_check(game.hq_machines == 0 and game._location("office")["machine"] != null
					and is_equal_approx(game.cash, cash_before - GameData.MACHINE_COST),
					"l'installazione usa la macchina a magazzino e non addebita un secondo acquisto")
			_check(game.manage_warehouse("buy") and game.manage_warehouse("buy")
					and not game.manage_warehouse("buy"), "il magazzino rispetta la capienza del garage")
			var full: Dictionary = game._build_snapshot()
			full["hq_machines"] = 3
			_check(SaveSystem.validate_snapshot(full) == ERR_FILE_CORRUPT, "il salvataggio non può superare i posti magazzino")
			var full_cash := float(game.cash)
			_check(game.manage_warehouse("sell")
					and is_equal_approx(game.cash, full_cash + GameData.MACHINE_WAREHOUSE_RESALE),
					"la rivendita di una macchina inutilizzata restituisce il valore dichiarato")
			# Issue #25: assunto poco fa, il tecnico resta FUORI dal resale
			# della sede (che conta solo lotto, furgoni e macchine) e viene
			# azzerato dalla vendita.
			var tech_cash_before := float(game.cash)
			_check(game.manage_hq("hire_tech") and game.hq_technicians == 1
					and is_equal_approx(game.cash, tech_cash_before - GameData.TECHNICIAN_HIRE_COST),
					"il tecnico assunto prima della vendita addebita il costo di assunzione")
			var cash_before_sale := float(game.cash)
			var site_resale := float(GameData.HQ_SITES["hq_centro"]["price"]) * GameData.HQ_RESALE_FRACTION \
					+ GameData.VEHICLE_RESALE + GameData.MACHINE_WAREHOUSE_RESALE
			_check(game.sell_hq("hq_centro") and game.hq_machines == 0
					and is_equal_approx(game.cash, cash_before_sale + site_resale)
					and game._location("office")["machine"] != null,
					"vendere la sede liquida il magazzino senza rimuovere i distributori installati")
			_check(game.hq_technicians == 0,
					"la vendita della sede azzera i tecnici senza includerli nel resale (issue #25)")
		else:
			_check(false, "azione per acquistare un distributore dal magazzino")
	_check_starter_budget(game)
	_check_transfer_ui(app, game)
	_check_operatori_senza_furgone(app, game)
	for suffix in ["", ".tmp", ".bak"]:
		var path := SaveSystem.save_path + String(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveSystem.save_path = original
	app.queue_free()
	await process_frame
	quit(1 if _failures else 0)


func _check_starter_budget(game: Node) -> void:
	_check(game.start_new_game(12345) == OK and is_equal_approx(game.cash, 1200.0),
			"nuova partita con €1.200 senza cassa aggiunta")
	_check(game.buy_hq("hq_centro") and game.manage_hq("buy_van") and game.manage_hq("hire"),
			"il budget iniziale paga sede, furgone e operatore")
	game.sign_agreement("gym")
	_check(game.manage_warehouse("buy"), "il budget paga il primo distributore dopo l'accordo")
	game.buy_machine("gym")
	# 1200 − sede 180 − furgone 180 − operatore 25 − patto Palestra 210 − distributore 250 = 355.
	_check(game._location("gym")["machine"] != null and is_equal_approx(game.cash, 355.0),
			"distributore installato e €355 disponibili prima del giro")
	game.advance_day()
	# 355 − scorte al costo del giorno − (sede 9 + furgone 4 + stipendio 14),
	# più le vendite del giorno: la cassa resta sopra il minimo.
	var water_cost := snappedf(GameData.MACHINE_CAPACITY * 0.25 * float(game.event_modifiers()["cost_mult"]), 0.01)
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), water_cost)
			and is_equal_approx(game.hq_cost_7d(), 27.0) and game.cash >= 355.0 - water_cost - 27.0,
			"il budget copre rifornimento automatico d'acqua e costi del primo giorno")


# Issue #44: trasferimento sede dal modal del lotto (riepilogo con permuta e
# conguaglio/rimborso, blocco verso sedi più piccole con elenco eccedenze,
# conferma in due passaggi, conservazione di flotta/personale/tecnici/magazzino).
func _check_transfer_ui(app: MainApp, game: Node) -> void:
	game.start_new_game(12345)
	game.cash = 5000.0
	_check(game.buy_hq("hq_periferia"), "fixture trasferimento: sede periferica acquistata")
	for i in range(3):
		game.manage_hq("buy_van")
	for i in range(3):
		game.manage_hq("hire")
	_check(not game.manage_hq("hire"), "Capannone periferico: niente più operatori dei furgoni (issue #48)")
	for i in range(3):
		game.manage_hq("hire_tech")
	for i in range(6):
		game.manage_warehouse("buy")
	app._on_hq_site_clicked("hq_centro")
	_check(_has_label(app, "Trasferisci qui la sede"),
			"il lotto libero propone il trasferimento della sede (issue #44)")
	_check(_has_label(app, "Permuta Capannone periferico (70%): €336.00 · Nuova sede: €180.00 · Rimborso a tuo favore: €156.00"),
			"il riepilogo mostra permuta e rimborso (issue #44)")
	_check(_has_label(app, "Per trasferire qui riduci prima: 2 furgoni, 2 operatori, 2 tecnici, 4 distributori in magazzino"),
			"il blocco verso una sede più piccola elenca le eccedenze (issue #44)")
	var blocked := _button(app, "Trasferisci sede qui")
	_check(blocked != null and blocked.disabled,
			"verso una sede più piccola il trasferimento è disabilitato (issue #44)")
	_check(game.hq_site_id == "hq_periferia", "il blocco non trasferisce la sede (issue #44)")
	app._hide_modal()
	# Riduce entro i limiti del Garage centrale (1 furgone, 1 operatore, 1 tecnico, 2 magazzino).
	game.manage_hq("sell_van")
	game.manage_hq("sell_van")
	game.manage_hq("dismiss")
	game.manage_hq("dismiss")
	game.manage_hq("dismiss_tech")
	game.manage_hq("dismiss_tech")
	for i in range(4):
		game.manage_warehouse("sell")
	app._on_hq_site_clicked("hq_centro")
	var go := _button(app, "Trasferisci sede qui")
	_check(go != null and not go.disabled, "ridotte le eccedenze il trasferimento si abilita (issue #44)")
	if go != null:
		go.pressed.emit()
	_check(_has_label(app, "Conferma trasferimento sede") and _button(app, "Conferma trasferimento") != null,
			"il trasferimento richiede conferma (issue #44)")
	var cancel := _button(app, "Annulla")
	if cancel != null:
		cancel.pressed.emit()
	_check(game.hq_site_id == "hq_periferia" and _button(app, "Trasferisci sede qui") != null,
			"annullare non trasferisce la sede (issue #44)")
	go = _button(app, "Trasferisci sede qui")
	if go != null:
		go.pressed.emit()
	var cash_before := float(game.cash)
	var confirm := _button(app, "Conferma trasferimento")
	if confirm != null:
		confirm.pressed.emit()
	_check(game.hq_site_id == "hq_centro" and is_equal_approx(game.cash, cash_before + 156.0),
			"il trasferimento verso una sede più piccola accredita il rimborso (issue #44)")
	_check(game.hq_vehicles == 1 and game.hq_staff == 1 and game.hq_technicians == 1 and game.hq_machines == 2,
			"il trasferimento conserva flotta, personale, tecnici e magazzino (issue #44)")
	_check(_has_label(app, "La tua sede"), "dopo il trasferimento il lotto è la sede attuale (issue #44)")
	# Upgrade Garage → Quartiere: conguaglio 400 − 126 = 274.
	app._hide_modal()
	game.cash = 1000.0
	app._on_hq_site_clicked("hq_quartiere")
	_check(_has_label(app, "Permuta Garage centrale (70%): €126.00 · Nuova sede: €400.00 · Conguaglio da pagare: €274.00"),
			"il riepilogo mostra il conguaglio (issue #44)")
	var up := _button(app, "Trasferisci sede qui")
	_check(up != null and not up.disabled, "si può salire a una sede più grande (issue #44)")
	if up != null:
		up.pressed.emit()
	confirm = _button(app, "Conferma trasferimento")
	var cash_up := float(game.cash)
	if confirm != null:
		confirm.pressed.emit()
	_check(game.hq_site_id == "hq_quartiere" and is_equal_approx(game.cash, cash_up - 274.0),
			"il trasferimento addebita il conguaglio (issue #44)")
	_check(game.hq_vehicles == 1 and game.hq_staff == 1 and game.hq_technicians == 1 and game.hq_machines == 2,
			"l'upgrade conserva flotta, personale, tecnici e magazzino (issue #44)")
	_check(not bool(game.hq_offer("hq_centro")["owned"]) and not bool(game.hq_offer("hq_centro")["can_buy"]),
			"il vecchio lotto torna libero ma non acquistabile finché si possiede una sede (issue #44)")
	# Conguaglio non coperto dalla cassa: pulsante disabilitato e motivo chiaro.
	app._hide_modal()
	game.cash = 100.0
	app._on_hq_site_clicked("hq_periferia")
	var due_up := 480.0 - 400.0 * GameData.HQ_RESALE_FRACTION
	_check(_has_label(app, "Ti mancano €%.2f per il conguaglio." % (due_up - 100.0)),
			"con cassa insufficiente il modal dice quanto manca per il conguaglio (issue #44)")
	var poor := _button(app, "Trasferisci sede qui")
	_check(poor != null and poor.disabled and game.hq_site_id == "hq_quartiere",
			"conguaglio non coperto: trasferimento disabilitato e sede invariata (issue #44)")
	app._hide_modal()


# Issue #48: nessun operatore senza furgone (dati coerenti, assunzione bloccata
# senza un furgone libero, motivo mostrato in «Squadra e capacità consegne»).
func _check_operatori_senza_furgone(app: MainApp, game: Node) -> void:
	var coerenti := true
	for sid in GameData.HQ_SITES:
		var site: Dictionary = GameData.HQ_SITES[sid]
		if int(site["staff"]) > int(site["vehicles"]):
			coerenti = false
	_check(coerenti, "dati delle sedi coerenti: operatori ≤ furgoni (issue #48)")
	_check(int(GameData.HQ_SITES["hq_periferia"]["staff"]) == 3,
			"Capannone periferico: 3 operatori come i 3 furgoni (issue #48)")
	game.start_new_game(12345)
	game.cash = 5000.0
	_check(game.buy_hq("hq_periferia"), "fixture regola operatori/furgoni: Capannone periferico")
	_check(not game.manage_hq("hire") and game.hq_staff == 0,
			"senza furgoni non si assume un operatore (issue #48)")
	_check(game.manage_hq("buy_van") and game.manage_hq("hire"),
			"con un furgone si assume un operatore (issue #48)")
	_check(not game.manage_hq("hire") and game.hq_staff == 1,
			"niente secondo operatore senza un secondo furgone (issue #48)")
	app._on_hq_site_clicked("hq_periferia")
	var team := _button(app, "Squadra e capacità consegne")
	_check(team != null, "fixture: la sede apre Squadra e capacità consegne")
	if team != null:
		team.pressed.emit()
		var hire_btn := _button(app, "Assumi operatore")
		_check(hire_btn != null and hire_btn.disabled,
				"pulsante Assumi operatore disabilitato senza furgone libero (issue #48)")
		_check(_has_label(app, "Per assumere un altro operatore serve prima un furgone."),
				"la sede spiega perché non si può assumere (issue #48)")
		var buy_van_btn := _button(app, "Compra furgone")
		_check(buy_van_btn != null and not buy_van_btn.disabled,
				"si può comprare un altro furgone (issue #48)")
		if buy_van_btn != null:
			buy_van_btn.pressed.emit()
		hire_btn = _button(app, "Assumi operatore")
		_check(hire_btn != null and not hire_btn.disabled,
				"con il secondo furgone si può assumere un altro operatore (issue #48)")
	app._hide_modal()


func _button(app: MainApp, text: String) -> Button:
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text.begins_with(text):
			return button
	return null


func _has_label(app: MainApp, text: String) -> bool:
	for node in app.modal_panel.find_children("*", "Label", true, false):
		if (node as Label).text.contains(text):
			return true
	return false


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		_failures += 1
		push_error(message)
