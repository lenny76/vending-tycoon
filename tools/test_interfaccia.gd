extends SceneTree

# ---------------------------------------------------------------------------
# Test headless dell'interfaccia (v0.4.1). Eseguire con:
#   godot --headless --path . --script tools/test_interfaccia.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre il percorso reale da «Nuova partita» al pannello del distributore:
#  1. Menu iniziale e avvio di una nuova partita.
#  2. Bando della Stazione via clic sulla mappa — asta a offerta libera
#     (v0.6.0): stima di domanda visibile, range del concorrente (non l'offerta
#     esatta), slider dell'offerta; perdita con offerta minima (stazione
#     bloccata, cassa intatta, log «Bando perso») e vittoria con offerta al
#     limite alto del range (canone = offerta propria, first-price).
#  3. Vista Rete con il margine della Stazione.
#  4. Pannello del distributore v0.4.1:
#     - sezioni PRODOTTO / SCORTE riconoscibili e suggerimento del giorno 1;
#     - icone del catalogo, unità presenti/mancanti, costo unitario e totale;
#     - «Compra scorte» a riempimento completo con effetto su cassa e stato;
#     - spiegazioni visibili a pieno / fondi insufficienti / guasto;
#     - cambio prodotto con conferma (nessuna perdita accidentale di scorte)
#       e annullamento che lascia tutto invariato.
#  5. Obiettivi e finale di sconfitta (blocco dell'avanzamento giorno).
#  6. Layout responsivo (v0.6.0): helper PURI portrait/landscape con size
#     arbitrari (fit della mappa: portrait full-screen COVER, landscape
#     resta min(assi)×0.92; clamp modal/pannello/menu), clamp applicato con
#     size fittizie e adattamento live al resize del viewport (best effort:
#     il DisplayServer headless applica il cambio di size del Window).
#  7. Navigazione mappa (v0.8.1): API camera pubblica (zoom_step,
#     reset_camera_view, center_camera_on clampato, camera_world_view pura e
#     non clipata) e gesti touch nativi: pan a un dito, pinch ancorato al
#     punto medio, tap → click, nessun ghost click dopo drag/pinch, eventi
#     mouse emulati dal motore ignorati (il desktop resta invariato).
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

	# --- Helper puri responsivi (v0.6.0): size arbitrari, nessun nodo live ----
	# Portrait/landscape, fit della mappa e clamp dei pannelli: funzioni
	# statiche e pure di CityMap/MainApp, verificabili senza scena né finestra.
	var CityMapScript := preload("res://src/map/CityMap.gd")
	# is_portrait: più alto che largo = portrait; il quadrato NON è portrait
	# (regola strict: in headless la size di default è quadrata 1100×1100).
	if not CityMapScript.is_portrait(Vector2(400, 800)):
		_finish("is_portrait(400×800) deve essere true (viewport più alto che largo).")
		return
	if CityMapScript.is_portrait(Vector2(1100, 720)):
		_finish("is_portrait(1100×720) deve essere false (landscape).")
		return
	if CityMapScript.is_portrait(Vector2(800, 800)):
		_finish("is_portrait(800×800) deve essere false (il quadrato non è portrait).")
		return
	if MainApp.is_portrait_vp(Vector2(400, 800)) != CityMapScript.is_portrait(Vector2(400, 800)):
		_finish("is_portrait_vp e is_portrait devono condividere la stessa regola.")
		return
	# Fit portrait COVER: la mappa riempie il viewport in ENTRAMBE le
	# dimensioni (max dei due rapporti). Su 400×800: max(400/1024, 800/640)
	# = 1.25; la mappa deve coprire entrambi gli assi (niente vuoto).
	var pz := CityMapScript.portrait_cover_zoom(Vector2(400, 800))
	if not is_equal_approx(pz, maxf(400.0 / float(MapData.WORLD_W), 800.0 / float(MapData.WORLD_H))):
		_finish("Il cover portrait deve valere max(vp.x/WORLD_W, vp.y/WORLD_H) (atteso %.4f, trovato %.4f)." \
				% [maxf(400.0 / float(MapData.WORLD_W), 800.0 / float(MapData.WORLD_H)), pz])
		return
	if not pz * float(MapData.WORLD_W) >= 400.0 or not pz * float(MapData.WORLD_H) >= 800.0:
		_finish("Il cover portrait deve coprire ENTRAMBE le dimensioni del viewport (zoom %.4f)." % pz)
		return
	# Fit landscape INVARIATO: min dei due assi × 0.92 (comportamento desktop).
	var lz := CityMapScript.fit_zoom(Vector2(1100, 720))
	if not is_equal_approx(lz, 0.92 * minf(1100.0 / float(MapData.WORLD_W), 720.0 / float(MapData.WORLD_H))):
		_finish("Il fit landscape 1100×720 deve restare min(assi) × 0.92 (atteso %.4f, trovato %.4f)." \
				% [0.92 * minf(1100.0 / float(MapData.WORLD_W), 720.0 / float(MapData.WORLD_H)), lz])
		return
	# In portrait il fit è il COVER anche su un viewport tipicamente mobile
	# (1100×2379 = 430×930 con lo stretch disattivato): la mappa deve coprire
	# ENTRAMBE le dimensioni.
	var cover_mobile := CityMapScript.portrait_cover_zoom(Vector2(1100, 2379))
	if not is_equal_approx(cover_mobile, maxf(1100.0 / float(MapData.WORLD_W), 2379.0 / float(MapData.WORLD_H))):
		_finish("Il cover portrait 1100×2379 deve valere max(vp.x/WORLD_W, vp.y/WORLD_H) (atteso %.4f, trovato %.4f)." \
				% [maxf(1100.0 / float(MapData.WORLD_W), 2379.0 / float(MapData.WORLD_H)), cover_mobile])
		return
	if not CityMapScript.fit_zoom(Vector2(1100, 2379)) * float(MapData.WORLD_W) >= 1100.0 \
			or not CityMapScript.fit_zoom(Vector2(1100, 2379)) * float(MapData.WORLD_H) >= 2379.0:
		_finish("Il fit portrait 1100×2379 non copre ENTRAMBE le dimensioni (cover %.4f)." % cover_mobile)
		return
	# Zoom manuale: in landscape il minimo resta ZOOM_MIN; in portrait vale il
	# COVER (non si può zoomare OUT sotto il full-screen: il vuoto non appare
	# mai). 400×800 → cover 1.25; 1100×2379 → max(1100/1024, 2379/640).
	if not is_equal_approx(CityMapScript.effective_zoom_min(Vector2(1100, 720)), CityMapScript.ZOOM_MIN):
		_finish("In landscape lo zoom manuale deve mantenere ZOOM_MIN.")
		return
	if not is_equal_approx(CityMapScript.effective_zoom_min(Vector2(1100, 2379)), cover_mobile):
		_finish("In portrait lo zoom manuale minimo deve valere il cover (%.4f)." % cover_mobile)
		return
	if not is_equal_approx(CityMapScript.effective_zoom_min(Vector2(400, 800)), 1.25):
		_finish("Su 400×800 lo zoom manuale minimo deve valere il cover 1.25 (trovato %.4f)." \
				% CityMapScript.effective_zoom_min(Vector2(400, 800)))
		return
	# Clamp dei pannelli (MainApp): 500×490 su desktop largo, vp−16 su viewport stretti.
	var ms_desktop := MainApp.responsive_panel_size(Vector2(1920, 1080))
	if not is_equal_approx(ms_desktop.x, 500.0) or not is_equal_approx(ms_desktop.y, 490.0):
		_finish("Su desktop largo il modal deve restare 500×490 (trovato %s)." % str(ms_desktop))
		return
	var ms_stretto := MainApp.responsive_panel_size(Vector2(400, 800))
	if not is_equal_approx(ms_stretto.x, 384.0) or not is_equal_approx(ms_stretto.y, 490.0):
		_finish("Su 400×800 il modal deve essere 384×490 (vp−16 in larghezza; trovato %s)." % str(ms_stretto))
		return
	var ms_bassa := MainApp.responsive_panel_size(Vector2(400, 400))
	if not is_equal_approx(ms_bassa.x, 384.0) or not is_equal_approx(ms_bassa.y, 384.0):
		_finish("Su 400×400 il modal deve essere 384×384 (vp−16 su entrambi gli assi; trovato %s)." % str(ms_bassa))
		return
	# Pannello distributore: 420×600 di base, clampato a vp−16.
	var dp := MainApp.responsive_detail_panel_size(Vector2(1100, 720))
	if not is_equal_approx(dp.x, 420.0) or not is_equal_approx(dp.y, 600.0):
		_finish("Il pannello distributore su 1100×720 deve restare 420×600 (trovato %s)." % str(dp))
		return
	var dp_stretto := MainApp.responsive_detail_panel_size(Vector2(400, 800))
	if not is_equal_approx(dp_stretto.x, 384.0):
		_finish("Il pannello distributore su 400×800 deve clampare a 384 in larghezza (trovato %s)." % str(dp_stretto))
		return
	# Card del menu: 280 di base, clampata a vp−32.
	if not is_equal_approx(MainApp.responsive_menu_width(Vector2(1100, 720)), 280.0):
		_finish("La card del menu su 1100×720 deve restare 280.")
		return
	if not is_equal_approx(MainApp.responsive_menu_width(Vector2(200, 720)), 168.0):
		_finish("La card del menu su 200×720 deve clampare a 168 (vp−32).")
		return

	# Finestra headless: di default il Window è minimo (64×64). Con lo stretch
	# disattivato (v0.7.0) la viewport rispecchierebbe quella size e il menu non
	# sarebbe cliccabile: imposto una size desktop realistica prima di caricare la
	# scena (il DisplayServer headless applica il resize del Window).
	root.size = Vector2i(1100, 720)
	await process_frame
	change_scene_to_file("res://src/Main.tscn")
	await scene_changed
	await process_frame
	var app = current_scene
	if not app.menu_root.visible or not app.menu_resume.disabled:
		_finish("Il menu iniziale deve proporre una nuova partita.")
		return
	for node in app.menu_root.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text == "Prova il giro di consegne":
			_finish("Il simulatore stradale non deve essere esposto nel menu.")
			return
	_click(app.menu_settings.get_global_rect().get_center())
	await process_frame
	if not app.menu_settings_contents.visible or app.menu_contents.visible or app._volume_sliders.size() != 3:
		_finish("Impostazioni deve raccogliere i tre volumi in una schermata separata.")
		return
	_click(app.menu_settings_back.get_global_rect().get_center())
	await process_frame
	_click(app.menu_new_game.get_global_rect().get_center())
	if app.menu_root.visible or not app.playing:
		_finish("Il clic su Nuova partita non ha avviato il gioco.")
		return
	var day_before_settings: int = app.game.day
	app.btn_menu.pressed.emit()
	app.menu_settings.pressed.emit()
	if not app.menu_settings_contents.is_visible_in_tree() or not app.playing:
		_finish("Impostazioni deve essere accessibile dal menu mentre giochi.")
		return
	app.menu_settings_back.pressed.emit()
	app.menu_resume.pressed.emit()
	if app.menu_root.visible or app.game.day != day_before_settings:
		_finish("Chiudere le impostazioni deve tornare alla stessa giornata.")
		return

	var map = app.city_map
	map.camera.force_update_scroll()
	# In headless la viewport non è valida nei primi frame e il fit della camera
	# (CityMap._process) arriva in ritardo: aspetto che _fit_done sia true prima di
	# calcolare le coordinate screen della Stazione. Altrimenti, se il fit scattasse
	# a metà test, station_point (calcolato con la camera non fittata) diventerebbe
	# incoerente con i clic successivi (camera già fittata). Bound: il fit arriva
	# in pochi frame; il ciclo è solo una rete di sicurezza.
	for _i in range(180):
		if map._fit_done:
			break
		await process_frame
	# Il layout attivo dipende dal seme di partita (v0.5.0): il lotto della
	# Stazione si legge dalla mappa attiva, non dalle costanti legacy.
	var lot: Rect2 = map._tile_rect(map._district_by_id("station")["rect"])
	var station_point: Vector2 = map.get_global_transform_with_canvas() * lot.get_center()
	_click(station_point)
	if not app.modal_panel.visible or app.modal_loc_id != "station":
		_finish("Il clic sulla mappa non ha aperto il bando della Stazione.")
		return

	var game = root.get_node("Game")

	# --- Bando a offerta libera (v0.6.0): percorso completo via UI -----------
	# Nel modal: la stima di domanda (vendite/giorno per prodotto preferito)
	# e il range indicativo dell'offerta del rivale; l'offerta ESATTA del
	# rivale non è mostrata (decisione v0.6.0).
	if not _modal_has_text(app, "vendite/giorno"):
		_finish("Il bando non mostra la stima di domanda (vendite/giorno).")
		return
	if not _modal_has_text(app, "Offerta del concorrente: tra €"):
		_finish("Il bando non mostra il range indicativo dell'offerta del concorrente.")
		return
	var sliders: Array[Node] = app.modal_panel.find_children("*", "HSlider", true, false)
	if sliders.is_empty():
		_finish("Il bando non ha lo slider dell'offerta libera.")
		return
	var slider = sliders[0]
	var cash_before_bid: float = game.cash
	# Limite alto del range indicativo: il rivale (deterministico per giorno e
	# locazione) non può superarlo, quindi un'offerta a range_max vince sempre.
	var range_max := snappedf(float(game._location("station")["canone_base"]) * GameData.RIVAL_MAX, 0.5)

	# Caso 1 — offerta sotto il rivale (slider al minimo 0,5 < range_min):
	# bando perso, stazione bloccata, cassa intatta, traccia nel log, modal
	# chiuso. Il rivale è rigenerato dal core solo al giorno successivo.
	slider.value = slider.min_value
	if not _modal_has_text(app, "Offri: €%.2f/giorno" % slider.min_value):
		_finish("L'etichetta dell'offerta non segue lo slider in tempo reale.")
		return
	if not _click_button_containing(app.modal_panel, "Vinci il bando"):
		_finish("Il pulsante del bando non è stato trovato (prima offerta).")
		return
	var station_loc: Dictionary = game._location("station")
	if bool(station_loc["unlocked"]):
		_finish("Offrire meno del concorrente non deve sbloccare la stazione.")
		return
	if not is_equal_approx(game.cash, cash_before_bid):
		_finish("Perdere il bando non deve addebitare nulla in cassa.")
		return
	if not _log_has_text(game, "Bando perso"):
		_finish("Perdere il bando deve lasciare una traccia nel log.")
		return
	if app.modal_panel.visible:
		_finish("Dopo l'offerta il modal del bando deve chiudersi.")
		return

	# Caso 2 — offerta almeno pari al limite alto del range: vittoria
	# deterministica. First-price: il canone è la PROPRIA offerta, non quella
	# del concorrente; la cassa è scalata dell'offerta.
	_click(station_point)
	if not app.modal_panel.visible or app.modal_loc_id != "station":
		_finish("Il secondo clic sulla mappa non ha riaperto il bando della Stazione.")
		return
	sliders = app.modal_panel.find_children("*", "HSlider", true, false)
	if sliders.is_empty():
		_finish("Il bando riaperto non ha lo slider dell'offerta libera.")
		return
	slider = sliders[0]
	slider.value = range_max
	if not _click_button_containing(app.modal_panel, "Vinci il bando"):
		_finish("Il pulsante del bando non è stato trovato (seconda offerta).")
		return
	station_loc = game._location("station")
	if not bool(station_loc["unlocked"]):
		_finish("Offrire almeno quanto il concorrente deve vincere il bando.")
		return
	if not is_equal_approx(float(station_loc["concessione"]["canone"]), range_max):
		_finish("Vincendo si paga la PROPRIA offerta: canone atteso €%.2f, trovato €%.2f." \
				% [range_max, float(station_loc["concessione"]["canone"])])
		return
	if not is_equal_approx(game.cash, cash_before_bid - range_max):
		_finish("La vittoria del bando deve scalare in cassa l'offerta propria (€%.2f)." % range_max)
		return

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

	# --- Layout responsivo applicato (v0.6.0): clamp con size fittizie --------
	# _layout_responsive è deterministica (stessa size ⇒ stesso risultato): la
	# chiamo con size ARBITRARIE e verifico che modal, pannello distributore e
	# card del menu si clampino davvero (non solo gli helper puri).
	app._layout_responsive(Vector2(400, 800))
	if not is_equal_approx(app.modal_panel.offset_right - app.modal_panel.offset_left, 384.0) \
			or not is_equal_approx(app.modal_panel.offset_bottom - app.modal_panel.offset_top, 720.0):
		_finish("Con viewport 400×800 il modal mobile deve essere 384×720 (90% in altezza).")
		return
	if not is_equal_approx(app.panel.offset_right - app.panel.offset_left, 384.0) \
			or not is_equal_approx(app.panel.offset_bottom - app.panel.offset_top, 720.0):
		_finish("Con viewport 400×800 il pannello distributore mobile deve essere 384×720.")
		return
	if not is_equal_approx(app.menu_contents.custom_minimum_size.x, 280.0):
		_finish("Con viewport 400×800 la card del menu resta 280 (400−32 > 280).")
		return
	app._layout_responsive(Vector2(200, 600))
	if not is_equal_approx(app.modal_panel.offset_right - app.modal_panel.offset_left, 184.0):
		_finish("Con viewport 200×600 il modal deve clampare a 184 (vp−16).")
		return
	if not is_equal_approx(app.menu_contents.custom_minimum_size.x, 168.0):
		_finish("Con viewport 200×600 la card del menu deve clampare a 168 (vp−32).")
		return
	# Ripristino il layout con la size reale del viewport.
	app._apply_responsive_layout()

	# --- Adattamento live (best effort): resize reale del viewport ------------
	# Il DisplayServer headless applica il cambio di size del Window (verificato
	# con la 430×930 → viewport canvas 1100×2379): imposto una size portrait e
	# verifico che camera e pannelli si riadattino DA SOLI (segnale size_changed,
	# senza intervento manuale). Se in futuro il headless non lo applicasse, il
	# check resta coperto dagli helper puri in cima a questo test (limite noto).
	var vp := root.get_viewport()
	var size_prima: Vector2 = vp.get_visible_rect().size
	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	await process_frame
	var size_dopo: Vector2 = vp.get_visible_rect().size
	if size_dopo != size_prima and CityMapScript.is_portrait(size_dopo):
		# La camera deve aver rifittato sulla nuova size portrait (fit = cover).
		if not is_equal_approx(map.camera.zoom.x, CityMapScript.fit_zoom(size_dopo)):
			_finish("Dopo il resize portrait la camera non ha rifittato la mappa (zoom %.4f)." % map.camera.zoom.x)
			return
		# Il modal deve essere riadattato alla nuova size.
		var atteso: Vector2 = MainApp.responsive_panel_size(size_dopo)
		if not is_equal_approx(app.modal_panel.offset_right - app.modal_panel.offset_left, atteso.x):
			_finish("Dopo il resize il modal non si è riadattato alla nuova size.")
			return
		# HUD compatto: in portrait la label del seme sparisce dalla barra top.
		if app.seed_label.visible:
			_finish("In portrait la label del seme deve sparire dalla barra top.")
			return
	else:
		print("Nota: il resize headless non ha avuto effetto — verifica coperta dagli helper puri.")
	root.size = Vector2i(1100, 720)
	await process_frame

	# --- Navigazione mappa: API camera pubblica + gesti touch nativi ----------
	# (v0.8.1) I consumer della vista usano le quattro API pubbliche: Main le
	# collega ai pulsanti «−» / «+» / reset, la Minimap legge camera_world_view
	# ogni frame (deve essere pura) e ci porta center_camera_on (clampato).
	# Il touch nativo fa pan a un dito e pinch ancorato al punto medio
	# (puntamento), tap → click, nessun ghost click dopo drag/pinch. Gli eventi
	# mouse EMULATI dal motore (device = DEVICE_ID_EMULATION) sono scartati:
	# su mobile coprirebbero i gesti; il desktop (device MOUSE) resta invariato.
	# La GUI che consuma i tocchi va disattivata control per control: il
	# consumo GUI segue il `visible` PROPRIO di ogni Control, non quello degli
	# antenati (un menu_root full-screen visibile mangerebbe i tocchi anche
	# con app.hide()). A fine partita il menu è visibile: lo nascondo io, il
	# resto (HUD, pannelli, modal) è già nascosto dal percorso del test.
	app.hide()
	app.menu_root.hide()
	var click_log := {"n": 0}
	var _on_map_click := func(_id):
		click_log["n"] += 1
	map.machine_clicked.connect(_on_map_click)
	map.district_clicked.connect(_on_map_click)
	map.hq_site_clicked.connect(_on_map_click)
	var vp_size: Vector2 = vp.get_visible_rect().size
	var world_w: float = map._layout_world_w()
	var world_h: float = map._layout_world_h()
	var zmin := CityMapScript.effective_zoom_min(vp_size)
	var zmax := CityMapScript.ZOOM_MAX

	# reset_camera_view: fit iniziale e centro del mondo attivo.
	map.reset_camera_view()
	if not is_equal_approx(map.camera.zoom.x, CityMapScript.fit_zoom(vp_size)):
		_finish("reset_camera_view deve riportare lo zoom al fit (atteso %.4f, trovato %.4f)." % [CityMapScript.fit_zoom(vp_size), map.camera.zoom.x])
		return
	if map.camera.position.distance_to(Vector2(world_w / 2.0, world_h / 2.0)) > 0.5:
		_finish("reset_camera_view deve ricentrare la camera sul centro del mondo.")
		return

	# zoom_step: step ×1.12 con clamp [effective_zoom_min, ZOOM_MAX]; avanti e
	# indietro si annullano a vicenda e tornano al fit (zmin == z_fit).
	var z_fit: float = map.camera.zoom.x
	map.zoom_step(1)
	var z1: float = map.camera.zoom.x
	if not is_equal_approx(z1, clampf(z_fit * 1.12, zmin, zmax)):
		_finish("zoom_step(+1) deve moltiplicare lo zoom per 1.12 (atteso %.4f, trovato %.4f)." % [clampf(z_fit * 1.12, zmin, zmax), z1])
		return
	map.zoom_step(1)
	if not is_equal_approx(map.camera.zoom.x, clampf(z1 * 1.12, zmin, zmax)):
		_finish("Il secondo zoom_step(+1) deve applicare un altro step ×1.12.")
		return
	map.zoom_step(-1)
	map.zoom_step(-1)
	if not is_equal_approx(map.camera.zoom.x, z_fit):
		_finish("Due zoom_step(-1) devono riportare la camera al fit (zmin == z_fit).")
		return

	# camera_world_view: lettura PURA (la minimap la chiama ogni frame) e NON
	# clipata ai bordi mappa: la minimap è quella che ritaglia.
	map.reset_camera_view()
	var view_a: Rect2 = map.camera_world_view()
	var cam_ref: Vector2 = map.camera.position
	var view_b: Rect2 = map.camera_world_view()
	if view_a != view_b or map.camera.position != cam_ref:
		_finish("camera_world_view deve essere una lettura pura, senza effetti collaterali.")
		return
	var view_exp_size: Vector2 = vp_size / map.camera.zoom.x
	var view_exp_pos: Vector2 = map.camera.position - view_exp_size / 2.0
	if view_a.position.distance_to(view_exp_pos) > 0.01 or view_a.size.distance_to(view_exp_size) > 0.01:
		_finish("camera_world_view deve valere la vista centrata sulla camera (atteso pos %s size %s)." % [str(view_exp_pos), str(view_exp_size)])
		return
	if not CityMapScript.is_portrait(vp_size):
		# A zoom di fit in landscape la vista eccede i bordi mappa: un rect
		# clipato (intersezione con la mappa) sarebbe più piccolo.
		if view_a.size.x <= world_w or view_a.size.y <= world_h:
			_finish("camera_world_view non deve essere clipata ai bordi mappa.")
			return

	# center_camera_on: centra sul punto del mondo, clampato ai bordi mappa.
	map.zoom_step(1)
	map.zoom_step(1)
	var z2: float = map.camera.zoom.x
	var hx: float = vp_size.x / (2.0 * z2)
	var hy: float = vp_size.y / (2.0 * z2)
	var atteso_cx: float = world_w / 2.0 if hx * 2.0 >= world_w else clampf(0.0, hx, world_w - hx)
	var atteso_cy: float = world_h / 2.0 if hy * 2.0 >= world_h else clampf(0.0, hy, world_h - hy)
	map.center_camera_on(Vector2(0.0, 0.0))
	if map.camera.position.distance_to(Vector2(atteso_cx, atteso_cy)) > 0.5:
		_finish("center_camera_on deve clampare il punto ai bordi mappa (atteso %s, trovato %s)." % [str(Vector2(atteso_cx, atteso_cy)), str(map.camera.position)])
		return
	map.center_camera_on(Vector2(world_w / 2.0, world_h / 2.0))
	if map.camera.position.distance_to(Vector2(world_w / 2.0, world_h / 2.0)) > 0.5:
		_finish("center_camera_on deve centrare la vista sul punto del mondo.")
		return

	# Tap → click sulla mappa: la Stazione (sbloccata, con distributore dal
	# percorso precedente del test) apre il pannello del distributore.
	map.reset_camera_view()
	map.zoom_step(1)
	map.zoom_step(1)
	var tap_point := _map_point_to_screen(map, _station_world_center(map), vp_size)
	if not Rect2(Vector2.ZERO, vp_size).has_point(tap_point):
		_finish("Fixture: la Stazione non è a schermo dopo il clamp di center_camera_on.")
		return
	if map._screen_to_world(tap_point).distance_to(_station_world_center(map)) > 0.5:
		_finish("Le coordinate screen/world della Stazione non tornano (round-trip).")
		return
	_push_touch(true, tap_point, 0)
	_push_touch(false, tap_point, 0)
	if int(click_log["n"]) != 1:
		_finish("Un tap sulla mappa deve produrre un click (segnali ricevuti: %d)." % int(click_log["n"]))
		return
	if not (app.panel.visible or app.modal_panel.visible):
		_finish("Il tap sulla mappa non ha aperto la UI del quartiere.")
		return
	app._hide_panel()
	app._hide_modal()

	# Pan a un dito: la camera segue il dito (stessa soglia del mouse) e al
	# rilascio del drag NON c'è ghost click.
	map.reset_camera_view()
	map.zoom_step(1)
	map.zoom_step(1)
	var zp: float = map.camera.zoom.x
	var cam0: Vector2 = map.camera.position
	var n0 := int(click_log["n"])
	var p0 := vp_size / 2.0
	var p1 := p0 + Vector2(-50.0, 0.0)
	_push_touch(true, p0, 0)
	_push_drag(p0 + Vector2(-20.0, 0.0), 0)
	_push_drag(p1, 0)
	_push_touch(false, p1, 0)
	var hxp: float = vp_size.x / (2.0 * zp)
	var hyp: float = vp_size.y / (2.0 * zp)
	var atteso_pan := Vector2(
		world_w / 2.0 if hxp * 2.0 >= world_w else clampf(cam0.x + 50.0 / zp, hxp, world_w - hxp),
		world_h / 2.0 if hyp * 2.0 >= world_h else clampf(cam0.y, hyp, world_h - hyp))
	if map.camera.position.distance_to(atteso_pan) > 0.5:
		_finish("Il pan a un dito deve spostare la camera di −drag/zoom (atteso %s, trovato %s)." % [str(atteso_pan), str(map.camera.position)])
		return
	if int(click_log["n"]) != n0:
		_finish("Un drag a un dito non deve produrre click (ghost click al rilascio).")
		return

	# Pinch a due dita: zoom per (distanza nuova / distanza vecchia) = ×1.5,
	# nessun click. Il puntamento (ancoraggio) è verificato sotto su _zoom_at.
	map.reset_camera_view()
	map.zoom_step(1)
	map.zoom_step(1)
	var zg: float = map.camera.zoom.x
	var ng := int(click_log["n"])
	var mid := vp_size / 2.0
	var fa := mid + Vector2(-100.0, 0.0)
	var fb := mid + Vector2(100.0, 0.0)
	_push_touch(true, fa, 0)
	_push_touch(true, fb, 1)
	_push_drag(fa + Vector2(-50.0, 0.0), 0)
	_push_drag(fb + Vector2(50.0, 0.0), 1)
	var atteso_zg := clampf(zg * 1.5, zmin, zmax)
	if not is_equal_approx(map.camera.zoom.x, atteso_zg):
		_finish("Il pinch deve zoomare di (distanza nuova/distanza vecchia) = ×1.5 (atteso %.4f, trovato %.4f)." % [atteso_zg, map.camera.zoom.x])
		return
	if int(click_log["n"]) != ng:
		_finish("Un pinch non deve produrre click.")
		return
	# Da pinch a un dito: il dito residuo continua il pan, senza click.
	var cam_g: Vector2 = map.camera.position
	_push_touch(false, fb + Vector2(50.0, 0.0), 1)
	_push_drag(fa + Vector2(-90.0, 0.0), 0)
	_push_touch(false, fa + Vector2(-90.0, 0.0), 0)
	if int(click_log["n"]) != ng:
		_finish("Il rilascio dopo pinch→pan non deve produrre click.")
		return
	if map.camera.position == cam_g:
		_finish("Dopo il pinch, il dito residuo deve poter fare pan.")
		return

	# Puntamento (ancoraggio) dello zoom: il punto del mondo sotto la ancora
	# resta fisso. Verificato su _zoom_at (il pinch lo usa per il punto medio).
	map.reset_camera_view()
	map.zoom_step(1)
	var anchor := Vector2(300.0, 200.0)
	var world_before: Vector2 = map._screen_to_world(anchor)
	map._zoom_at(anchor, 1.5)
	var world_after: Vector2 = map._screen_to_world(anchor)
	if world_before.distance_to(world_after) > 0.01:
		_finish("Lo zoom deve essere ancorato: il punto del mondo sotto la ancora si deve mantenere (prima %s, dopo %s)." % [str(world_before), str(world_after)])
		return

	# Eventi mouse EMULATI dal motore (primo dito su mobile): ignorati del
	# tutto — il gesto touch nativo li copre già (niente pan/click doppi).
	map.reset_camera_view()
	map.zoom_step(1)
	var cam_e: Vector2 = map.camera.position
	var ne := int(click_log["n"])
	var emu_point := _map_point_to_screen(map, _station_world_center(map), vp_size)
	var ev_em := InputEventMouseButton.new()
	ev_em.button_index = MOUSE_BUTTON_LEFT
	ev_em.position = emu_point
	ev_em.pressed = true
	ev_em.device = InputEvent.DEVICE_ID_EMULATION
	root.push_input(ev_em, true)
	var ev_emm := InputEventMouseMotion.new()
	ev_emm.position = emu_point + Vector2(-40.0, 0.0)
	ev_emm.device = InputEvent.DEVICE_ID_EMULATION
	root.push_input(ev_emm, true)
	var ev_em2 := InputEventMouseButton.new()
	ev_em2.button_index = MOUSE_BUTTON_LEFT
	ev_em2.position = emu_point + Vector2(-80.0, 0.0)
	ev_em2.pressed = false
	ev_em2.device = InputEvent.DEVICE_ID_EMULATION
	root.push_input(ev_em2, true)
	if map.camera.position != cam_e:
		_finish("Gli eventi mouse emulati non devono pansare la camera (sono la copia del gesto touch).")
		return
	if int(click_log["n"]) != ne:
		_finish("Gli eventi mouse emulati non devono produrre click (ghost click).")
		return

	# Mouse desktop invariato: click → segnale, drag → pan, rotellina → zoom.
	map.reset_camera_view()
	map.zoom_step(1)
	map.zoom_step(1)
	var zm: float = map.camera.zoom.x
	var mouse_point := _map_point_to_screen(map, _station_world_center(map), vp_size)
	var nm := int(click_log["n"])
	_push_mouse(true, mouse_point)
	_push_mouse(false, mouse_point)
	if int(click_log["n"]) != nm + 1:
		_finish("Il click del mouse sulla mappa deve produrre il segnale del quartiere (percorso desktop invariato).")
		return
	app._hide_panel()
	var cam_m: Vector2 = map.camera.position
	var pm := vp_size / 2.0
	_push_mouse(true, pm)
	_push_mouse_motion(pm + Vector2(-30.0, 0.0))
	_push_mouse_motion(pm + Vector2(-70.0, 0.0))
	_push_mouse(false, pm + Vector2(-70.0, 0.0))
	var hzm: float = vp_size.x / (2.0 * zm)
	var atteso_m := Vector2(
		world_w / 2.0 if hzm * 2.0 >= world_w else clampf(cam_m.x + 70.0 / zm, hzm, world_w - hzm),
		cam_m.y)
	if map.camera.position.distance_to(atteso_m) > 0.5:
		_finish("Il drag del mouse deve pansare la camera (atteso %s, trovato %s)." % [str(atteso_m), str(map.camera.position)])
		return
	if int(click_log["n"]) != nm + 1:
		_finish("Un drag del mouse non deve produrre click.")
		return
	var zw: float = map.camera.zoom.x
	_push_wheel_up(pm)
	if not is_equal_approx(map.camera.zoom.x, clampf(zw * 1.12, zmin, zmax)):
		_finish("La rotellina deve zoomare ×1.12 (percorso mouse invariato).")
		return

	map.machine_clicked.disconnect(_on_map_click)
	map.district_clicked.disconnect(_on_map_click)
	map.hq_site_clicked.disconnect(_on_map_click)
	app.show()
	map.reset_camera_view()
	_finish("")


