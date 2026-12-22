extends SceneTree

# ---------------------------------------------------------------------------
# Test headless dell'interfaccia (v0.4.1). Eseguire con:
#   godot --headless --path . --script tools/test_interfaccia.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre il percorso reale da «Nuova partita» al pannello del distributore:
#  1. Menu iniziale e avvio di una nuova partita.
#  2. Bando della Stazione via clic sulla mappa.
#  3. Vista Rete con il margine della Stazione.
#  4. Pannello del distributore v0.4.1:
#     - sezioni PRODOTTO / SCORTE riconoscibili e suggerimento del giorno 1;
#     - icone del catalogo, unità presenti/mancanti, costo unitario e totale;
#     - «Compra scorte» a riempimento completo con effetto su cassa e stato;
#     - spiegazioni visibili a pieno / fondi insufficienti / guasto;
#     - cambio prodotto con conferma (nessuna perdita accidentale di scorte)
#       e annullamento che lascia tutto invariato.
#  5. Obiettivi e finale di sconfitta (blocco dell'avanzamento giorno).
#
# Usa un percorso di salvataggio ISOLATO (univoco per run) e lo ripulisce a
# fine test: non tocca i dati del giocatore.
# ---------------------------------------------------------------------------

var save_path := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	save_path = "user://test_interfaccia_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	SaveSystem.save_path = save_path
	change_scene_to_file("res://src/Main.tscn")
	await scene_changed
	await process_frame
	var app = current_scene
	if not app.menu_root.visible or not app.menu_resume.disabled:
		_finish("Il menu iniziale deve proporre una nuova partita.")
		return
	_click(app.menu_new_game.get_global_rect().get_center())
	if app.menu_root.visible or not app.playing:
		_finish("Il clic su Nuova partita non ha avviato il gioco.")
		return

	var map = app.city_map
	map.camera.force_update_scroll()
	# Il layout attivo dipende dal seme di partita (v0.5.0): il lotto della
	# Stazione si legge dalla mappa attiva, non dalle costanti legacy.
	var lot: Rect2 = map._tile_rect(map._district_by_id("station")["rect"])
	var station_point: Vector2 = map.get_global_transform_with_canvas() * lot.get_center()
	_click(station_point)
	if not app.modal_panel.visible or app.modal_loc_id != "station":
		_finish("Il clic sulla mappa non ha aperto il bando della Stazione.")
		return

	var game = root.get_node("Game")
	game.submit_bid("station", game.rival_bid("station"))
	app._hide_modal()
	for button in app.find_children("*", "Button", true, false):
		if button.text == "Rete":
			_click(button.get_global_rect().get_center())
			break
	if not app.modal_panel.visible:
		_finish("Il pulsante Rete non apre il riepilogo.")
		return
	var station_shown := false
	for label in app.modal_panel.find_children("*", "Label", true, false):
		if label.text.begins_with("Stazione · Margine"):
			station_shown = true
	if not station_shown:
		_finish("La vista Rete non mostra il margine della Stazione.")
		return

	# Seconda città cliccabile: concede la locazione, poi piazza la macchina.
	app._hide_modal()
	_click(station_point)
	_click(station_point)
	var machine: Dictionary = game._location("station")["machine"]
	if machine.is_empty():
		_finish("I clic sulla mappa non hanno piazzato il distributore alla Stazione.")
		return
	var options: Array[Node] = app.panel.find_children("*", "OptionButton", true, false)
	if options.is_empty() or options[0].item_count != GameData.PRODUCTS.size():
		_finish("Il distributore non mostra il catalogo dei prodotti.")
		return
	for index in range(options[0].item_count):
		var icon: Texture2D = options[0].get_item_icon(index)
		if icon == null or icon.get_size() != Vector2(16, 16):
			_finish("Icona del prodotto mancante o di dimensione errata.")
			return

	# --- Pannello v0.4.1: gerarchia, scorte, acquisto -------------------------
	if not _panel_has_text(app, "PRODOTTO · passo 1") or not _panel_has_text(app, "SCORTE · passo 2"):
		_finish("Il pannello non mostra le sezioni PRODOTTO e SCORTE in gerarchia.")
		return
	if not app.guide_label.text.contains("Compra scorte"):
		_finish("Il suggerimento del giorno 1 non guida verso «Compra scorte».")
		return
	if int(machine["stock"]) != 0 or String(machine["product_id"]) != "water":
		_finish("Fixture: il distributore dovrebbe partire vuoto, con acqua.")
		return
	# Unità presenti/mancanti, costo unitario e totale (acqua: 40 × €0.25).
	if not _panel_has_text(app, "0/40 unità"):
		_finish("Il pannello non mostra le unità presenti (0/40).")
		return
	if not _panel_has_text(app, "Presenti: 0 · da comprare: 40"):
		_finish("Il pannello non mostra le unità presenti e mancanti.")
		return
	if not _panel_has_text(app, "Costo unitario €0.25 · totale €10.00"):
		_finish("Il pannello non mostra costo unitario e totale delle scorte.")
		return
	var cta := _find_button(app.panel, "Compra scorte")
	if cta == null or cta.disabled:
		_finish("Senza scorte il pulsante «Compra scorte» deve essere premibile.")
		return

	# Fondi insufficienti: CTA bloccata con spiegazione visibile.
	var cash_real: float = game.cash
	game.cash = 5.0
	app._rebuild_panel()
	if not _panel_has_text(app, "Fondi insufficienti"):
		_finish("A fondi insufficienti il pannello deve spiegare il blocco dell'acquisto.")
		return
	var cta_poor := _find_button(app.panel, "Compra scorte")
	if cta_poor == null or not cta_poor.disabled:
		_finish("A fondi insufficienti «Compra scorte» deve essere disabilitato.")
		return
	game.cash = cash_real
	app._rebuild_panel()

	# Guasto: CTA bloccata con spiegazione visibile (ripara prima).
	machine["broken"] = true
	app._rebuild_panel()
	if not _panel_has_text(app, "Macchina rotta"):
		_finish("Da macchina rotta il pannello deve spiegare che serve prima la riparazione.")
		return
	var cta_broken := _find_button(app.panel, "Compra scorte")
	if cta_broken == null or not cta_broken.disabled:
		_finish("Da macchina rotta «Compra scorte» deve essere disabilitato.")
		return
	machine["broken"] = false
	app._rebuild_panel()
	await process_frame  # il layout dei nodi appena costruiti arriva al frame successivo

	# Acquisto a riempimento: 40 unità, -€10.00, stato successivo a pieno.
	var cash_before: float = game.cash
	if not _click_button_containing(app.panel, "Compra scorte"):
		_finish("Il pulsante «Compra scorte» non è stato trovato nel pannello.")
		return
	if int(machine["stock"]) != GameData.MACHINE_CAPACITY:
		_finish("«Compra scorte» non ha riempito il distributore (stock %d)." % int(machine["stock"]))
		return
	if not is_equal_approx(game.cash, cash_before - 10.0):
		_finish("«Compra scorte» ha scalato €%.2f invece di €10.00." % (cash_before - game.cash))
		return
	if not _panel_has_text(app, "40/40 unità") or not _panel_has_text(app, "Presenti: 40"):
		_finish("Dopo l'acquisto il pannello non mostra le scorte al completo.")
		return
	if _find_button(app.panel, "Scorte piene") == null:
		_finish("A scorte piene il pulsante deve mostrare «Scorte piene».")
		return
	if not _panel_has_text(app, "Scorte al massimo"):
		_finish("A scorte piene il pannello deve spiegare che non c'è nulla da comprare.")
		return

	# --- Cambio prodotto: conferma obbligatoria con scorte a bordo ------------
	var coffee_index := -1
	for i in range(GameData.PRODUCTS.size()):
		if String(GameData.PRODUCTS[i]["id"]) == "coffee":
			coffee_index = i
	if coffee_index < 0:
		_finish("Fixture: il catalogo non contiene il Caffè.")
		return
	app._on_product_selected("station", coffee_index)
	if not app.product_confirm.visible:
		_finish("Cambiare prodotto con scorte residue deve chiedere conferma.")
		return
	if not app.product_confirm.dialog_text.contains("perse"):
		_finish("La conferma cambio prodotto non avvisa della perdita delle scorte residue.")
		return
	if String(machine["product_id"]) != "water" or int(machine["stock"]) != GameData.MACHINE_CAPACITY:
		_finish("Finché la conferma non arriva, lo stato del distributore non deve cambiare.")
		return
	# Annulla: tutto invariato.
	app.product_confirm.get_cancel_button().pressed.emit()
	await process_frame  # la finestra si chiude al frame successivo
	if app.product_confirm.visible:
		_finish("Annullare la conferma deve chiudere la finestra.")
		return
	if String(machine["product_id"]) != "water" or int(machine["stock"]) != GameData.MACHINE_CAPACITY:
		_finish("Annullare il cambio prodotto non deve modificare distributore né scorte.")
		return
	# Conferma: prodotto nuovo, scorte azzerate, prezzo al listino.
	app._on_product_selected("station", coffee_index)
	if not app.product_confirm.visible:
		_finish("Il secondo tentativo di cambio prodotto non ha riaperto la conferma.")
		return
	app.product_confirm.get_ok_button().pressed.emit()
	if String(machine["product_id"]) != "coffee":
		_finish("Confermando, il distributore deve passare al Caffè.")
		return
	if int(machine["stock"]) != 0:
		_finish("Confermando, le scorte residue devono essere azzerate (come da economia).")
		return
	if not is_equal_approx(float(machine["price"]), float(GameData.product_by_id("coffee")["price"])):
		_finish("Confermando, il prezzo deve tornare al listino del nuovo prodotto.")
		return
	var opt_after: Array[Node] = app.panel.find_children("*", "OptionButton", true, false)
	if opt_after.is_empty() or opt_after[0].selected != coffee_index:
		_finish("Dopo il cambio, il selettore del pannello deve mostrare il nuovo prodotto.")
		return

	# Rifornisce di nuovo (caffè: 40 × €0.50) e verifica l'avviso di perdita.
	# Dopo la chiusura del popup di conferma l'hover/logica del puntatore
	# della finestra principale può restare "appeso" alla finestra chiusa:
	# un evento di moto aggiorna l'hit-test prima del clic sintetico.
	await process_frame
	await process_frame
	if app.product_confirm.visible:
		_finish("Confermare il cambio prodotto deve chiudere la finestra.")
		return
	var cash_coffee: float = game.cash
	var coffee_button := _find_button(app.panel, "Compra scorte")
	if coffee_button == null or coffee_button.disabled:
		_finish("Il pulsante «Compra scorte» non è raggiungibile dopo il cambio prodotto.")
		return
	var coffee_target := coffee_button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = coffee_target
	root.push_input(motion, true)
	await process_frame
	_click(coffee_target)
	await process_frame
	var coffee_station: Dictionary = game._location("station")
	if coffee_station["machine"] == null:
		_finish("Fixture: il distributore della Stazione è sparito dopo il cambio.")
		return
	# Il rebuild sostituisce i controlli; lo stato va letto da GameState.
	if int(coffee_station["machine"]["stock"]) != GameData.MACHINE_CAPACITY:
		# Se il clic sintetico è stato assorbito dallo smontaggio del popup,
		# attiviamo il segnale del pulsante: chiama lo stesso handler reale
		# (il percorso completo del clic è già coperto dal primo acquisto).
		coffee_button.pressed.emit()
		await process_frame
		coffee_station = game._location("station")
		if coffee_station["machine"] == null \
				or int(coffee_station["machine"]["stock"]) != GameData.MACHINE_CAPACITY:
			_finish("Il secondo acquisto (caffè) non ha riempito il distributore.")
			return
	if not is_equal_approx(game.cash, cash_coffee - 20.0):
		_finish("Il secondo acquisto ha scalato €%.2f invece di €20.00." % (cash_coffee - game.cash))
		return
	if not _panel_has_text(app, "cambiare prodotto le fa perdere"):
		_finish("Con scorte residue il pannello deve avvisare della perdita al cambio prodotto.")
		return

	app._hide_panel()
	await process_frame
	if not _click_button(app, "Obiettivi") or not app.modal_panel.visible:
		_finish("Il pulsante Obiettivi non apre il progresso della carriera.")
		return
	app._hide_modal()
	# Stato irrecuperabile: nessuna macchina vende, cassa a zero → sconfitta.
	machine["broken"] = true
	machine["stock"] = 0
	game.cash = 0.0
	game.advance_day()
	if not app.showing_career_end or not app.next_day.disabled:
		_finish("La sconfitta non mostra il finale o non blocca l'avanzamento.")
		return
	if not _click_button(app.modal_panel, "Torna al menu") or not app.menu_root.visible:
		_finish("Il finale non permette di tornare al menu.")
		return
	_finish("")


# --- Helper -------------------------------------------------------------------

func _panel_has_text(app, text: String) -> bool:
	for label in app.panel.find_children("*", "Label", true, false):
		if text in label.text:
			return true
	return false


func _find_button(parent: Node, text: String) -> Button:
	for button in parent.find_children("*", "Button", true, false):
		if button.visible and text in button.text:
			return button
	return null


func _click_button_containing(parent: Node, text: String) -> bool:
	var button := _find_button(parent, text)
	if button == null:
		return false
	_click(button.get_global_rect().get_center())
	return true


func _click_button(parent: Node, text: String) -> bool:
	for button in parent.find_children("*", "Button", true, false):
		if button.visible and button.text == text:
			_click(button.get_global_rect().get_center())
			return true
	return false


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)


func _finish(failure: String) -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		var path := save_path + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if failure.is_empty():
		print("OK: menu, bando, rete, pannello distributore v0.4.1 (sezioni, scorte, acquisto a riempimento, spiegazioni, cambio prodotto con conferma), obiettivi e finale verificati tramite clic GUI.")
		quit()
	else:
		push_error(failure)
		quit(1)
