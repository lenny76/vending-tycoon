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
	_check(game.world_version == GameData.LATEST_WORLD, "nuova partita sulla città procedurale v5")
	var map = app.city_map
	var camera = map.camera
	var sites: Array = map._layout.get("hq_sites", [])
	_check(sites.size() == 12 and sites.size() == GameData.hq_sites_for_world(game.world_version).size(),
			"dodici lotti sede visibili nella mappa attiva")
	var districts: Array = map._layout["districts"]
	_check(districts.size() == 72, "impronta compatta verificata su tutti i 72 quartieri")
	for candidate in sites + districts:
		var tiles: Rect2 = candidate["rect"]
		var bounds := Rect2(tiles.position * MapData.TILE, tiles.size * MapData.TILE)
		var roof := MapView.compact_footprint(bounds, String(candidate["id"]))
		_check(bounds.encloses(roof) and roof.has_area() and roof.get_area() <= bounds.get_area() * 0.30,
				"edificio compatto nel lotto: " + String(candidate["id"]))
	for candidate in sites:
		var id := String(candidate["id"])
		_check(GameData.hq_sites_for_world(game.world_version).has(id), "lotto con offerta: " + id)
		var lot: Rect2 = candidate["rect"]
		# Anche il terreno libero vicino al bordo apre il lotto.
		var world := (lot.position + Vector2(1.0, 1.0)) * float(MapData.TILE)
		camera.position = world
		map._clamp_camera()
		map._handle_click(root.get_visible_rect().size / 2.0 + (world - camera.position) * camera.zoom.x)
		_check(app.modal_panel.visible and _button(app, "Acquista sede") != null, "clic apre il preventivo: " + id)
		app._hide_modal()

	game.cash = 100.0
	app._on_hq_site_clicked("hq_centro")
	var poor := _button(app, "Acquista sede")
	_check(poor != null and poor.disabled and _has_label(app, "Ti mancano €80.00"), "cassa insufficiente spiegata nel preventivo")
	_check(not game.buy_hq("hq_centro") and not game.has_hq() and game.cash == 100.0, "fondi insufficienti senza addebiti")
	game.cash = 600.0
	app._on_hq_site_clicked("hq_quartiere")
	var buy := _button(app, "Acquista sede")
	if buy != null:
		buy.pressed.emit()
	_check(game.owned_hq_ids() == ["hq_quartiere"] and game.cash == 420.0, "acquisto con addebito di €180")
	_check(not game.buy_hq("hq_quartiere"), "non si può riacquistare un lotto già posseduto")
	_check(is_zero_approx(game.hq_cost_7d()), "il prezzo d'acquisto non è costo operativo")
	_check(game.load_saved_game() == OK and game.owned_hq_ids() == ["hq_quartiere"], "la sede acquistata persiste")
	app._hide_modal()
	game.advance_day()
	_check(game.cash == 414.0 and game.hq_cost_7d() == 6.0, "mantenimento giornaliero addebitato una volta")
	_check(is_equal_approx(float(game.location_finances("@sede")["maintenance"]), 6.0) \
			and is_equal_approx(float(game.location_finances("@sede")["net"]), -6.0), \
			"il conto della sede include il mantenimento nel margine")
	app._on_hq_site_clicked("hq_quartiere")
	var sell := _button(app, "Vendi sede")
	if sell != null:
		sell.pressed.emit()
	_check(game.owned_hq_ids() == ["hq_quartiere"] and _has_label(app, "È l’ultima sede"), "la vendita richiede conferma e segnala l'ultima sede")
	var confirm := _button(app, "Conferma vendita")
	if confirm != null:
		confirm.pressed.emit()
	_check(not game.has_hq() and game.cash == 540.0, "rivendita al 70%")
	app._hide_modal()
	game.advance_day()
	_check(game.cash == 540.0 and game.hq_cost_7d() == 6.0, "la sede venduta non costa più, storico conservato")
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
		_check(_resource(game, "technicians") == 1 and is_equal_approx(game.cash, tech_cash - GameData.TECHNICIAN_HIRE_COST),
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
		_check(_resource(game, "technicians") == 0, "il tecnico si congeda dalla sede")
		var back := _button(app, "Torna alla sede")
		_check(back != null, "si può tornare alla sede dalla squadra")
		if back != null:
			back.pressed.emit()
	game.sign_agreement("gym")
	game.manage_warehouse("hq_centro", "buy")  # issue #21: distributore pronto in magazzino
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
		var saved: Dictionary = game._build_snapshot()
		_check(SaveSystem.validate_snapshot(saved) == OK, "il salvataggio con squadra è valido")
		saved["hq_sites"][0]["vehicles"] = 2
		_check(SaveSystem.validate_snapshot(saved) == ERR_FILE_CORRUPT, "salvataggio respinto se supera i posti della sede")
		app._on_district_clicked("office")
		var before_plan: Dictionary = game.delivery_capacity(game.day + 1)
		var with_office: Dictionary = game.delivery_capacity(game.day + 1, "office")
		_check(with_office["requested"] == 2 and _has_label(app, "da %d/%d a %d/%d clienti" % [
			before_plan["covered"], before_plan["requested"], with_office["covered"], with_office["requested"]]),
			"il contratto mostra la copertura corretta anche con l'efficienza ridotta dalla distanza")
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
			and _has_label(app, "Palestra · Consegnate %d" % GameData.MACHINE_CAPACITY)
			and game.last_delivery_report["stops"][0]["site_id"] == "hq_centro"
			and _has_label(app, "Trasporti €%.2f" % game.last_delivery_report["transport_cost"]),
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
			_check(_resource(game, "machines") == 1 and is_equal_approx(game.cash, cash_before - GameData.MACHINE_COST),
					"l'acquisto anticipato aggiunge un distributore e addebita il prezzo una volta")
			_check(game.load_saved_game() == OK and _resource(game, "machines") == 1, "il magazzino sopravvive al caricamento")
			var install := _button(app, "Installa: Ufficio")
			if install != null:
				install.pressed.emit()
			_check(_resource(game, "machines") == 0 and game._location("office")["machine"] != null
					and is_equal_approx(game.cash, cash_before - GameData.MACHINE_COST),
					"l'installazione usa la macchina a magazzino e non addebita un secondo acquisto")
			_check(game.manage_warehouse("hq_centro", "buy") and game.manage_warehouse("hq_centro", "buy")
					and not game.manage_warehouse("hq_centro", "buy"), "il magazzino rispetta la capienza del garage")
			var full: Dictionary = game._build_snapshot()
			full["hq_sites"][0]["machines"] = 3
			_check(SaveSystem.validate_snapshot(full) == ERR_FILE_CORRUPT, "il salvataggio non può superare i posti magazzino")
			var full_cash := float(game.cash)
			_check(game.manage_warehouse("hq_centro", "sell")
					and is_equal_approx(game.cash, full_cash + GameData.MACHINE_WAREHOUSE_RESALE),
					"la rivendita di una macchina inutilizzata restituisce il valore dichiarato")
			# Issue #25: assunto poco fa, il tecnico resta FUORI dal resale
			# della sede (che conta solo lotto, furgoni e macchine) e viene
			# azzerato dalla vendita.
			var tech_cash_before := float(game.cash)
			_check(game.manage_hq("hq_centro", "hire_tech") and _resource(game, "technicians") == 1
					and is_equal_approx(game.cash, tech_cash_before - GameData.TECHNICIAN_HIRE_COST),
					"il tecnico assunto prima della vendita addebita il costo di assunzione")
			var cash_before_sale := float(game.cash)
			var site_resale := GameData.HQ_LOT_PRICE * GameData.HQ_RESALE_FRACTION \
					+ GameData.VEHICLE_RESALE + GameData.MACHINE_WAREHOUSE_RESALE
			_check(game.sell_hq("hq_centro") and not game.has_hq()
					and is_equal_approx(game.cash, cash_before_sale + site_resale)
					and game._location("office")["machine"] != null,
					"vendere la sede liquida il magazzino senza rimuovere i distributori installati")
			_check(_resource(game, "technicians") == 0,
					"la vendita della sede azzera i tecnici senza includerli nel resale (issue #25)")
		else:
			_check(false, "azione per acquistare un distributore dal magazzino")
	_check_starter_budget(game)
	_check_transfer_ui(app, game)
	_check_operatori_senza_furgone(app, game)
	_check_multisede_ui(app, game)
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
	_check(game.buy_hq("hq_centro") and game.manage_hq("hq_centro", "buy_van") and game.manage_hq("hq_centro", "hire"),
			"il budget iniziale paga sede, furgone e operatore")
	game.sign_agreement("gym")
	_check(game.manage_warehouse("hq_centro", "buy"), "il budget paga il primo distributore dopo l'accordo")
	game.buy_machine("gym")
	# 1200 − sede 180 − furgone 180 − operatore 25 − patto Palestra 210 − distributore 250 = 355.
	_check(game._location("gym")["machine"] != null and is_equal_approx(game.cash, 355.0),
			"distributore installato e €355 disponibili prima del giro")
	game.advance_day()
	# Cassa − scorte − trasporto − (sede 6 + furgone 4 + stipendio 14),
	# più le vendite del giorno: la cassa resta sopra il minimo.
	var water_cost := snappedf(GameData.MACHINE_CAPACITY * 0.25 * float(game.event_modifiers()["cost_mult"]), 0.01)
	_check(is_equal_approx(float(game.location_finances("gym")["stock_cost"]), water_cost)
			and is_equal_approx(game.hq_cost_7d(), 24.0) and game.hq_delivery_cost_7d() > 0.0
			and game.cash >= 355.0 - water_cost - 24.0 - game.hq_delivery_cost_7d(),
			"il budget copre rifornimento automatico d'acqua e costi del primo giorno")


# Trasferimento dal lotto libero: con due sedi va selezionata l'origine.
func _check_transfer_ui(app: MainApp, game: Node) -> void:
	game.start_new_game(12345)
	game.cash = 5000.0
	var source := "hq_periferia"
	_check(game.buy_hq("hq_ovest") and game.buy_hq(source) and game.upgrade_hq(source) and game.upgrade_hq(source),
		"fixture trasferimento: due sedi e Capannone al livello 3")
	for action in ["buy_van", "hire", "hire_tech", "buy_van", "hire"]:
		_check(game.manage_hq(source, action), "fixture trasferimento: " + action)
	_check(game.manage_warehouse(source, "buy"), "fixture trasferimento: distributore in magazzino")
	var original: Dictionary = game.hq_offer(source)["resources"]
	app._on_hq_site_clicked("hq_sud_a")
	_press(app, "Trasferisci una sede qui")
	_check(_button(app, "Trasferisci · Lotto ovest") != null, "il selettore offre entrambe le sedi")
	_press(app, "Trasferisci · Capannone periferico")
	var cash_before := float(game.cash)
	_check(_has_label(app, "Permuta del lotto (70%): €126.00 · Nuovo lotto: €180.00")
			and _has_label(app, "Conguaglio da pagare: €54.00"), "preventivo con permuta e conguaglio esatti")
	_press(app, "Annulla")
	_check(game.hq_offer(source)["owned"] and not game.hq_offer("hq_sud_a")["owned"]
			and game.cash == cash_before, "annullare non trasferisce la sede")
	# Il preventivo torna al selettore già aperto, senza far ripetere l'ingresso.
	_press(app, "Trasferisci · Capannone periferico")
	_press(app, "Conferma trasferimento")
	_check(not game.hq_offer(source)["owned"] and game.hq_offer(source)["can_buy"]
			and game.hq_offer("hq_ovest")["owned"] and is_equal_approx(game.cash, cash_before - 54.0),
			"il trasferimento libera solo l'origine e addebita €54")
	_check(game.hq_offer("hq_sud_a")["level"] == 3 and game.hq_offer("hq_sud_a")["resources"] == original
			and _has_label(app, "Liv. 3"), "il trasferimento conserva livello e tutte le risorse")
	game.cash = 30.0
	app._on_hq_site_clicked(source)
	_press(app, "Trasferisci una sede qui")
	_press(app, "Trasferisci · Lotto sud A")
	var poor := _button(app, "Conferma trasferimento")
	_check(poor != null and poor.disabled and _has_label(app, "Ti mancano €24.00")
			and game.hq_offer("hq_sud_a")["owned"], "trasferimento bloccato se manca il conguaglio")
	app._hide_modal()


# Issue #48: nessun operatore senza furgone (dati coerenti, assunzione bloccata
# senza un furgone libero, motivo mostrato in «Squadra e capacità consegne»).
func _check_operatori_senza_furgone(app: MainApp, game: Node) -> void:
	var coerenti := true
	for level in range(1, 7):
		var site := GameData.hq_capacity(level)
		if int(site["staff"]) > int(site["vehicles"]):
			coerenti = false
	_check(coerenti, "dati delle sedi coerenti: operatori ≤ furgoni (issue #48)")
	_check(int(GameData.hq_capacity(3)["staff"]) == 3,
			"Livello 3: 3 operatori come i 3 furgoni (issue #48)")
	game.start_new_game(12345)
	game.cash = 5000.0
	var site_id := "hq_periferia"
	_check(game.buy_hq(site_id) and game.upgrade_hq(site_id), "fixture operatori: Capannone al livello 2")
	_check(not game.manage_hq(site_id, "hire") and _resource(game, "staff", site_id) == 0,
			"senza furgoni non si assume un operatore (issue #48)")
	_check(game.manage_hq(site_id, "buy_van") and game.manage_hq(site_id, "hire"),
			"con un furgone si assume un operatore (issue #48)")
	_check(not game.manage_hq(site_id, "hire") and _resource(game, "staff", site_id) == 1,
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


func _check_multisede_ui(app: MainApp, game: Node) -> void:
	game.start_new_game(12345)
	game.cash = 5000.0
	for id in ["hq_centro", "hq_est"]:
		app._on_hq_site_clicked(id)
		_check(_has_label(app, "Lotto edificabile · 10×6") and _has_label(app, "Raggio 25 tile")
			and _has_label(app, "Utenza €6.00") and _has_label(app, "Magazzino 2"), "anteprima del lotto " + id)
		_press(app, "Acquista sede · €180")
	_check(game.owned_hq_ids() == ["hq_centro", "hq_est"] and game.cash == 4640.0, "acquisto UI di due sedi")
	for level in [1, 2]:
		var price := GameData.hq_upgrade_cost(level)
		var before := float(game.cash)
		_press(app, "Potenzia sede · €%.2f" % price)
		_check(game.hq_offer("hq_est")["level"] == level and game.cash == before
			and _has_label(app, "Prima: Furgoni %d" % level)
			and _has_label(app, "Dopo: Furgoni %d" % (level + 1)), "anteprima del potenziamento senza addebiti")
		_press(app, "Conferma potenziamento")
		_check(game.hq_offer("hq_est")["level"] == level + 1 and game.cash == before - price, "potenziamento confermato")
	_check(int(app.city_map._decor_hq_sites["hq_est"]["level"]) == 3
			and int(app.city_map._decor_hq_sites["hq_centro"]["level"]) == 1, "cache grafica indipendente per sede e livello")
	_check(game.manage_hq("hq_est", "buy_van") and game.manage_hq("hq_est", "hire")
			and game.manage_hq("hq_est", "hire_tech") and game.manage_warehouse("hq_est", "buy"),
			"fixture di risorse della sede da svuotare")
	var before_move := float(game.cash)
	_press(app, "Sposta risorse")
	_press(app, "Scegli · Garage centrale")
	var confirm := _button(app, "Conferma spostamento")
	_check(confirm != null and confirm.disabled, "non si conferma uno spostamento vuoto")
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var plus := node as Button
		if plus.text == "+":
			plus.pressed.emit()
	_check(_has_label(app, "origine 1 → 0 · destinazione 0 → 1") and _has_label(app, "Magazzino 1/2")
			and _resource(game, "staff", "hq_est") == 1, "anteprima aggiorna posti e squadre senza mutare lo stato")
	_press(app, "Conferma spostamento")
	for key in GameData.HQ_RESOURCE_KEYS:
		_check(_resource(game, key) == 1 and _resource(game, key, "hq_est") == 0, "risorsa spostata: " + key)
	_check(game.cash == before_move, "lo spostamento è gratuito")
	app._hide_modal()


func _resource(game: Node, key: String, site_id := "hq_centro") -> int:
	return int(game.hq_offer(site_id).get("resources", {}).get(key, 0))


func _press(app: MainApp, text: String) -> void:
	var button := _button(app, text)
	_check(button != null and not button.disabled, "azione disponibile: " + text)
	if button != null and not button.disabled:
		button.pressed.emit()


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