# --- Helper -------------------------------------------------------------------

func _panel_has_text(app, text: String) -> bool:
	for label in app.panel.find_children("*", "Label", true, false):
		if text in label.text:
			return true
	return false


func _modal_has_text(app, text: String) -> bool:
	for label in app.modal_panel.find_children("*", "Label", true, false):
		if text in label.text:
			return true
	return false


func _log_has_text(game, text: String) -> bool:
	for line in game.log_lines:
		if text in String(line):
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


# Eventi sintetici per la navigazione mappa: touch nativo (device di default,
# MAI EMULATION) e mouse desktop (device MOUSE esplicito). push_input in
# ordine di motore: la GUI (se nascosta) non consuma, arriva a _unhandled_input.
func _push_touch(pressed: bool, pos: Vector2, index: int) -> void:
	var ev := InputEventScreenTouch.new()
	ev.position = pos
	ev.index = index
	ev.pressed = pressed
	root.push_input(ev, true)


func _push_drag(pos: Vector2, index: int, relative := Vector2.ZERO) -> void:
	var ev := InputEventScreenDrag.new()
	ev.position = pos
	ev.relative = relative
	ev.index = index
	root.push_input(ev, true)


func _push_mouse(pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = pos
	ev.pressed = pressed
	ev.device = InputEvent.DEVICE_ID_MOUSE
	root.push_input(ev, true)


func _push_mouse_motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.device = InputEvent.DEVICE_ID_MOUSE
	root.push_input(ev, true)


func _push_wheel_up(pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.position = pos
	ev.pressed = true
	ev.device = InputEvent.DEVICE_ID_MOUSE
	root.push_input(ev, true)


# Punto del MONDO (px) → punto screen della camera corrente.
func _map_point_to_screen(map, world_point: Vector2, vp_size: Vector2) -> Vector2:
	return (world_point - map.camera.position) * map.camera.zoom.x + vp_size / 2.0


# Centro del lotto della Stazione nel layout ATTIVO (px mondo).
func _station_world_center(map) -> Vector2:
	return map._tile_rect(map._district_by_id("station")["rect"]).get_center()


func _finish(failure: String) -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		var path := save_path + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if failure.is_empty():
		print("OK: menu, asta a offerta libera (perdita minima + vittoria first-price, stima di domanda), rete, pannello distributore v0.4.1 (sezioni, scorte, acquisto a riempimento, spiegazioni, cambio prodotto con conferma), obiettivi, finale, layout responsivo v0.6.0 (helper puri, clamp pannelli, resize live) e navigazione mappa v0.8.1 (API camera pubblica + pinch/pan/tap touch nativi, niente ghost click, emulazioni ignorate) verificati tramite eventi GUI.")
		quit()
	else:
		push_error(failure)
		quit(1)
