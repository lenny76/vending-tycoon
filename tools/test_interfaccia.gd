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
#  3. Vista Rete con il margine della Stazione; rinnovo delle concessioni
#     scadute (v0.9) dalla vista Rete («Rinnova…» + suggerimento in cima) e
#     dal pannello del distributore («Rinnova concessione…»): il pulsante
#     apre il modal di rinnovo esistente e il rinnovo scala cassa e giorni.
#  4. Pannello del distributore v0.4.1:
#     - sezioni PRODOTTO / SCORTE riconoscibili e suggerimento del giorno 1;
#     - icone del catalogo, unità presenti/mancanti, costo unitario e totale;
#     - «Compra scorte» a riempimento completo con effetto su cassa e stato;
#     - spiegazioni visibili a pieno / fondi insufficienti / guasto;
#     - cambio prodotto con conferma (nessuna perdita accidentale di scorte)
#       e annullamento che lascia tutto invariato.
#  5. Nessuna modalità carriera: il pulsante degli obiettivi non esiste e
#     l'avanzamento giorno resta sempre possibile (anche in stato irrecuperabile).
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
#  8. Multi-distributore per locazione (issue #12): intestazione «Potenziale
#     N passaggi/giorno · Distributori k/max», selettore slot con prodotto/
#     scorte/stato, comandi (prodotto, scorte, prezzo, riparazione) sullo
#     slot selezionato, domanda per prodotto con «non coperto»/preferiti e
#     bacino condiviso senza raddoppio, CTA «Installa dal magazzino»
#     (installazione gratuita dal magazzino, issue #21), «Rimuovi
#     distributore» che riporta la macchina in magazzino senza rimborso
#     (issue #22), riga «Posti: fino a N distributori» in bando/accordo,
#     conteggio totale distributori nella vista Rete e lista magazzino con
#     k<max.
#  9. Città viva (issue #18): propagazione di orario e transito alla mappa
#     (_sync_city_clock → set_time_of_day/set_traffic), pop-up «+€» delle
#     vendite (spawn/clear, locazione inesistente rifiutata) e furgone
#     decorativo alla fermata delle consegne (show/clear_delivery_stops).
#  10. Overlay «Rete» (issue #64): chip distance con legenda, pannello HUD
#     con lista sedi possedute e dettaglio focus/anteprima (fasce, raggio,
#     «senza squadre»), isolamento da riga e da tocco mappa, autovalidazione
#     del focus, anteprime di copertura dai modal sede (potenziamento, acquisto
#     lotto libero, trasferimento) e layout portrait 430×930 senza sovrapposizioni.
#
# Usa un percorso di salvataggio ISOLATO (univoco per run) e lo ripulisce a
# fine test: non tocca i dati del giocatore.
# ---------------------------------------------------------------------------

var save_path := ""
var manual_path := ""
const Design := preload("res://src/VendingTheme.gd")


func _initialize() -> void:
	_run.call_deferred()


func _contrast(ink: Color, paper: Color) -> float:
	var a := ink.srgb_to_linear().get_luminance()
	var b := paper.srgb_to_linear().get_luminance()
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


func _style_contract_error() -> String:
	var hover_face := Design.RAISED.lightened(0.13)
	for ink: Color in [Design.TEXT, Design.DIM, Design.OK, Design.WARN, Design.ALERT]:
		if _contrast(ink, hover_face) < 4.5:
			return "Tema: testo o stato sotto contrasto AA sul fondo hover: #%s." % ink.to_html(false)
	if _contrast(Design.INK, Design.ACCENT.darkened(0.10)) < 4.5:
		return "Tema: contrasto sotto AA sulla CTA premuta."
	if _contrast(Design.FOCUS, hover_face) < 3.0:
		return "Tema: indicatore del focus sotto 3:1."
	var plot := Rect2(7, 7, 140, 60)
	var bars := MainApp.weekly_bar_rects([-10, 0, 20], plot)
	var zero := plot.get_center().y
	if bars.size() != 3 or not is_equal_approx(bars[0].position.y, zero) \
			or not is_equal_approx(bars[2].end.y, zero) or bars[1].size.y != 0.0 \
			or not is_equal_approx(bars[2].size.y, bars[0].size.y * 2.0):
		return "Grafico: zero, segno o scala comune non rispettati."
	return ""


func _run() -> void:
	save_path = "user://test_interfaccia_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	SaveSystem.save_path = save_path
	manual_path = save_path + ".manual"
	SaveSystem.manual_save_path = manual_path
	var review := _style_contract_error()
	if not review.is_empty():
		_finish(review)
		return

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
		_finish("La card del menu su 200×720 deve clampare a 168 (vp-32).")
		return
	# Splash (fix v0.24): l'arte orizzontale 16:9 e quella verticale dedicata
	# 1080×1920 per il mobile devono esistere (su portrait la seconda evita il
	# taglio laterale del cover).
	var splash_ok := MainApp.SPLASH_ART.get_size() == Vector2(1280, 720) \
			and ResourceLoader.exists(MainApp.SPLASH_ART_PORTRAIT_PATH)
	if splash_ok:
		var portrait_splash: Resource = load(MainApp.SPLASH_ART_PORTRAIT_PATH)
		splash_ok = portrait_splash is Texture2D \
				and (portrait_splash as Texture2D).get_size() == Vector2(1080, 1920)
	if not splash_ok:
		_finish("Splash: manca l'arte verticale dedicata 1080×1920 per il mobile.")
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
	# Link alla repo (issue #16): presente a menu aperto, in basso a sinistra,
	# con l'URL giusto (non viene cliccato: aprirebbe davvero il browser).
	var repo_link := _find_button(app.menu_root, "Codice su GitHub")
	if repo_link == null or not repo_link.visible:
		_finish("Il menu deve mostrare il link «Codice su GitHub» (issue #16).")
		return
	if app.REPO_URL != "https://github.com/lenny76/vending-tycoon":
		_finish("REPO_URL deve puntare alla pagina GitHub della repo.")
		return
	var vp_menu: Vector2 = app.get_viewport_rect().size
	var link_rect := repo_link.get_global_rect()
	if link_rect.position.y < vp_menu.y * 0.6 or link_rect.position.x > vp_menu.x * 0.5 \
			or link_rect.end.y > vp_menu.y + 0.5:
		_finish("Il link GitHub deve stare nell'angolo in basso a sinistra del menu (%s su %s)." \
				% [str(link_rect), str(vp_menu)])
		return
	if link_rect.size.y < 44.0:
		_finish("Il link GitHub deve avere target touch di almeno 44 px (trovati %.0f)." % link_rect.size.y)
		return
	_click(app.menu_settings.get_global_rect().get_center())
	await process_frame
	if not app.menu_settings_contents.visible or app.menu_contents.visible or app._volume_sliders.size() != 4 \
			or not app._volume_sliders.has("musica") \
			or app._musica_toggle == null or app._suoni_toggle == null \
			or not app._musica_toggle.button_pressed or not app._suoni_toggle.button_pressed:
		_finish("Impostazioni deve raccogliere volumi (musica ed effetti) e interruttori Musica/Effetti sonori.")
		return
	var diag_error: String = await _test_diagnostics_from_menu(app)
	if not diag_error.is_empty():
		_finish(diag_error)
		return
	_click(app.menu_settings_back.get_global_rect().get_center())
	await process_frame
	# Il percorso verifica le etichette delle scorte a tariffa base: isola
	# questa fixture da un primo blocco di inflazione estratto a caso.
	app.seed_input.text = "42"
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
	diag_error = await _test_diagnostics_in_game(app)
	if not diag_error.is_empty():
		_finish(diag_error)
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
	# Il bando nasconde le stime prima dell'indagine; resta visibile
	# il range indicativo (non l'offerta esatta del concorrente).
	if not _modal_has_text(app, "Domanda non analizzata") or _modal_has_text(app, "vendite/giorno"):
		_finish("Il bando deve nascondere la stima di domanda non analizzata.")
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
	await process_frame
	await process_frame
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
	await process_frame
	await process_frame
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
	# Issue #43: la Rete apre la Panoramica (numeri chiave); le righe per
	# locazione vivono nella scheda Concessioni.
	if app._network_tab != 0 or not _modal_has_text(app, "Incassi (7 gg)"):
		_finish("La vista Rete deve aprire la scheda Panoramica con i numeri chiave (issue #43).")
		return
	if not _press_network_tab(app, "Concessioni"):
		_finish("La vista Rete non espone la scheda «Concessioni» (issue #43).")
		return
	await process_frame
	var station_shown := false
	for label in app.modal_panel.find_children("*", "Label", true, false):
		if label.text.begins_with("Stazione · Margine"):
			station_shown = true
	if not station_shown:
		_finish("La vista Rete non mostra il margine della Stazione.")
		return

	# --- Rinnovo dalla vista Rete (v0.9): con concessione scaduta la riga
	# espone «Rinnova…» e in cima al modal un suggerimento; il pulsante apre il
	# modal di rinnovo esistente e rinnova davvero (cassa, giorni, contatore).
	# Il flusso riprende subito dopo: la Stazione è di nuovo rinnovata, quindi
	# i clic sulla mappa possono piazzare il distributore come prima.
	app._hide_modal()
	game._location("station")["concessione"]["scaduta"] = true
	var fee: float = game.renew_cost("station")
	var cash_before_renew: float = game.cash
	var day_before_renew: int = game.day
	var station_durata := int(game._location("station")["durata"])
	for button in app.find_children("*", "Button", true, false):
		if button.text == "Rete":
			_click(button.get_global_rect().get_center())
			break
	if not app.modal_panel.visible:
		_finish("Il pulsante Rete non riapre il riepilogo dopo la scadenza.")
		return
	await process_frame  # il layout dei nodi appena costruiti arriva al frame successivo
	if app._network_tab != 0:
		_finish("La vista Rete deve riaprirsi dalla Panoramica (issue #43).")
		return
	if not _modal_has_text(app, "Concessioni scadute: premi «Rinnova…»"):
		_finish("La vista Rete non suggerisce come rinnovare le concessioni scadute.")
		return
	var rete_renew_btn := _find_button(app.modal_panel, "Rinnova…")
	if rete_renew_btn == null:
		_finish("La Panoramica della Rete non ha il pulsante «Rinnova…» per la Stazione scaduta (issue #43).")
		return
	# Anche la scheda Concessioni mostra l'avviso di scadenza e «Rinnova…».
	if not _press_network_tab(app, "Concessioni"):
		_finish("La vista Rete non espone la scheda «Concessioni» (issue #43).")
		return
	await process_frame
	if not _modal_has_text(app, "Rinnova entro il giorno"):
		_finish("La scheda Concessioni deve segnalare la concessione scaduta (issue #43).")
		return
	if _find_button(app.modal_panel, "Rinnova…") == null:
		_finish("La scheda Concessioni deve esporre «Rinnova…» per la Stazione scaduta (issue #43).")
		return
	if not _press_network_tab(app, "Panoramica"):
		_finish("La vista Rete non torna alla scheda Panoramica (issue #43).")
		return
	await process_frame
	rete_renew_btn = _find_button(app.modal_panel, "Rinnova…")
	if rete_renew_btn == null:
		_finish("La Panoramica della Rete non ha il pulsante «Rinnova…» per la Stazione scaduta (issue #43).")
		return
	_click(rete_renew_btn.get_global_rect().get_center())
	if not (app.modal_panel.visible and _modal_has_text(app, "Concessione scaduta — Stazione")):
		# Click sintetico assorbito: attiviamo il segnale (stesso handler reale).
		rete_renew_btn.pressed.emit()
	if not app.modal_panel.visible or not _modal_has_text(app, "Concessione scaduta — Stazione"):
		_finish("«Rinnova…» dalla vista Rete non apre il modal di rinnovo della Stazione.")
		return
	var renew_modal_btn := _find_button(app.modal_panel, "Rinnova (€")
	if renew_modal_btn == null:
		_finish("Il modal di rinnovo non mostra il pulsante «Rinnova (€…)».")
		return
	renew_modal_btn.pressed.emit()
	var renewed_c: Dictionary = game._location("station")["concessione"]
	if bool(renewed_c["scaduta"]):
		_finish("Il rinnovo dalla vista Rete deve togliere la scadenza.")
		return
	if int(renewed_c["rinnovi"]) != 1:
		_finish("Il rinnovo dalla vista Rete deve contare un rinnovo (trovati %d)." % int(renewed_c["rinnovi"]))
		return
	if int(renewed_c["scade_al"]) != day_before_renew + station_durata:
		_finish("Dopo il rinnovo la concessione deve durare %d giorni (scade_al %d, atteso %d)." \
				% [station_durata, int(renewed_c["scade_al"]), day_before_renew + station_durata])
		return
	if not is_equal_approx(game.cash, cash_before_renew - fee):
		_finish("Il rinnovo dalla vista Rete deve scalare €%.2f (trovata variazione €%.2f)." \
				% [fee, cash_before_renew - game.cash])
		return
	if not app._network_open or app._network_tab != 0 or app.panel.visible:
		_finish("Dopo il rinnovo dalla vista Rete si deve tornare alla Panoramica.")
		return

	# Seconda città cliccabile (issue #21): il click su un lotto attivo senza
	# distributori apre il PANNELLO (niente più acquisto diretto dalla mappa);
	# l'installazione passa dal magazzino della sede.
	app._hide_modal()
	_click(station_point)
	if not app.panel.visible:
		_finish("Il clic sulla mappa non ha aperto il pannello della Stazione.")
		return
	if game._location("station")["machine"] != null:
		_finish("Il click sulla mappa non deve installare distributori in diretta (issue #21).")
		return
	# Fixture (issue #21): un distributore pronto in magazzino, come dopo
	# l'acquisto nella Sede → «Magazzino distributori».
	if not game.buy_hq("hq_centro") or not game.manage_warehouse("hq_centro", "buy"):
		_finish("Fixture Stazione: sede e distributore a magazzino necessari.")
		return
	app._rebuild_panel()
	var install_station := _find_button(app.panel, "Installa dal magazzino")
	if install_station == null or install_station.disabled:
		_finish("Con una macchina a magazzino il pannello deve offrire «Installa dal magazzino» (issue #21).")
		return
	var cash_station: float = game.cash
	install_station.pressed.emit()
	var machine: Dictionary = game._location("station")["machine"]
	if machine.is_empty():
		_finish("L'installazione dal magazzino non ha piazzato il distributore alla Stazione.")
		return
	if not is_equal_approx(game.cash, cash_station):
		_finish("Installare dal magazzino non deve addebitare la cassa (issue #21).")
		return
	# Issue #12: il pannello può contenere più OptionButton (catalogo prodotti
	# e priorità consegne); il catalogo si riconosce dal numero di voci.
	var prod_opt := _product_option_of(app)
	if prod_opt == null:
		_finish("Il distributore non mostra il catalogo dei prodotti.")
		return
	for index in range(prod_opt.item_count):
		var icon: Texture2D = prod_opt.get_item_icon(index)
		if icon == null or icon.get_size() != Vector2(16, 16):
			_finish("Icona del prodotto mancante o di dimensione errata.")
			return
	# Issue #63 (v0.22): la scheda illustrata del pannello mostra il tipo di
	# distributore giusto per il prodotto (qui acqua => bibite).
	var hero_type := ""
	for node in app.panel.find_children("*", "TextureRect", true, false):
		if node.has_meta("machine_type"):
			hero_type = String(node.get_meta("machine_type"))
	if hero_type != "drinks":
		_finish("Issue #63: il pannello del distributore (acqua) deve mostrare l'illustrazione bibite (trovato '%s')." % hero_type)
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
	# Unità presenti/mancanti, costo unitario e totale (acqua: capienza × €0.25).
	if not _panel_has_text(app, "0/%d unità" % GameData.MACHINE_CAPACITY):
		_finish("Il pannello non mostra le unità presenti (0/%d)." % GameData.MACHINE_CAPACITY)
		return
	if not _panel_has_text(app, "Presenti: 0 · da comprare: %d" % GameData.MACHINE_CAPACITY):
		_finish("Il pannello non mostra le unità presenti e mancanti.")
		return
	if not _panel_has_text(app, "Costo unitario €0.25 · totale €%.2f" % (GameData.MACHINE_CAPACITY * 0.25)):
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

	# Acquisto a riempimento: capienza unità, costo capienza × €0.25, stato
	# successivo a pieno.
	var water_full_cost := float(GameData.MACHINE_CAPACITY) * 0.25
	var cash_before: float = game.cash
	if not _click_button_containing(app.panel, "Compra scorte"):
		_finish("Il pulsante «Compra scorte» non è stato trovato nel pannello.")
		return
	if int(machine["stock"]) != GameData.MACHINE_CAPACITY:
		_finish("«Compra scorte» non ha riempito il distributore (stock %d)." % int(machine["stock"]))
		return
	if not is_equal_approx(game.cash, cash_before - water_full_cost):
		_finish("«Compra scorte» ha scalato €%.2f invece di €%.2f." % [cash_before - game.cash, water_full_cost])
		return
	if not _panel_has_text(app, "%d/%d unità" % [GameData.MACHINE_CAPACITY, GameData.MACHINE_CAPACITY]) \
			or not _panel_has_text(app, "Presenti: %d" % GameData.MACHINE_CAPACITY):
		_finish("Dopo l'acquisto il pannello non mostra le scorte al completo.")
		return
	if _find_button(app.panel, "Scorte piene") == null:
		_finish("A scorte piene il pulsante deve mostrare «Scorte piene».")
		return
	if not _panel_has_text(app, "Scorte al massimo"):
		_finish("A scorte piene il pannello deve spiegare che non c'è nulla da comprare.")
		return

	# --- Rinnovo dal pannello (v0.9): concessione scaduta con il pannello già
	# aperto — il CTA prominente «Rinnova concessione…» apre il modal di
	# rinnovo; dopo il rinnovo la scadenza torna via e il pannello continua.
	# I controlli successivi sulla cassa sono relativi (cash_coffee), quindi
	# l'addebito del rinnovo non li sballa.
	game._location("station")["concessione"]["scaduta"] = true
	app._rebuild_panel()
	await process_frame  # i controlli appena ricostruiti hanno bisogno del layout
	var panel_renew_btn := _find_button(app.panel, "Rinnova concessione…")
	if panel_renew_btn == null:
		_finish("Con concessione scaduta il pannello deve mostrare «Rinnova concessione…».")
		return
	_click(panel_renew_btn.get_global_rect().get_center())
	if not (app.modal_panel.visible and _modal_has_text(app, "Concessione scaduta — Stazione")):
		# Click sintetico fragile: attiviamo il segnale (stesso handler reale).
		panel_renew_btn.pressed.emit()
	if not app.modal_panel.visible or not _modal_has_text(app, "Concessione scaduta — Stazione"):
		_finish("«Rinnova concessione…» dal pannello non apre il modal di rinnovo della Stazione.")
		return
	var panel_renew_modal_btn := _find_button(app.modal_panel, "Rinnova (€")
	if panel_renew_modal_btn == null:
		_finish("Il modal di rinnovo aperto dal pannello non mostra «Rinnova (€…)».")
		return
	panel_renew_modal_btn.pressed.emit()
	if bool(game._location("station")["concessione"]["scaduta"]):
		_finish("Il rinnovo dal pannello deve togliere la scadenza.")
		return
	if app.modal_panel.visible:
		_finish("Dopo il rinnovo dal pannello il modal deve chiudersi.")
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
	var opt_after := _product_option_of(app)
	if opt_after == null or opt_after.selected != coffee_index:
		_finish("Dopo il cambio, il selettore del pannello deve mostrare il nuovo prodotto.")
		return

	# Rifornisce di nuovo (caffè: capienza × €0.50) e verifica l'avviso di perdita.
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
	var coffee_full_cost := float(GameData.MACHINE_CAPACITY) * 0.50
	if not is_equal_approx(game.cash, cash_coffee - coffee_full_cost):
		_finish("Il secondo acquisto ha scalato €%.2f invece di €%.2f." % [cash_coffee - game.cash, coffee_full_cost])
		return
	if not _panel_has_text(app, "cambiare prodotto le fa perdere"):
		_finish("Con scorte residue il pannello deve avvisare della perdita al cambio prodotto.")
		return

	app._hide_panel()
	await process_frame
	# Nessuna modalità carriera: il pulsante degli obiettivi non deve più esistere.
	var old_objectives_title := "Obiett" + "ivi"
	for node in app.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text.contains(old_objectives_title) or button.text.contains("Obiett."):
			_finish("Il pulsante degli obiettivi non deve più esistere (carriera rimossa).")
			return
	app._hide_modal()
	if app.next_day.disabled or app.auto_day.disabled:
		_finish("Avanza giorno e Auto devono restare abilitati senza carriera.")
		return
	# Cassa momentaneamente a zero: il finale scatta solo a fine giornata.
	# Il caso di bancarotta reale è verificato in _test_bancarotta.
	var old_cash: float = game.cash
	game.cash = 0.0
	game.changed.emit()
	if game.is_bankrupt() or app.next_day.disabled or app.auto_day.disabled or app.modal_panel.visible:
		_finish("Saldo zero prima della chiusura del giorno: UI ancora operativa (#39).")
		return
	game.cash = old_cash
	game.changed.emit()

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
		# Modali mobile (issue #27): in portrait NON si forza più tutto il testo
		# a 15 px — resta la gerarchia del desktop (titolo 16, corpo 13,
		# dettagli 12, CTA 15) e i pulsanti mantengono l'area touch da 44 px.
		app._show_network()
		await process_frame
		await process_frame
		var net_title := _modal_label_with(app, "La tua rete · ultimi 7 giorni")
		if net_title == null or net_title.get_theme_font_size("font_size") != MainApp.MODAL_TITLE_SIZE:
			_finish("In portrait il titolo dei modali deve restare a %d px (issue #27)." \
					% MainApp.MODAL_TITLE_SIZE)
			return
		var net_desc := _modal_label_with(app, "Margine = incassi − spese")
		if net_desc == null or net_desc.get_theme_font_size("font_size") != MainApp.MODAL_BODY_SIZE:
			_finish("In portrait il corpo dei modali deve restare a %d px (issue #27)." \
					% MainApp.MODAL_BODY_SIZE)
			return
		for node in app.modal_panel.find_children("*", "Label", true, false):
			var ml := node as Label
			if ml != null and ml.visible and ml != net_title \
					and ml.get_theme_font_size("font_size") > 14:
				_finish("In portrait nessun testo dei modali oltre 14 px (issue #27): «%s» a %d px." \
						% [ml.text.left(30), ml.get_theme_font_size("font_size")])
				return
		for node in app.modal_panel.find_children("*", "Button", true, false):
			var mb := node as Button
			if mb != null and mb.visible and mb.custom_minimum_size.y < 44.0:
				_finish("In portrait i pulsanti dei modali mantengono l'area touch da 44 px (issue #27).")
				return
		# Issue #43: anche le altre schede della Rete mantengono gerarchia e
		# area touch in portrait.
		for tab_name in ["Concessioni", "Sede", "Distributori", "Contabilità", "Domanda"]:
			if not _press_network_tab(app, tab_name):
				_finish("In portrait la vista Rete non espone la scheda «%s» (issue #43)." % tab_name)
				return
			await process_frame
			await process_frame
			var tab_title := _modal_label_with(app, "Domanda della città" if tab_name == "Domanda" else "La tua rete ·")
			if tab_title == null or tab_title.get_theme_font_size("font_size") != MainApp.MODAL_TITLE_SIZE:
				_finish("In portrait il titolo della scheda %s deve restare a %d px (issue #43)." \
						% [tab_name, MainApp.MODAL_TITLE_SIZE])
				return
			for node in app.modal_panel.find_children("*", "Label", true, false):
				var ml2 := node as Label
				if ml2 != null and ml2.visible and ml2 != tab_title \
						and ml2.get_theme_font_size("font_size") > 14:
					_finish("In portrait nessun testo oltre 14 px nella scheda %s (issue #43): «%s» a %d px." \
							% [tab_name, ml2.text.left(30), ml2.get_theme_font_size("font_size")])
					return
			for node in app.modal_panel.find_children("*", "Button", true, false):
				var mb2 := node as Button
				if mb2 != null and mb2.visible and mb2.custom_minimum_size.y < 44.0:
					_finish("In portrait i pulsanti della scheda %s devono avere area touch ≥ 44 px (issue #43)." \
							% tab_name)
					return
		app._hide_modal()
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
	# Il fit della città più alta lascia l'asse x interamente a schermo:
	# trascina lungo un asse effettivamente scorrevole.
	var pan_dir := Vector2.LEFT if vp_size.x / zp < world_w else Vector2.UP
	var p1 := p0 + pan_dir * 50.0
	_push_touch(true, p0, 0)
	_push_drag(p0 + pan_dir * 20.0, 0)
	_push_drag(p1, 0)
	_push_touch(false, p1, 0)
	var hxp: float = vp_size.x / (2.0 * zp)
	var hyp: float = vp_size.y / (2.0 * zp)
	var target_pan := cam0 - pan_dir * 50.0 / zp
	var atteso_pan := Vector2(
		world_w / 2.0 if hxp * 2.0 >= world_w else clampf(target_pan.x, hxp, world_w - hxp),
		world_h / 2.0 if hyp * 2.0 >= world_h else clampf(target_pan.y, hyp, world_h - hyp))
	if atteso_pan.is_equal_approx(cam0) or map.camera.position.distance_to(atteso_pan) > 0.5:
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
	var residual_drag := fa + Vector2(-50.0, 0.0) + pan_dir * 40.0
	_push_touch(false, fb + Vector2(50.0, 0.0), 1)
	_push_drag(residual_drag, 0)
	_push_touch(false, residual_drag, 0)
	if int(click_log["n"]) != ng:
		_finish("Il rilascio dopo pinch→pan non deve produrre click.")
		return
	if map.camera.position == cam_g:
		_finish("Dopo il pinch, il dito residuo deve poter fare pan.")
		return

	# Puntamento (ancoraggio) dello zoom: il punto del mondo sotto la ancora
	# resta fisso finché non interviene il clamp. Parti da uno zoom che lasci
	# spazio su entrambi gli assi, anche con una mappa più alta della finestra.
	map.reset_camera_view()
	var anchor_zoom := maxf(vp_size.x / world_w, vp_size.y / world_h) * 1.12
	map._zoom_at(vp_size / 2.0, anchor_zoom / map.camera.zoom.x)
	var anchor := vp_size / 2.0 + Vector2(-110.0, -80.0)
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
	ev_emm.position = emu_point + pan_dir * 40.0
	ev_emm.device = InputEvent.DEVICE_ID_EMULATION
	root.push_input(ev_emm, true)
	var ev_em2 := InputEventMouseButton.new()
	ev_em2.button_index = MOUSE_BUTTON_LEFT
	ev_em2.position = emu_point + pan_dir * 80.0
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
	_push_mouse_motion(pm + pan_dir * 30.0)
	_push_mouse_motion(pm + pan_dir * 70.0)
	_push_mouse(false, pm + pan_dir * 70.0)
	var hzm: float = vp_size.x / (2.0 * zm)
	var hym: float = vp_size.y / (2.0 * zm)
	var target_mouse_pan := cam_m - pan_dir * 70.0 / zm
	var atteso_m := Vector2(
		world_w / 2.0 if hzm * 2.0 >= world_w else clampf(target_mouse_pan.x, hzm, world_w - hzm),
		world_h / 2.0 if hym * 2.0 >= world_h else clampf(target_mouse_pan.y, hym, world_h - hym))
	if atteso_m.is_equal_approx(cam_m) or map.camera.position.distance_to(atteso_m) > 0.5:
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

	# --- Modali compatti (issue #7): niente testo ridondante né scroll annidati -
	# Caso tipico: una sede con squadra e UNA concessione attiva con distributore.
	# Per ciascun modal principale si verifica, dopo il layout reale:
	#  - nessuno ScrollContainer annidato nel contenuto;
	#  - il bordo inferiore dei figli del contenuto rientra nell'altezza interna
	#    del modal 500×490 (bounds reali, tolleranza 2 px: non dipende dai font);
	#  - il pannello non cresce oltre 490 px in desktop 1280×720.
	app._hide_modal()
	app._hide_panel()
	app.seed_input.text = "12345"
	app._start_new_game()
	await process_frame
	game.cash = 2000.0
	game.reputation = 60.0
	if not game.buy_hq("hq_centro") or not game.manage_hq("hq_centro", "buy_van") \
			or not game.manage_hq("hq_centro", "hire"):
		_finish("Fixture modali (issue #7): impossibile preparare sede e squadra.")
		return
	game.sign_agreement("gym")
	if not bool(game._location("gym")["unlocked"]):
		_finish("Fixture modali (issue #7): impossibile attivare la concessione Palestra.")
		return
	game.manage_warehouse("hq_centro", "buy")  # issue #21: distributore pronto in magazzino
	game.buy_machine("gym")
	if game._location("gym")["machine"] == null:
		_finish("Fixture modali (issue #7): impossibile installare il distributore.")
		return
	game.restock("gym")
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	app._layout_responsive(Vector2(1280, 720))

	# Rete con 1 concessione attiva (issue #7/#43): schede nell'ordine
	# previsto, tab attivo evidenziato, KPI coerenti con
	# game.location_finances, voci a zero omesse e fit in 1280×720 su tutte
	# le schede.
	app._hide_modal()
	app._show_network()
	await process_frame
	await process_frame
	if app._network_tab != 0:
		_finish("La vista Rete deve aprirsi sulla scheda Panoramica (issue #43).")
		return
	var net_tabs: Array[Button] = []
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var tab_btn := node as Button
		if tab_btn.visible and tab_btn.has_meta("network_tab"):
			net_tabs.append(tab_btn)
	if net_tabs.size() != 6:
		_finish("La vista Rete deve mostrare 6 schede (trovate %d)." % net_tabs.size())
		return
	var tab_texts: Array[String] = []
	for tab_btn in net_tabs:
		tab_texts.append(tab_btn.text)
	if tab_texts != ["Panoramica", "Concessioni", "Sede", "Distributori", "Contabilità", "Domanda"]:
		_finish("Schede della Rete mancanti o fuori ordine: %s." % str(tab_texts))
		return
	var active_tab_btn := _network_tab_button(app, "Panoramica")
	if active_tab_btn == null \
			or active_tab_btn.get_theme_color("font_color") != MapData.COL["highlight"]:
		_finish("La scheda attiva della Rete deve essere evidenziata (issue #43).")
		return
	var fit_err := _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Vista Rete Panoramica (issue #7/#43): " + fit_err)
		return
	# Controllo sintetico di compattezza: descrizione breve (niente coda
	# didattica sugli esclusi) e linguaggio esplicito.
	var net_desc := _modal_label_with(app, "Margine = incassi − spese")
	if net_desc == null or net_desc.text.length() > 90 \
			or net_desc.text.contains("Acquisti, vendite"):
		_finish("La descrizione della Rete non è stata accorciata (issue #7).")
		return
	# KPI della Panoramica coerenti con game.location_finances (issue #43).
	var fin_gym: Dictionary = game.location_finances("gym")
	var exp_rev := float(fin_gym["revenue"])
	var exp_spese := float(fin_gym["stock_cost"]) + float(fin_gym["rent"]) \
			+ float(fin_gym["maintenance"])
	var exp_margin := exp_rev - exp_spese
	if not _modal_has_text(app, "Distributori totali: 1"):
		_finish("La Panoramica deve mostrare i distributori totali (issue #12/#43).")
		return
	if not _modal_has_text(app, "Concessioni attive: 1"):
		_finish("La Panoramica deve mostrare le concessioni attive (issue #43).")
		return
	if not _modal_has_text(app, "Incassi (7 gg): €%.2f" % exp_rev) \
			or not _modal_has_text(app, "Spese (7 gg): €%.2f" % exp_spese) \
			or not _modal_has_text(app, "Margine = incassi − spese: %+.2f €" % exp_margin):
		_finish("I KPI della Panoramica devono coincidere con game.location_finances (issue #43).")
		return
	var net_margin_lbl := _modal_label_with(app, "Margine = incassi − spese:")
	var exp_color := MainApp.COL_ALERT if exp_margin < 0.0 else MainApp.COL_OK
	if net_margin_lbl == null or net_margin_lbl.modulate != exp_color:
		_finish("Il margine della Panoramica deve avere il colore del segno (issue #43).")
		return
	# Scheda Concessioni: righe locazione, margine colorato, voci a zero
	# omesse (issue #7), fit.
	if not _press_network_tab(app, "Concessioni"):
		_finish("La vista Rete non espone la scheda «Concessioni» (issue #43).")
		return
	await process_frame
	await process_frame
	if app._network_tab != 1:
		_finish("Premere «Concessioni» deve attivare l'omonima scheda (issue #43).")
		return
	if _modal_has_text(app, "Incassi (7 gg):"):
		_finish("La scheda Concessioni non deve mostrare i KPI della Panoramica (issue #43).")
		return
	var gym_margin_lbl := _modal_label_with(app, "Palestra · Margine")
	if gym_margin_lbl == null:
		_finish("La scheda Concessioni deve mostrare la riga della Palestra (issue #43).")
		return
	var gym_net := float(fin_gym["net"])
	if gym_margin_lbl.modulate != (MainApp.COL_ALERT if gym_net < 0.0 else MainApp.COL_OK):
		_finish("Il margine 7 gg della concessione deve essere colorato secondo il segno (issue #43).")
		return
	if _modal_has_text(app, "Incassi €0.00") or _modal_has_text(app, "Canoni €0.00") \
			or _modal_has_text(app, "Riparazioni €0.00"):
		_finish("La vista Rete deve omettere le voci a zero (issue #7).")
		return
	fit_err = _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Vista Rete Concessioni (issue #7/#43): " + fit_err)
		return
	# Scheda Sede: elenco delle sedi e costi aggregati.
	if not _press_network_tab(app, "Sede"):
		_finish("La vista Rete non espone la scheda «Sede» (issue #43).")
		return
	await process_frame
	await process_frame
	if app._network_tab != 2:
		_finish("Premere «Sede» deve attivare l'omonima scheda (issue #43).")
		return
	if _modal_has_text(app, "Palestra · Margine"):
		_finish("La scheda Sede non deve mostrare le righe delle concessioni (issue #43).")
		return
	if not _modal_has_text(app, "Garage centrale · Liv. 1") \
			or not _modal_has_text(app, "Squadre: 1 · €%.2f/giorno" % game.hq_site_daily_cost("hq_centro")) \
			or not _modal_has_text(app, "Totale 7 gg (sedi, flotta e stipendi): €%.2f" % float(game.hq_cost_7d())) \
			or not _modal_has_text(app, "Trasporti (7 gg): €%.2f" % game.hq_delivery_cost_7d()) \
			or _find_button(app.modal_panel, "Gestisci") == null:
		_finish("La scheda Sede deve mostrare livello, squadre, costi e gestione della sede.")
		return
	fit_err = _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Vista Rete Sede (issue #7/#43): " + fit_err)
		return
	# Ritorno alla Panoramica: il contenuto cambia di nuovo e i KPI ricompaiono.
	if not _press_network_tab(app, "Panoramica"):
		_finish("La vista Rete non torna alla scheda Panoramica (issue #43).")
		return
	await process_frame
	if not _modal_has_text(app, "Incassi (7 gg):"):
		_finish("Tornando alla Panoramica devono ricomparire i KPI (issue #43).")
		return
	# Evidenza del margine positivo (verde COL_OK): fixture temporanea sul
	# record finanziario, ripristinata subito dopo.
	var rec_gym: Dictionary = game._finance_record("gym")
	var rev_before := float(rec_gym["revenue"])
	rec_gym["revenue"] = exp_spese + 50.0
	game.changed.emit()
	await process_frame
	var pos_margin_lbl := _modal_label_with(app, "Margine = incassi − spese:")
	if pos_margin_lbl == null or pos_margin_lbl.modulate != MainApp.COL_OK \
			or not _modal_has_text(app, "Margine = incassi − spese: +50.00 €"):
		_finish("Il margine positivo della Panoramica deve essere verde (COL_OK, issue #43).")
		rec_gym["revenue"] = rev_before
		return
	rec_gym["revenue"] = rev_before
	app._hide_modal()

	# Bando pubblico: righe unite, nessuna frase didattica lunga, child count ridotto.
	app._hide_modal()
	app._on_district_clicked("station")
	await process_frame
	await process_frame
	fit_err = _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Bando (issue #7): " + fit_err)
		return
	if _modal_has_text(app, "Offrire meno rischia") \
			or _modal_has_text(app, "Vincendo paghi") \
			or _modal_has_text(app, "Durata: "):
		_finish("Il bando contiene ancora righe ridondanti (issue #7).")
		return
	if app.modal_panel.get_child(0).get_child_count() > 14:
		_finish("Il bando ha ancora troppe righe nel modal (%d; issue #7)." \
				% app.modal_panel.get_child(0).get_child_count())
		return

	# Squadra consegne (senza scroll interno nel caso tipico). Issue #25: il
	# controllo di fit si fa con un tecnico in forza (riga in più + voce
	# costi «tecnici»), il caso più alto del modal; poi lo si congeda per
	# non alterare il resto del test.
	app._hide_modal()
	if not game.manage_hq("hq_centro", "hire_tech"):
		_finish("Fixture issue #25: impossibile assumere un tecnico per il modal Squadra.")
		return
	app._show_hq_site("hq_centro")
	app._show_delivery_team("hq_centro")
	await process_frame
	await process_frame
	fit_err = _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Squadra consegne con tecnico (issue #7/#25): " + fit_err)
		return
	# Issue #25: il modal Squadra offre anche assunzione e congedo tecnici
	# (stesso pattern degli operatori: pulsanti secondari con preview).
	var hire_tech_btn := _find_button(app.modal_panel, "Assumi tecnico")
	var dismiss_tech_btn := _find_button(app.modal_panel, "Congeda tecnico")
	if hire_tech_btn == null or dismiss_tech_btn == null:
		_finish("Il modal Squadra deve offrire «Assumi tecnico» e «Congeda tecnico» (issue #25).")
		return
	if not hire_tech_btn.disabled or dismiss_tech_btn.disabled:
		_finish("Con un tecnico in forza «Assumi tecnico» deve essere disabilitato (limite lotto) e «Congeda tecnico» attivo (issue #25).")
		return
	if not _modal_has_text(app, "Tecnici 1/1"):
		_finish("Il modal Squadra deve mostrare «Tecnici 1/1» con il tecnico assunto (issue #25).")
		return
	if not game.manage_hq("hq_centro", "dismiss_tech"):
		_finish("Fixture issue #25: impossibile congedare il tecnico.")
		return

	# Magazzino distributori (senza scroll interno nel caso tipico).
	app._hide_modal()
	app._show_hq_site("hq_centro")
	app._show_machine_warehouse("hq_centro")
	await process_frame
	await process_frame
	fit_err = _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Magazzino (issue #7): " + fit_err)
		return

	# Rinnovo concessione scaduta.
	app._hide_modal()
	game._location("gym")["concessione"]["scaduta"] = true
	app._on_district_clicked("gym")
	await process_frame
	await process_frame
	fit_err = _modal_fit_error(app)
	if not fit_err.is_empty():
		_finish("Rinnovo (issue #7): " + fit_err)
		return
	if not _modal_has_text(app, "Concessione scaduta — Palestra"):
		_finish("Il modal di rinnovo non mostra il titolo della concessione scaduta.")
		return

	# --- Tasto «Sede» (issue #15): visibile con sede, nascosto senza, centra ---
	app._hide_modal()
	# Zoom in: la vista diventa più piccola del mondo e il clamp ai bordi
	# non forza la centratura, così la misura è attendibile.
	app.city_map.camera.zoom = Vector2(2.0, 2.0)
	if not app.map_home.visible:
		_finish("Con sede acquistata il tasto «Sede» deve essere visibile (issue #15).")
		return
	if app.minimap_view.owned_hq_ids != ["hq_centro"]:
		_finish("La minimappa deve evidenziare la sede posseduta.")
		return
	# Vista spostata all'angolo nord-ovest: il tasto deve riportarla sulla sede.
	# Con lotti vicini ai bordi (i lotti v5 possono esserlo) la clamp dei
	# margini di CityMap._clamp_camera impedisce la centratura esatta: ci si
	# aspetta la posizione più vicina alla sede consentita dai bordi mappa.
	app.city_map.center_camera_on(Vector2(0.0, 0.0))
	var sede_center: Vector2 = app.city_map.hq_site_world_center("hq_centro")
	if sede_center == Vector2.ZERO:
		_finish("hq_site_world_center deve trovare la sede acquistata nel layout attivo.")
		return
	app._on_map_home_pressed()
	await process_frame
	var camera_pos: Vector2 = app.city_map.camera.position
	var expected_center := _clamped_view_center(app.city_map, sede_center)
	if not camera_pos.is_equal_approx(expected_center):
		_finish("Il tasto «Sede» non centra la vista sulla sede (atteso %s, trovato %s)." \
				% [str(expected_center), str(camera_pos)])
		return
	# Vendita della sede: il tasto sparisce; al ri-acquisto torna.
	if not game.sell_hq("hq_centro"):
		_finish("Fixture issue #15: vendita della sede non riuscita.")
		return
	await process_frame
	if app.map_home.visible:
		_finish("Senza sede il tasto «Sede» deve essere nascosto (issue #15).")
		return
	if not game.buy_hq("hq_centro"):
		_finish("Fixture issue #15: ri-acquisto della sede non riuscito.")
		return
	await process_frame
	if not app.map_home.visible:
		_finish("Dopo il ri-acquisto il tasto «Sede» deve tornare visibile (issue #15).")
		return
	var multi_error: String = await _test_multi_hq_layout(app, game)
	if not multi_error.is_empty():
		_finish("#56: " + multi_error)
		return

	# --- Issue #64: overlay «Rete» (copertura) e pannello HUD -------------------
	# Fixture lasciata da _test_multi_hq_layout: mondo v3 (12 lotti, 72
	# locazioni), hq_centro + hq_est possedute, concessione Palestra attiva.
	var rete_error: String = await _test_coverage_rete(app, game)
	if not rete_error.is_empty():
		_finish("#64: " + rete_error)
		return

	# --- Multi-distributore per locazione (issue #12/#21/#22) -------------------
	# Partita dedicata (seme 777): accordo alla Palestra (2 slot) e sede per
	# il magazzino. Copre intestazione k/max, selettore slot, comandi per slot,
	# domanda (coperta / non coperta / preferiti, bacino condiviso senza
	# raddoppio), installazione gratuita dal magazzino (CTA disabilitata con
	# rinvio alla Sede a magazzino vuoto), rimozione con ritorno in magazzino
	# (nessun rimborso in cassa), limite di slot, riga «Posti» del bando e
	# conteggio totale della vista Rete.
	app._hide_modal()
	app._hide_panel()
	app.seed_input.text = "777"
	app._start_new_game()
	await process_frame
	game.cash = 5000.0
	if not game.buy_hq("hq_centro"):
		_finish("Fixture issue #12: impossibile acquistare la sede.")
		return
	game.sign_agreement("gym")
	if not bool(game._location("gym")["unlocked"]):
		_finish("Fixture issue #12: impossibile attivare la concessione Palestra.")
		return
	var gym_max: int = game.location_max_machines("gym")
	if gym_max != 2:
		_finish("Fixture issue #12: la Palestra deve avere 2 slot (trovati %d)." % gym_max)
		return

	# k=0: intestazione con potenziale e slot, domanda «non coperto»; a
	# magazzino vuoto la CTA «Installa dal magazzino» è disabilitata e
	# rimanda all'acquisto dalla Sede (issue #21: nessun acquisto in cassa).
	app._on_machine_clicked("gym")
	await process_frame
	if not _panel_has_text(app, "Potenziale") or not _panel_has_text(app, "passaggi/giorno"):
		_finish("L'intestazione del pannello deve mostrare il potenziale giornaliero (issue #12).")
		return
	if not _panel_has_text(app, "Distributori 0/%d" % gym_max):
		_finish("L'intestazione deve mostrare 0/%d distributori installati (issue #12)." % gym_max)
		return
	if not _panel_has_text(app, "non coperto"):
		_finish("Senza distributori la domanda va evidenziata come «non coperto» (issue #12).")
		return
	if int(game.hq_offer("hq_centro")["resources"]["machines"]) != 0:
		_finish("Fixture issue #12: il magazzino dovrebbe essere vuoto.")
		return
	var install_wh0 := _find_button(app.panel, "Installa dal magazzino")
	if install_wh0 == null:
		_finish("Con k<max e magazzino vuoto il pannello deve offrire «Installa dal magazzino» (issue #21).")
		return
	if not install_wh0.disabled:
		_finish("A magazzino vuoto la CTA «Installa dal magazzino» deve essere disabilitata (issue #21).")
		return
	if _find_button(app.panel, "€%.2f" % GameData.MACHINE_COST) != null:
		_finish("Il pannello non deve offrire l'acquisto diretto del distributore in cassa (issue #21).")
		return
	if not _panel_has_text(app, "acquistane uno nella Sede"):
		_finish("A magazzino vuoto il pannello deve rimandare all'acquisto dalla Sede (issue #21).")
		return
	# Acquisto dalla Sede → «Magazzino distributori» e installazione gratuita.
	if not game.manage_warehouse("hq_centro", "buy"):
		_finish("Fixture issue #21: impossibile caricare il magazzino.")
		return
	await process_frame
	var install_wh := _find_button(app.panel, "Installa dal magazzino")
	if install_wh == null or install_wh.disabled:
		_finish("Con una macchina a magazzino il pannello deve offrire «Installa dal magazzino (1 disponibili)» (issue #21).")
		return
	var cash_gym: float = game.cash
	var wh_before := int(game.hq_offer("hq_centro")["resources"]["machines"])
	install_wh.pressed.emit()
	if game.machine_count("gym") != 1 or int(game.hq_offer("hq_centro")["resources"]["machines"]) != wh_before - 1:
		_finish("La CTA magazzino deve installare la macchina pronta (issue #21).")
		return
	if not is_equal_approx(game.cash, cash_gym):
		_finish("Installare dal magazzino non deve addebitare la cassa (issue #21).")
		return
	if not _panel_has_text(app, "Distributori 1/%d" % gym_max):
		_finish("Dopo l'installazione l'intestazione deve mostrare 1/%d (issue #12)." % gym_max)
		return

	# Secondo slot (issue #21): nuovo acquisto dal magazzino e installazione
	# gratuita fino a k=max; a limite la CTA di installazione sparisce.
	if not game.manage_warehouse("hq_centro", "buy"):
		_finish("Fixture issue #21: impossibile ricaricare il magazzino.")
		return
	await process_frame
	var install_wh2 := _find_button(app.panel, "Installa dal magazzino")
	if install_wh2 == null or install_wh2.disabled:
		_finish("Con una macchina a magazzino il pannello deve offrire «Installa dal magazzino (1 disponibili)» (issue #21).")
		return
	var cash_wh: float = game.cash
	install_wh2.pressed.emit()
	if game.machine_count("gym") != 2 or int(game.hq_offer("hq_centro")["resources"]["machines"]) != 0:
		_finish("La CTA magazzino deve installare la macchina pronta (issue #21).")
		return
	if not is_equal_approx(game.cash, cash_wh):
		_finish("Installare dal magazzino non deve addebitare la cassa (issue #21).")
		return
	if _find_button(app.panel, "Installa") != null:
		_finish("A k=max la CTA di installazione deve sparire (issue #12).")
		return

	# Selettore slot a pulsanti (issue #12, UX): un pulsante per macchina
	# installata (meta «slot_tab», testo con prodotto e scorte), niente
	# dropdown OptionButton: un clic seleziona lo slot e ricostruisce.
	var slot_tabs: Array[Button] = []
	for node in app.panel.find_children("*", "Button", true, false):
		var btn_node := node as Button
		if btn_node.has_meta("slot_tab"):
			slot_tabs.append(btn_node)
	if slot_tabs.size() != 2:
		_finish("Con 2 distributori il pannello deve mostrare 2 pulsanti slot (issue #12).")
		return
	if not ("pz" in slot_tabs[0].text) or not ("pz" in slot_tabs[1].text):
		_finish("I pulsanti slot devono riassumere prodotto e scorte (issue #12).")
		return
	slot_tabs[1].pressed.emit()
	if app._selected_slot != 1:
		_finish("Selezionare lo slot 2 deve portare il pannello su quello slot (issue #12).")
		return

	# Comandi per slot: il cambio prodotto su slot 2 non tocca lo slot 1.
	app._on_product_selected("gym", coffee_index, 1)
	if String(game.machine_at("gym", 1)["product_id"]) != "coffee":
		_finish("Il cambio prodotto deve applicarsi allo slot selezionato (issue #12).")
		return
	if String(game.machine_at("gym", 0)["product_id"]) != "water":
		_finish("Il cambio prodotto su uno slot non deve toccare gli altri slot (issue #12).")
		return

	# Bacino condiviso (issue #12): stesso prodotto su due slot = una sola
	# stima di domanda (niente raddoppio) e riga «coperta».
	app._on_product_selected("gym", coffee_index, 0)
	if String(game.machine_at("gym", 0)["product_id"]) != "coffee":
		_finish("Fixture issue #12: il secondo slot non è passato al Caffè.")
		return
	await process_frame
	var dem_coffee: Dictionary = game.location_product_demands("gym")["coffee"]
	if int(dem_coffee["machines"]) != 2:
		_finish("La domanda deve contare 2 distributori di Caffè (issue #12).")
		return
	var fc_coffee: Dictionary = game.forecast_for_product("gym", "coffee")
	if not _panel_has_text(app, "~%d vendite/giorno" % int(fc_coffee["sales"])):
		_finish("La stima del bacino condiviso non deve raddoppiare con due slot (issue #12).")
		return
	var coffee_covered := false
	for label_node in app.panel.find_children("*", "Label", true, false):
		var lbl := label_node as Label
		if "Caffè" in lbl.text and "vendite/giorno" in lbl.text:
			coffee_covered = not ("non coperto" in lbl.text)
	if not coffee_covered:
		_finish("Il prodotto coperto da 2 slot non deve risultare «non coperto» (issue #12).")
		return
	if not _panel_has_text(app, "non coperto"):
		_finish("Un prodotto con domanda e senza slot deve restare evidenziato «non coperto» (issue #12).")
		return
	var gym_favs: Array = game._location("gym")["preferiti"]
	if not gym_favs.is_empty() and int(game.location_product_demands("gym")[String(gym_favs[0])]["sales"]) > 0 \
			and not _panel_has_text(app, "preferito"):
		_finish("I prodotti preferiti del luogo vanno evidenziati nella domanda (issue #12).")
		return

	# Rifornisce lo slot 2 dal pannello (caffè: capienza × costo del giorno).
	var restock12 := _find_button(app.panel, "Compra scorte")
	if restock12 == null or restock12.disabled:
		_finish("«Compra scorte» dello slot selezionato deve essere raggiungibile (issue #12).")
		return
	var cash_restock: float = game.cash
	restock12.pressed.emit()
	if int(game.machine_at("gym", 1)["stock"]) != GameData.MACHINE_CAPACITY:
		_finish("Il rifornimento deve riempire lo slot selezionato (issue #12).")
		return
	if int(game.machine_at("gym", 0)["stock"]) != 0:
		_finish("Il rifornimento non deve toccare gli altri slot (issue #12).")
		return
	var coffee12_cost := snappedf(GameData.MACHINE_CAPACITY * 0.50 * float(game.event_modifiers()["cost_mult"]), 0.01)
	if not is_equal_approx(game.cash, cash_restock - coffee12_cost):
		_finish("Il rifornimento del Caffè deve scalare €%.2f (issue #12)." % coffee12_cost)
		return

	# Rimozione (issue #22): annullamento invariato; la conferma riporta il
	# distributore in magazzino SENZA rimborso in cassa e il pannello resta
	# persistente (rievocato dopo l'azione, slot adattato).
	var cash_before_rm: float = game.cash
	var wh_before_rm := int(game.hq_offer("hq_centro")["resources"]["machines"])
	var remove12 := _find_button(app.panel, "Rimuovi distributore")
	if remove12 == null:
		_finish("Con k>0 il pannello deve offrire «Rimuovi distributore» (issue #12).")
		return
	if remove12.disabled:
		_finish("Con un posto libero in magazzino la rimozione deve essere premibile (issue #22).")
		return
	remove12.pressed.emit()
	if not app.machine_remove_confirm.visible:
		_finish("La rimozione deve chiedere conferma (issue #12).")
		return
	if app.machine_remove_confirm.dialog_text.contains("Torneranno in cassa"):
		_finish("La conferma non deve promettere un rimborso in cassa (issue #22).")
		return
	if not app.machine_remove_confirm.dialog_text.contains("Torna in magazzino"):
		_finish("La conferma deve spiegare che il distributore torna in magazzino (issue #22).")
		return
	app.machine_remove_confirm.get_cancel_button().pressed.emit()
	await process_frame
	if game.machine_count("gym") != 2 or not is_equal_approx(game.cash, cash_before_rm):
		_finish("Annullare la rimozione deve lasciare tutto invariato (issue #12).")
		return
	if not app.panel.visible:
		_finish("Annullare la rimozione non deve chiudere il pannello (issue #12).")
		return
	remove12.pressed.emit()
	if not app.machine_remove_confirm.visible:
		_finish("Il secondo tentativo di rimozione deve riaprire la conferma (issue #12).")
		return
	app.machine_remove_confirm.get_ok_button().pressed.emit()
	await process_frame
	if game.machine_count("gym") != 1:
		_finish("Confermando, la rimozione deve togliere uno slot (issue #12).")
		return
	if not is_equal_approx(game.cash, cash_before_rm):
		_finish("La rimozione non deve rimborsare nulla in cassa: il distributore torna in magazzino (issue #22).")
		return
	if int(game.hq_offer("hq_centro")["resources"]["machines"]) != wh_before_rm + 1:
		_finish("Il distributore rimosso deve tornare in magazzino (issue #22).")
		return
	if app._selected_slot != 0:
		_finish("Dopo la rimozione lo slot selezionato deve riadattarsi (issue #12).")
		return
	if not app.panel.visible or not _panel_has_text(app, "Distributori 1/%d" % gym_max):
		_finish("Dopo la rimozione il pannello deve restare aperto e aggiornato (issue #12).")
		return

	# Limite di slot (issue #12): si arriva a k=max e oltre non si può andare.
	# La reinstallazione riusa il distributore tornato in magazzino (issue #21).
	if int(game.hq_offer("hq_centro")["resources"]["machines"]) != 1:
		_finish("Fixture issue #22: il distributore rimosso dovrebbe essere in magazzino.")
		return
	if not game.buy_machine("gym"):
		_finish("Fixture issue #12: impossibile reinstallare un distributore.")
		return
	if game.machine_count("gym") != gym_max:
		_finish("Fixture issue #12: la locazione dovrebbe essere al limite.")
		return
	if game.buy_machine("gym"):
		_finish("Oltre max_machines non si devono poter installare altri distributori (issue #12).")
		return
	if not _log_has_text(game, "Limite di distributori raggiunto"):
		_finish("Il limite di slot deve lasciare una traccia nel log (issue #12).")
		return

	# Bando con i posti (issue #12): la riga info del bando dichiara il numero
	# massimo di distributori della locazione.
	app._hide_panel()
	app._on_district_clicked("station")
	await process_frame
	await process_frame
	if not _modal_has_text(app, "Posti: fino a %d distributori" % game.location_max_machines("station")):
		_finish("Il bando deve dichiarare «Posti: fino a N distributori» (issue #12).")
		return
	app._hide_modal()

	# Vista Rete (issue #12): il conteggio totale somma gli slot di tutte le
	# locazioni, non le sole macchine «principali».
	var expected_fleet := 0
	for loc_net in game.locations:
		expected_fleet += game.machine_count(String(loc_net["id"]))
	app._show_network()
	await process_frame
	await process_frame
	if not _modal_has_text(app, "Distributori totali: %d" % expected_fleet):
		_finish("La vista Rete deve contare tutti i distributori installati (issue #12).")
		return
	app._hide_modal()

	# Magazzino sede (issue #12): la lista degli installabili usa k<max, non
	# «locazione vuota»: con gym al limite non compare, con uno slot libero sì.
	app._show_machine_warehouse("hq_centro")
	await process_frame
	await process_frame
	if _find_button(app.modal_panel, "Installa: Palestra") != null:
		_finish("A k=max la Palestra non deve più comparire tra gli slot liberi (issue #12).")
		return
	if not _modal_has_text(app, "Nessuna concessione attiva con uno slot libero."):
		_finish("Senza slot liberi il magazzino deve spiegarlo (issue #12).")
		return
	app._hide_modal()
	game.remove_machine("gym", 0)
	app._show_machine_warehouse("hq_centro")
	await process_frame
	await process_frame
	if _find_button(app.modal_panel, "Installa: Palestra") == null:
		_finish("Con k<max la locazione deve restare installabile dal magazzino (issue #12).")
		return
	app._hide_modal()

	# Città viva (issue #18): API di CityMap sulla scena reale. La Palestra
	# ha un distributore installato (rimozione k=0 sopra), quindi i pop-up
	# vendite e il furgone fermata devono registrarsi e azzerarsi.
	if app.city_map == null:
		_finish("Fixture issue #18: la mappa della città non è disponibile.")
		return
	app._sync_city_clock(true)
	if app.city_map._traffic_by_id.is_empty():
		_finish("_sync_city_clock deve propagare il transito alla mappa (issue #18).")
		return
	if int(app.city_map._day_minute) < 0:
		_finish("_sync_city_clock deve propagare l'orario alla mappa (issue #18).")
		return
	if not app.city_map.spawn_sale_popup("gym", 12.5):
		_finish("spawn_sale_popup sulla Palestra attiva deve avere successo (issue #18).")
		return
	if app.city_map._popups.size() != 1:
		_finish("Il pop-up vendita deve essere registrato una sola volta (issue #18).")
		return
	var sale_popup: Dictionary = app.city_map._popups[0]
	if sale_popup["text"] != "+€12.50" or sale_popup["digits"] != "12.50":
		_finish("Il badge premium deve mostrare l'importo della vendita senza ripetere il prefisso +€ (issue #66).")
		return
	if app.city_map.spawn_sale_popup("locazione_inesistente", 1.0):
		_finish("spawn_sale_popup su una locazione inesistente deve fallire (issue #18).")
		return
	if app.city_map._popups.size() != 1:
		_finish("Il pop-up rifiutato non deve cambiare il conteggio (issue #18).")
		return
	app.city_map.clear_popups()
	if not app.city_map._popups.is_empty():
		_finish("clear_popups deve svuotare i pop-up (issue #18).")
		return
	app.city_map.show_delivery_stops([{"id": "gym", "name": "Palestra", "units": 3, "site_id": "hq_centro"},
		{"id": "station", "name": "Stazione", "units": 2, "site_id": "hq_est"}])
	if app.city_map._stop_van_ids != ["gym", "station"] \
			or app.city_map._stop_van_accents["gym"] != CityMapScript.HQ_COLS["hq_centro"] \
			or app.city_map._stop_van_accents["station"] != CityMapScript.HQ_COLS["hq_est"]:
		_finish("show_delivery_stops deve registrare la fermata del furgone (issue #18).")
		return
	if float(app.city_map._stop_van_timer) <= 0.0:
		_finish("Il furgone alla fermata deve restare visibile per STOP_VAN_TTL (issue #18).")
		return
	app.city_map.clear_delivery_stops()
	if not app.city_map._stop_van_ids.is_empty() or float(app.city_map._stop_van_timer) != 0.0:
		_finish("clear_delivery_stops deve azzerare fermate e timer (issue #18).")
		return

	# --- Tasto Indietro Android (issue #42) -----------------------------------
	# Deve chiudere le sovrapposizioni invece di uscire dall'app: notifica
	# NOTIFICATION_WM_GO_BACK_REQUEST (1007) gestita da Main.
	const GO_BACK := 1007
	if bool(ProjectSettings.get_setting("application/config/quit_on_go_back", true)):
		_finish("Il tasto Indietro Android deve essere gestito dall'app (quit_on_go_back=false, issue #42).")
		return
	# 1) Modale aperto → Indietro lo chiude, restando in partita.
	app._show_network()
	await process_frame
	app.notification(GO_BACK)
	await process_frame
	if app.modal_panel.visible or app.menu_root.visible or not app.playing:
		_finish("Indietro con un modale aperto deve chiudere il modale restando in partita (issue #42).")
		return
	# 2) Pannello del distributore → Indietro lo chiude.
	app._on_machine_clicked("gym")
	await process_frame
	if not app.panel.visible:
		_finish("Fixture issue #42: il pannello del distributore non si è aperto.")
		return
	app.notification(GO_BACK)
	await process_frame
	if app.panel.visible or app.menu_root.visible:
		_finish("Indietro con il pannello aperto deve chiudere il pannello (issue #42).")
		return
	# 3) In partita senza sovrapposizioni → Indietro apre il menu di gioco.
	app.notification(GO_BACK)
	await process_frame
	if not app.menu_root.visible or not app.menu_resume.text.begins_with("Torna alla partita"):
		_finish("Indietro in partita senza sovrapposizioni deve aprire il menu (issue #42).")
		return
	# 4) Impostazioni nel menu → Indietro torna al menu (senza uscire).
	app.menu_settings.pressed.emit()
	await process_frame
	app.notification(GO_BACK)
	await process_frame
	if not app.menu_root.visible or app.menu_settings_contents.visible:
		_finish("Indietro nelle impostazioni deve tornare al menu (issue #42).")
		return
	# 5) Popup di conferma aperto → Indietro lo annulla.
	app.restart_confirm.popup_centered()
	await process_frame
	app.notification(GO_BACK)
	await process_frame
	if app.restart_confirm.visible:
		_finish("Indietro con una conferma aperta deve annullarla (issue #42).")
		return
	# La partita resta riprendibile dal menu.
	app._resume_game()
	await process_frame
	if app.menu_root.visible or not app.playing:
		_finish("Dopo il test di Indietro la partita deve restare riprendibile (issue #42).")
		return

	var city_data_error: String = await _test_gazzetta_dati_citta(app, game)
	if not city_data_error.is_empty():
		_finish(city_data_error)
		return
	var ui_error: String = await _test_distributori_contabilita_previsione(app, game)
	if not ui_error.is_empty():
		_finish(ui_error)
		return
	var bank_error: String = await _test_bancarotta(app, game)
	if not bank_error.is_empty():
		_finish(bank_error)
		return
	var calendar_error: String = await _test_eventi_citta(app, game)
	if not calendar_error.is_empty():
		_finish(calendar_error)
		return
	var surprise_error: String = await _test_imprevisti(app, game)
	if not surprise_error.is_empty():
		_finish(surprise_error)
		return
	var renew_error: String = await _test_rinnova_visibile(app, game)
	_finish(renew_error if not renew_error.is_empty() else await _test_navigazione(app, game))


# --- Issue #65: stessa navigazione tra superfici, tastiera e Android ---------

func _nav_key(key: Key, shift := false, viewport: Window = root) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.shift_pressed = shift
		event.pressed = pressed
		if viewport == root:
			viewport.push_input(event, true)
		else:
			# push_input agisce sul Viewport, non sul dispatch della finestra.
			viewport.window_input.emit(event)


func _nav_back(app, method: String, surface: Control = null, label := "Chiudi") -> bool:
	match method:
		"pulsante":
			for node in surface.find_children("*", "Button", true, false):
				if node.text == label and node.is_visible_in_tree() and not node.disabled:
					node.pressed.emit()
					return true
			return false
		"backdrop":
			_click(Vector2(3, 3))
		"ESC":
			_nav_key(KEY_ESCAPE)
		"Android":
			app.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	return true


func _nav_state(app, want: String) -> bool:
	return String(app._route.get("key", "")) == want \
		and app.modal_backdrop.visible == app.modal_panel.visible \
		and app.panel_backdrop.visible == app.panel.visible \
		and not app.menu_root.visible and not (app.modal_panel.visible and app.panel.visible) \
		and (app.modal_panel.visible or app.panel.visible) == not want.is_empty()


func _test_navigazione(app: MainApp, game: Node) -> String:
	var prefix := "#65: "
	root.size = Vector2i(1280, 720)
	app.seed_input.text = "87654"
	app._start_new_game()
	game.cash = 9000.0
	if not game.buy_hq("hq_centro") or not game.buy_hq("hq_est"):
		return prefix + "fixture: due sedi."
	for id in ["gym", "office"]:
		game.sign_agreement(id)
		if not bool(game._location(id)["unlocked"]):
			return prefix + "fixture: contratti diretti."
	for i in 2:
		if not game.manage_warehouse("hq_centro", "buy") or not game.buy_machine("gym", "hq_centro"):
			return prefix + "fixture: due slot Palestra."
	if not game.manage_warehouse("hq_centro", "buy") or not game.manage_warehouse("hq_est", "buy"):
		return prefix + "fixture: due magazzini con stock."
	game.restock("gym", 1)
	game._location("office")["concessione"]["scaduta"] = true
	game._location("office")["concessione"]["scade_al"] = game.day - 1
	game.changed.emit()
	await process_frame

	var exits := ["pulsante", "backdrop", "ESC", "Android"]
	var routes := [
		["network", func() -> void: app.btn_network.pressed.emit(), "Chiudi"],
		["gazette", func() -> void: app.btn_gazette.pressed.emit(), "Chiudi"],
		["district:station", app._on_district_clicked.bind("station"), "Chiudi"],
		["district:factory", app._on_district_clicked.bind("factory"), "Chiudi"],
		["district:office", app._on_district_clicked.bind("office"), "Chiudi"],
		["hq:site:hq_centro", app._on_hq_site_clicked.bind("hq_centro"), "Chiudi"],
		["machine:gym", app._on_machine_clicked.bind("gym", 1), "Chiudi"],
		["picker:Inquadra una sede", func() -> void: app.map_home.pressed.emit(), "Annulla"],
	]
	for size in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = size
		await process_frame
		await process_frame
		for entry in routes:
			for method in exits:
				var key: String = entry[0]
				var open: Callable = entry[1]
				open.call()
				await process_frame
				var surface: Control = app.panel if app.panel.visible else app.modal_panel
				var focus := root.gui_get_focus_owner()
				if not _nav_state(app, key) or focus == null or not surface.is_ancestor_of(focus):
					return prefix + "%s %s: apertura/precedenza/focus non validi (%s)." % [size, key, method]
				var first := surface.get_child(0)
				open.call()
				if first != surface.get_child(0):
					return prefix + "%s: doppia apertura ha rimpiazzato i controlli." % key
				if not _nav_back(app, method, surface, entry[2]) or not _nav_state(app, ""):
					return prefix + "%s %s: chiusura con %s non torna alla mappa." % [size, key, method]

	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	app._select_data_overlay(5)
	app._isolate_coverage_site("hq_centro")
	await process_frame
	app.btn_network.grab_focus()
	app.btn_network.pressed.emit()
	await process_frame
	var current_focus := root.gui_get_focus_owner()
	_nav_key(KEY_TAB, true)
	if root.gui_get_focus_owner() == current_focus or not app.modal_panel.is_ancestor_of(root.gui_get_focus_owner()):
		return prefix + "Shift+TAB deve restare nel modal e ciclare."
	_nav_key(KEY_TAB)
	if root.gui_get_focus_owner() != current_focus:
		return prefix + "TAB non torna al controllo iniziale."
	var previous_day: int = game.day
	var day_button := app.next_day.get_global_rect().get_center()
	_click(day_button)
	var second_click := InputEventMouseButton.new()
	second_click.button_index = MOUSE_BUTTON_LEFT
	second_click.position = day_button
	second_click.pressed = true
	second_click.double_click = true
	root.push_input(second_click, true)
	_push_mouse(false, day_button)
	if game.day != previous_day or not _nav_state(app, "") or root.gui_get_focus_owner() != app.btn_network \
			or not app.coverage_panel.visible or app.city_map.get_coverage_focus() != "hq_centro":
		return prefix + "il backdrop (anche al doppio clic) non deve azionare l'HUD né perdere il focus o i dati."

	# Rete e Gazzetta aprono lo stesso slot del pannello mappa; risalita con
	# tab, ordinamento e focus conservati. Il rinnovo ha anche l'ingresso pannello.
	app.btn_network.pressed.emit()
	_press_network_tab(app, "Distributori")
	var order := _find_button(app.modal_panel, "Ordine:")
	order.pressed.emit()
	var machine := _machine_row(_machine_rows(app), "gym", 1)
	machine.grab_focus()
	machine.pressed.emit()
	if not _nav_state(app, "machine:gym") or app._selected_slot != 1:
		return prefix + "Rete non apre il secondo slot."
	await process_frame
	var scroll: ScrollContainer = app.panel.find_children("*", "ScrollContainer", true, false)[0]
	scroll.scroll_vertical = 60
	var scroll_before := scroll.scroll_vertical
	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	var portrait_scroll: ScrollContainer = app.panel.find_children("*", "ScrollContainer", true, false)[0]
	if not _nav_state(app, "machine:gym") or app._selected_slot != 1 or scroll == portrait_scroll \
			or portrait_scroll.scroll_vertical != mini(scroll_before, int(portrait_scroll.get_v_scroll_bar().max_value - portrait_scroll.get_v_scroll_bar().page)):
		return prefix + "rotazione del pannello: slot e posizione di scroll."
	_nav_back(app, "Android")
	var restored_machine := _machine_row(_machine_rows(app), "gym", 1)
	if not _nav_state(app, "network") or app._network_tab != 3 or not app._machines_by_client \
			or root.gui_get_focus_owner() != restored_machine:
		return prefix + "il pannello non ripristina scheda, ordinamento e riga di Rete."
	_nav_back(app, "ESC")
	app.btn_gazette.pressed.emit()
	var empty_slot: Button = _button_with_meta(app.modal_panel, "pending_loc", "gym")
	if empty_slot == null:
		return prefix + "manca il pendente del distributore in Gazzetta."
	empty_slot.pressed.emit()
	if not _nav_state(app, "machine:gym") or app._selected_slot != 0:
		return prefix + "Gazzetta non apre il pannello della Palestra."
	_nav_back(app, "ESC")
	var expired: Button = _button_with_meta(app.modal_panel, "pending_loc", "office")
	if expired == null:
		return prefix + "manca il rinnovo in Gazzetta."
	expired.pressed.emit()
	if not _nav_state(app, "district:office"):
		return prefix + "Gazzetta non apre il medesimo rinnovo."
	_nav_back(app, "ESC")
	if not _nav_state(app, "gazette"):
		return prefix + "rinnovo non torna alla Gazzetta."
	_nav_back(app, "ESC")
	app._on_machine_clicked("office")
	var renew := _find_button(app.panel, "Rinnova concessione")
	renew.pressed.emit()
	var give_up := _find_button(app.modal_panel, "Rinuncia")
	give_up.pressed.emit()
	_nav_back(app, "backdrop")
	if not _nav_state(app, "abandon:office"):
		return prefix + "il backdrop chiude la conferma di rinuncia."
	_nav_back(app, "ESC")
	if not _nav_state(app, "district:office"):
		return prefix + "conferma di rinuncia non torna al rinnovo."
	_nav_back(app, "pulsante", app.modal_panel, "Torna al distributore")
	if not _nav_state(app, "machine:office"):
		return prefix + "rinnovo non torna al pannello."
	_nav_back(app, "ESC")
	app._on_machine_clicked("office")
	var install := _find_button(app.panel, "Installa dal magazzino")
	if install != null:
		return prefix + "installazione disponibile in concessione scaduta."
	_nav_back(app, "ESC")
	game.renew_concession("office")
	app.btn_gazette.pressed.emit()
	var storage := _button_with_meta(app.modal_panel, "pending_kind", "warehouse")
	if storage == null:
		return prefix + "manca la scorciatoia Gazzetta per il magazzino."
	storage.pressed.emit()
	if not _nav_state(app, "picker:Scegli un magazzino"):
		return prefix + "Gazzetta non permette di scegliere fra due magazzini."
	_find_button(app.modal_panel, "Apri · Garage centrale").pressed.emit()
	if not _nav_state(app, "hq:warehouse:hq_centro"):
		return prefix + "Gazzetta non risolve l'ID del magazzino."
	_nav_back(app, "pulsante", app.modal_panel, "Torna alla scelta")
	_nav_back(app, "ESC")
	if not _nav_state(app, "gazette"):
		return prefix + "il picker non torna al suo ingresso Gazzetta."
	_nav_back(app, "ESC")
	app._on_machine_clicked("office")
	install = _find_button(app.panel, "Installa dal magazzino")
	if install == null:
		return prefix + "fixture: slot libero senza azione Installa."
	install.pressed.emit()
	if not _nav_state(app, "picker:Da quale magazzino vuoi installare?"):
		return prefix + "picker proveniente dal distributore."
	_nav_back(app, "Android")
	if not _nav_state(app, "machine:office"):
		return prefix + "il picker non torna al distributore."
	_nav_back(app, "ESC")

	app.btn_network.pressed.emit()
	_press_network_tab(app, "Sede")
	var manage := _find_button(app.modal_panel, "Gestisci")
	manage.pressed.emit()
	if not _nav_state(app, "hq:site:hq_centro"):
		return prefix + "Gestisci da Rete apre una Sede diversa."
	_find_button(app.modal_panel, "Magazzino distributori").pressed.emit()
	var count: int = int(game.hq_offer("hq_centro")["resources"]["machines"])
	var buy := _find_button(app.modal_panel, "Compra distributore")
	buy.pressed.emit()
	buy.pressed.emit() # stesso controllo già staccato, ma non ancora liberato
	game.changed.emit()
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	if not _nav_state(app, "hq:warehouse:hq_centro") \
			or not _modal_has_text(app, "%d/" % (count + 1)) \
			or int(game.hq_offer("hq_centro")["resources"]["machines"]) != count + 1:
		return prefix + "magazzino: changed/rotazione perdono la scheda o ripetono l'acquisto."
	_nav_back(app, "backdrop")
	if not _nav_state(app, "hq:site:hq_centro"):
		return prefix + "il backdrop del magazzino non torna alla Sede."
	_find_button(app.modal_panel, "Squadra e capacità consegne").pressed.emit()
	game.changed.emit()
	await process_frame
	if not _nav_state(app, "hq:team:hq_centro") or not _modal_has_text(app, "Squadra · Garage centrale"):
		return prefix + "changed non aggiorna la squadra restando nella scheda."
	_nav_back(app, "pulsante", app.modal_panel, "Torna alla sede")
	_find_button(app.modal_panel, "Sposta risorse").pressed.emit()
	_find_button(app.modal_panel, "Scegli · Lotto est").pressed.emit()
	for button in app._focus_controls(app.modal_panel):
		if button.accessibility_name == "Sposta più distributori":
			button.pressed.emit()
	game.changed.emit()
	await process_frame
	if not _nav_state(app, "hq:move:hq_centro:hq_est") \
			or _find_button(app.modal_panel, "Conferma spostamento").disabled:
		return prefix + "changed perde la bozza di spostamento."
	_nav_back(app, "Android")
	_nav_back(app, "ESC")
	_find_button(app.modal_panel, "Potenzia sede").pressed.emit()
	_nav_back(app, "backdrop")
	if not _nav_state(app, "hq:upgrade:hq_centro"):
		return prefix + "il backdrop chiude la conferma di potenziamento."
	_find_button(app.modal_panel, "Mostra raggio sulla mappa").pressed.emit()
	if not _nav_state(app, "") or app.city_map.get_coverage_focus_level() != 2:
		return prefix + "anteprima di raggio non visibile sulla mappa."
	_nav_back(app, "ESC")
	if not _nav_state(app, "hq:upgrade:hq_centro") or app.city_map.get_coverage_focus_level() != 0:
		return prefix + "ESC non ripristina preventivo e precedente copertura."
	_nav_back(app, "Android")
	_nav_back(app, "ESC")
	if not _nav_state(app, "network") or app._network_tab != 2:
		return prefix + "la Sede non torna alla scheda Sede di Rete."
	_nav_back(app, "ESC")

	var native_error := await _test_navigazione_dialoghi(app, game)
	if not native_error.is_empty():
		return native_error
	# Sede isolata, cambio mondo esterno, nuova partita e copia manuale non
	# devono lasciare cache o cronologia della partita precedente.
	app._select_data_overlay(5)
	app._isolate_coverage_site("hq_centro")
	app._show_machine_warehouse("hq_centro")
	game.sell_hq("hq_est")
	game.sell_hq("hq_centro")
	await process_frame
	if app.city_map.get_coverage_focus() != "" or app.coverage_panel.visible or not _nav_state(app, "hq:site:hq_centro"):
		return prefix + "ultima sede venduta: focus o magazzino non validi."
	game.world_version = GameData.CURRENT_WORLD
	game._init_locations()
	game.changed.emit()
	if not _nav_state(app, "") or app.city_map.data_overlay != "" or not app._route_history.is_empty():
		return prefix + "cambio mondo non azzera schede/copertura."
	return ""


func _test_navigazione_dialoghi(app: MainApp, game: Node) -> String:
	var prefix := "#65: "
	app._on_machine_clicked("gym", 1)
	for method in ["pulsante", "ESC", "Android"]:
		for dialog in [app.product_confirm, app.machine_remove_confirm]:
			if dialog == app.product_confirm:
				app._on_product_selected("gym", app._product_index("coffee"), 1)
				app._on_product_selected("gym", app._product_index("coffee"), 1)
			else:
				app._on_machine_remove_pressed("gym", 1)
				app._on_machine_remove_pressed("gym", 0)
			await process_frame
			_click(Vector2(3, 3))
			if not dialog.visible or not _nav_state(app, "machine:gym"):
				return prefix + "la conferma del distributore non è esclusiva."
			match method:
				"pulsante": dialog.get_cancel_button().pressed.emit()
				"ESC": _nav_key(KEY_ESCAPE, false, dialog)
				"Android": _nav_back(app, "Android")
			await process_frame
			if dialog.visible or app._pending_product_id != "" or app._remove_slot != -1 \
					or not _nav_state(app, "machine:gym") or app._selected_slot != 1:
				return prefix + "annullamento del dialogo del distributore: " + method
	app._on_product_selected("gym", app._product_index("coffee"), 1)
	var changed_slot: Dictionary = game.machine_at("gym", 1)
	changed_slot["stock"] = int(changed_slot["stock"]) - 1
	game.changed.emit()
	await process_frame
	if app.product_confirm.visible or app._pending_product_id != "" or not _nav_state(app, "machine:gym"):
		return prefix + "una conferma sullo stock non aggiornato è ancora pendente."
	_nav_back(app, "ESC")
	app._select_data_overlay(0)
	for method in ["pulsante", "ESC", "Android"]:
		app._show_menu()
		app.menu_settings.pressed.emit()
		_click(Vector2(3, 3))
		if not app.menu_settings_contents.visible:
			return prefix + "backdrop chiude le impostazioni."
		if method == "pulsante":
			app.menu_settings_back.pressed.emit()
		else:
			_nav_back(app, method)
		if not app.menu_root.visible or app.menu_settings_contents.visible or root.gui_get_focus_owner() != app.menu_settings:
			return prefix + "ritorno dalle impostazioni: " + method
		app.menu_new_game.pressed.emit()
		if not app.restart_confirm.visible:
			return prefix + "manca la conferma sostituzione partita."
		match method:
			"pulsante": app.restart_confirm.get_cancel_button().pressed.emit()
			"ESC": _nav_key(KEY_ESCAPE, false, app.restart_confirm)
			"Android": _nav_back(app, "Android")
		await process_frame
		if app.restart_confirm.visible or not app.menu_root.visible:
			return prefix + "annullamento della sostituzione: " + method
		if method == "pulsante":
			app.menu_resume.pressed.emit()
		else:
			_nav_back(app, method)
		if not _nav_state(app, "") or app.menu_root.visible:
			return prefix + "il menu pausa non riprende la partita: " + method

	if game.save_manual_game() != OK:
		return prefix + "fixture: copia manuale."
	app._select_data_overlay(5)
	app._isolate_coverage_site("hq_est")
	app._show_menu()
	for action in ["save", "load"]:
		for method in ["pulsante", "ESC", "Android"]:
			app._request_checkpoint(action)
			_click(Vector2(3, 3))
			if not app.checkpoint_prompt.visible:
				return prefix + "backdrop chiude la conferma checkpoint."
			if method == "pulsante":
				app.checkpoint_cancel.pressed.emit()
			else:
				_nav_back(app, method)
			var source := app.menu_save_game if action == "save" else app.menu_load_manual
			if app.checkpoint_prompt.visible or app._checkpoint_action != "" or root.gui_get_focus_owner() != source:
				return prefix + "ritorno da checkpoint %s: %s." % [action, method]
	app._request_checkpoint("load")
	app.checkpoint_confirm.pressed.emit()
	if app.menu_root.visible or not _nav_state(app, "") or app.city_map.data_overlay != "" or app.coverage_panel.visible:
		return prefix + "caricamento manuale non pulisce il contesto."
	return ""


# --- Helper -------------------------------------------------------------------

func _premium_hud_error(app: MainApp, viewport: Rect2) -> String:
	var atlas := MainApp.HUD_GLYPHS
	if atlas.get_size() != Vector2(384, 96):
		return "#68: l'atlante HUD deve contenere quattro celle 96×96."
	var icons: Array[TextureRect] = [
		app.cash_label.get_parent().get_parent().get_child(0) as TextureRect,
		app.day_label.get_parent().get_child(0) as TextureRect,
		app.rep_label.get_parent().get_child(0) as TextureRect,
		app.city_clock_badge,
	]
	for frame in range(icons.size()):
		var icon := icons[frame]
		if icon == null or not icon.is_visible_in_tree() or not icon.texture is AtlasTexture:
			return "#68: icona HUD %d assente." % frame
		var region := icon.texture as AtlasTexture
		var bounds := icon.get_global_rect()
		var band := app.hud_top_band if frame < 3 else app.city_clock_band
		if region.atlas != atlas or region.region != Rect2(frame * 96, 0, 96, 96) or not region.filter_clip \
				or icon.texture_filter != CanvasItem.TEXTURE_FILTER_LINEAR \
				or icon.expand_mode != TextureRect.EXPAND_IGNORE_SIZE \
				or icon.stretch_mode != TextureRect.STRETCH_KEEP_ASPECT_CENTERED:
			return "#68: atlante, ritaglio o filtro errato per icona HUD %d." % frame
		if bounds.size != Vector2(18, 18) or not viewport.encloses(band.get_global_rect()) \
				or not band.get_global_rect().encloses(bounds):
			return "#68: l'icona HUD %d non rientra nella fascia a %s." % [frame, viewport.size]
	return ""


func _test_eventi_citta(app, game) -> String:
	root.size = Vector2i(1280, 720)
	# Cerca un seme con due notizie il primo giorno e almeno un annuncio.
	var seed_value := 0
	for candidate in range(1, 257):
		game.seed = candidate
		if game.active_events(1).size() == 2 and not game.upcoming_events(2).is_empty():
			seed_value = candidate
			break
	if seed_value == 0:
		return "#31: fixture del calendario iniziale non trovata."
	app.seed_input.text = str(seed_value)
	app._start_new_game()
	if game.daily_briefing()["available"]:
		return "#31: il resoconto del giorno 1 non deve già essere disponibile."
	var today: Array = game.active_events()
	var tomorrow: Array = game.upcoming_events()
	for vp_size in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = vp_size
		await process_frame
		await process_frame
		var band: PanelContainer = app.city_events_band
		var label: RichTextLabel = app.city_events_label
		var viewport := Rect2(Vector2.ZERO, Vector2(vp_size))
		var hud_error := _premium_hud_error(app, viewport)
		if not hud_error.is_empty():
			return hud_error
		if not band.is_visible_in_tree() or not viewport.encloses(band.get_global_rect()) \
				or label.get_content_height() <= 0 or label.get_content_height() > label.size.y + 1.0:
			return "#31: fascia eventi non leggibile in %s." % str(vp_size)
		var expected_hud := PackedStringArray()
		for entry: Dictionary in today:
			var title := String(entry["name"])
			if entry["kind"] == "cycle":
				title += " · ancora %d gg" % int(entry["days_left"])
			expected_hud.append(title)
			if not String(entry["description"]) in band.tooltip_text:
				return "#31: descrizione di oggi assente dal tooltip HUD."
		if label.get_parsed_text() != " · ".join(expected_hud) or not "Domani" in band.tooltip_text:
			return "#31: fascia HUD incoerente con il calendario."
		for entry: Dictionary in tomorrow:
			if not ("%s: %s" % [entry["name"], entry["description"]]) in band.tooltip_text:
				return "#31: annuncio di domani assente dal tooltip HUD."

		_click(app.btn_gazette.get_global_rect().get_center())
		await process_frame
		await process_frame
		var portrait: bool = vp_size.y > vp_size.x
		var fit := _portrait_modal_error(app, true) if portrait else _modal_fit_error(app, true)
		if not fit.is_empty():
			return "#31: Gazzetta %s: %s" % [str(vp_size), fit]
		for caption in ["Oggi in città", "Domani", "Evento", "Ciclo",
				"La gazzetta arriva dopo il primo giorno di attività."]:
			if not _modal_has_text(app, caption):
				return "#31: sezione o voce Gazzetta mancante al giorno 1: " + caption
		for i in range(today.size()):
			if _modal_label_with(app, expected_hud[i]) == null or not _modal_has_text(app, today[i]["description"]):
				return "#31: notizia di oggi assente dalla Gazzetta."
		for entry: Dictionary in tomorrow:
			if not _modal_has_text(app, entry["name"]) or not _modal_has_text(app, entry["description"]):
				return "#31: annuncio di domani assente dalla Gazzetta."
		app._hide_modal()

	app._on_next_day()
	if game.day != 2 or app._city_events_day != 2 \
			or app.city_events_band.visible != (not game.active_events().is_empty()):
		return "#31: la fascia non segue l'avanzamento del giorno."

	const CityMapScript := preload("res://src/map/CityMap.gd")
	var blackout_day := 0
	var neutral_day := 0
	var inflation_day := 0
	var inspection_eve := 0
	for date in range(2, 731):
		var events: Array = game.active_events(date)
		if blackout_day == 0 and not CityMapScript.sign_lights_enabled(events):
			blackout_day = date
		if neutral_day == 0 and events.is_empty():
			neutral_day = date
		for entry: Dictionary in events:
			if inflation_day == 0 and entry["id"] == "inflation":
				inflation_day = date
		for entry: Dictionary in game.upcoming_events(date + 1):
			if inspection_eve == 0 and entry["id"] == "health_inspection":
				inspection_eve = date
		if blackout_day > 0 and neutral_day > 0 and inflation_day > 0 and inspection_eve > 0:
			break
	if mini(mini(blackout_day, neutral_day), mini(inflation_day, inspection_eve)) <= 0:
		return "#31: fixture per blackout, neutralità, inflazione o ispezione non trovata."
	for date in [blackout_day, neutral_day]:
		game.day = date
		game.changed.emit()
		app.city_map.set_time_of_day(1440, 3)
		if app.city_map._sign_lights_enabled != (date != blackout_day):
			return "#31: le luci delle insegne non rispettano il giorno della mappa."
		if app.city_map._event_fx != CityMapScript.event_visual_flags(game.active_events(date)) \
				or app.city_map._rain_enabled != CityMapScript.rain_on_day(game.seed, date):
			return "#68: la cache FX di calendario e pioggia non segue il giorno."
	if app.city_events_band.visible:
		return "#31: la fascia deve sparire con calendario neutro."

	game.day = inflation_day
	game.cash = 6000.0
	game.sign_agreement("gym")
	if not game.buy_hq("hq_centro") or not game.manage_warehouse("hq_centro", "buy") \
			or not game.buy_machine("gym"):
		return "#31: sede, concessione e macchina necessarie per le scorte."
	var water := GameData.product_by_id("water")
	var unit: float = game.stock_unit_cost(water, game.day)
	var total: float = game.stock_purchase_cost(water, GameData.MACHINE_CAPACITY, game.day)
	game.cash = total - 0.01
	app._on_machine_clicked("gym", 0)
	var cta_text := "Compra scorte — €%.2f" % total
	var restock := _find_button(app.panel, cta_text)
	if unit <= float(water["cost"]) or restock == null or not restock.disabled \
			or not _panel_has_text(app, "Costo unitario €%.2f · totale €%.2f" % [unit, total]) \
			or not _panel_has_text(app, "Fondi insufficienti: servono €%.2f" % total):
		return "#31: costo, CTA o spiegazione rifornimento non coerenti con l'inflazione."
	app._hide_panel()

	game.day = inspection_eve
	game.cash = 6000.0
	game._location("gym")["concessione"]["scade_al"] = game.day + 10
	game.machine_at("gym", 0)["broken"] = true
	game.changed.emit()
	var forecast: Dictionary = game.forecast_next_day()
	var tip: String = app.forecast_label.tooltip_text
	if forecast["neutral"] or forecast["fines"] <= 0.0 \
			or not ("multe €%.2f" % forecast["fines"]) in tip \
			or not (" = %+.2f €" % forecast["delta"]) in tip \
			or app.forecast_label.text != ("Prev. %+.2f €" % forecast["delta"]) \
			or app.cash_label.tooltip_text != tip:
		return "#31: multe o delta incoerenti nel tooltip previsione."
	return ""


func _test_imprevisti(app, game) -> String:
	var fixtures := {}
	# Il core non espone imprevisti futuri: ispeziona ogni giorno come «oggi».
	# Cerca anche il caso più affollato (evento + ciclo + imprevisto).
	for seed_value in range(1, 17):
		game.seed = seed_value
		for date in range(2, 731):
			game.day = date
			var today: Array = game.active_events(date)
			for entry: Dictionary in today:
				if entry["kind"] != "surprise":
					continue
				if entry["lucky"] and today.size() == 3 and not fixtures.has(true):
					fixtures[true] = [seed_value, date, entry]
				elif entry["id"] == "cash_theft" and not fixtures.has(false):
					fixtures[false] = [seed_value, date, entry]
			if fixtures.size() == 2:
				break
		if fixtures.size() == 2:
			break
	if fixtures.size() != 2:
		return "#49: fixture con imprevisto fortunato e furto in cassa non trovata."

	for lucky in [true, false]:
		var fixture: Array = fixtures[lucky]
		var surprise: Dictionary = fixture[2]
		var event_name := String(surprise["name"])
		var description := String(surprise["description"])
		var caption := "Imprevisto fortunato" if lucky else "Imprevisto sfortunato"
		var tint := MainApp.COL_OK if lucky else MainApp.COL_WARN
		root.size = Vector2i(1280, 720)
		app.seed_input.text = str(fixture[0])
		app._start_new_game()
		if not lucky:
			var zero_error := await _test_imprevisti_contabilita(app, game, false)
			if not zero_error.is_empty():
				return zero_error
		game.day = int(fixture[1]) - 1
		game.changed.emit()
		if lucky:
			# È prevista una notizia di città, ma non l'imprevisto reale di domani.
			app._show_gazette()
			await process_frame
			var tomorrow := _modal_label_with(app, "Domani")
			if tomorrow == null or _section_has_text(tomorrow, event_name) \
					or _section_has_text(tomorrow, description) \
					or _section_has_text(tomorrow, "Imprevisto"):
				return "#49: l'imprevisto trapela negli annunci di domani."
			for tooltip: String in [app.btn_gazette.tooltip_text, app.city_events_band.tooltip_text]:
				for line in tooltip.split("\n"):
					if line.begins_with("Domani") and event_name in line:
						return "#49: l'imprevisto trapela nel tooltip di domani."
			app._hide_modal()
		else:
			# Due indagini per distinguere l'importo da quello del furto.
			if not game.buy_market_intel("station") or not game.buy_market_intel("office"):
				return "#49: acquisto delle indagini di mercato non riuscito."
		game.advance_day()

		for vp_size in [Vector2i(1280, 720), Vector2i(430, 930)]:
			root.size = vp_size
			await process_frame
			await process_frame
			var band: PanelContainer = app.city_events_band
			var label: RichTextLabel = app.city_events_label
			if not band.is_visible_in_tree() \
					or not Rect2(Vector2.ZERO, Vector2(vp_size)).encloses(band.get_global_rect()) \
					or label.get_content_height() <= 0 or label.get_content_height() > label.size.y + 1.0:
				return "#49: fascia HUD con %s non leggibile in %s." % [event_name, vp_size]
			if not label.get_parsed_text().begins_with(event_name) \
					or not label.text.begins_with("[color=#%s]%s[/color]" % [tint.to_html(false), event_name]) \
					or not ("%s · %s: %s" % [caption, event_name, description]) in band.tooltip_text:
				return "#49: ordine, colore o descrizione dell'imprevisto errati nell'HUD."
			_click(app.btn_gazette.get_global_rect().get_center())
			await process_frame
			await process_frame
			var fit := _portrait_modal_error(app, true) if vp_size.y > vp_size.x else _modal_fit_error(app, true)
			if not fit.is_empty():
				return "#49: Gazzetta %s: %s" % [vp_size, fit]
			var heading := _modal_label_with(app, "Oggi in città")
			var chip := _modal_label_with(app, caption)
			if heading == null or chip == null or not heading.get_parent().is_ancestor_of(chip) \
					or chip.get_theme_color("font_color") != tint \
					or not _section_has_text(heading, event_name) or not _section_has_text(heading, description):
				return "#49: etichetta, colore o descrizione dell'imprevisto assenti da «Oggi in città»."
			var tomorrow := _modal_label_with(app, "Domani")
			if tomorrow != null and _section_has_text(tomorrow, "Imprevisto"):
				return "#49: imprevisto presente nella sezione «Domani»."
			app._hide_modal()
	return await _test_imprevisti_contabilita(app, game, true)


func _section_has_text(heading: Label, text: String) -> bool:
	for label: Label in heading.get_parent().find_children("*", "Label", true, false):
		if text in label.text:
			return true
	return false


func _test_imprevisti_contabilita(app, game, charged: bool) -> String:
	var summary: Dictionary = game.accounting_summary()
	var categories := [["other_expenses", "Imprevisti"], ["market_survey", "Indagini di mercato"]]
	for category in categories:
		if (float(summary[category[0]]) > 0.0) != charged:
			return "#49: addebito inatteso nella fixture: " + category[1]
	for vp_size in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = vp_size
		await process_frame
		await process_frame
		for final_report in [false, true]:
			if final_report:
				# Isola la resa del rendiconto finale; il trigger è coperto da #39.
				app._render_bankruptcy()
			else:
				app._show_network()
				app._on_network_tab_pressed(4)
			await process_frame
			await process_frame
			var view := "Fine partita" if final_report else "Contabilità"
			if not _has_accounting_values(app, summary, final_report):
				return "#49: totali o risultato incoerenti in " + view
			for category in categories:
				var text := "%s €" % category[1]
				if charged:
					if not _modal_has_text(app, text + ("%.2f" % summary[category[0]])):
						return "#49: importo mancante in %s: %s" % [view, text]
				elif _modal_has_text(app, text):
					return "#49: voce a zero presente in %s: %s" % [view, text]
			var fit := _portrait_modal_error(app, false, charged or not final_report) \
					if vp_size.y > vp_size.x else _modal_fit_error(app, not final_report)
			if not fit.is_empty():
				return "#49: %s %s: %s" % [view, vp_size, fit]
			app._hide_modal()
	return ""


func _test_gazzetta_dati_citta(app, game) -> String:
	const CityMapScript := preload("res://src/map/CityMap.gd")
	root.size = Vector2i(1280, 720)
	app.seed_input.text = "12345"
	app._start_new_game()
	await process_frame
	await process_frame
	_click(app.btn_gazette.get_global_rect().get_center())
	if not _modal_has_text(app, "La gazzetta arriva dopo il primo giorno di attività.") \
			or app.next_day_badge.visible or app.gazette_badge.visible:
		return "#30: la Gazzetta del giorno 1 non deve anticipare il riepilogo o mostrare badge vuoti."
	app._hide_modal()
	app._show_network()
	app._on_network_tab_pressed(5)
	await process_frame
	await process_frame
	var fit := _modal_fit_error(app, true)
	if not fit.is_empty():
		return "#34 desktop: " + fit
	var board: Dictionary = game.city_demand_board()
	for product in board["products"].values():
		var details := "%s · potenziale %d · coperto %d · scoperto %d (%d lotti non analizzati)" % [
			product["name"], product["potential"], product["covered"], product["uncovered"], product["hidden_locations"]]
		if not _modal_has_text(app, details):
			return "#34: prodotto non allineato alla bacheca del core: " + details
	var row := _button_with_meta(app.modal_panel, "demand_location", "station")
	if row == null or not "Domanda: ?" in row.text or "Potenziale 0" in row.text:
		return "#34: un lotto non analizzato non deve risultare a domanda zero."
	game.cash = 0.0
	_click(row.get_global_rect().get_center())
	var survey_text := "Indagine di mercato · €%.2f" % GameData.MARKET_SURVEY_COST
	var survey := _find_button(app.modal_panel, survey_text)
	if app.modal_loc_id != "station" or survey == null or not survey.disabled \
			or not _modal_has_text(app, "Domanda non analizzata") or _modal_has_text(app, "vendite/giorno") \
			or not _modal_has_text(app, "Prestigio: 50/100 (Neutro) · traffico +0%"):
		return "#34/#35: clic dalla bacheca, nebbia, fondi o prestigio del bando incoerenti."
	game.cash = 6000.0
	game.changed.emit()
	await process_frame
	await process_frame
	survey = _find_button(app.modal_panel, survey_text)
	if survey == null or survey.disabled:
		return "#34: con fondi sufficienti l'indagine dev'essere disponibile."
	_click(survey.get_global_rect().get_center())
	var expiry: int = game.day + GameData.MARKET_INTEL_DAYS
	if not game.has_market_intel("station") or not is_equal_approx(game.cash, 6000.0 - GameData.MARKET_SURVEY_COST) \
			or not _modal_has_text(app, "Indagine valida fino al giorno %d" % expiry) \
			or _modal_has_text(app, "Domanda non analizzata") or not _modal_has_text(app, "vendite/giorno"):
		return "#34: il clic deve registrare la spesa e rivelare le stime con la scadenza."
	app._hide_modal()
	var hq_bought: bool = game.buy_hq("hq_centro")
	game.sign_agreement("factory")
	game.sign_agreement("gym")
	if not hq_bought or not game._location("factory")["unlocked"] or not game._location("gym")["unlocked"]:
		return "Fixture Gazzetta: sede, fabbrica e palestra necessarie."
	for lid in ["factory", "factory", "gym"]:
		if not game.manage_warehouse("hq_centro", "buy") or not game.buy_machine(lid):
			return "Fixture Gazzetta: installazione distributore non riuscita."
	game.set_product("factory", "coffee", 1)
	game.restock("factory", 1)
	game.restock("gym")
	var day_before: int = game.day
	app.next_day.pressed.emit()
	if game.day != day_before + 1 or app.modal_panel.visible:
		return "#30: Avanza giorno non deve aprire finestre o richiedere conferma."
	game.set_price("factory", 3.0, 1)
	game.machine_at("gym", 0)["broken"] = true
	game.machine_at("gym", 0)["condition"] = 20.0
	game._location("gym")["prestige"] = 75.0
	game.changed.emit()
	var pending: Array = game.pending_decisions()
	if pending.is_empty() or app.next_day_badge.text != str(pending.size()) \
			or app.gazette_badge.text != str(pending.size()) \
			or not app.next_day_badge.visible or not app.gazette_badge.visible \
			or not pending[0]["text"] in app.next_day.tooltip_text \
			or not game.log_lines[-1] in app.btn_gazette.tooltip_text:
		return "#30: badge e tooltip non seguono pendenti e notizie."
	app.btn_gazette.pressed.emit()
	await process_frame
	await process_frame
	fit = _modal_fit_error(app, true)
	if not fit.is_empty():
		return "#30 desktop: " + fit
	var briefing: Dictionary = game.daily_briefing()
	for line in ["Gazzetta del giorno", "Riepilogo · giorno %d" % briefing["day"],
			"Incassi €%.2f · Scorte €%.2f · Canoni €%.2f" % [briefing["revenue"], briefing["stock_cost"], briefing["rent"]],
			"Riparazioni €%.2f · Sede €%.2f" % [briefing["maintenance"], briefing["hq_cost"]],
			"Margine: %+.2f €" % briefing["net"], "Pendenti prima del turno", "Ultime notizie", game.log_lines[-1]]:
		if not _modal_has_text(app, line):
			return "#30: riga mancante in Gazzetta: " + line
	for pair in [["best", "Cliente migliore"], ["weakest", "Da migliorare"]]:
		var client: Dictionary = briefing[pair[0]]
		if not client.is_empty() and _find_button(app.modal_panel, "%s: %s (€%.2f)" % [
				pair[1], client["name"], client["revenue"]]) == null:
			return "#30: graduatoria clienti mancante."
	var advice: Dictionary = game.price_advice("factory", 1)
	var advisor := _button_with_meta(app.modal_panel, "price_advice_slot", 1)
	if not advice["too_high"] or advisor == null or advisor.text != advice["text"]:
		return "#30: il consiglio prezzo deve riflettere il core e riferirsi al secondo slot."
	_click(advisor.get_global_rect().get_center())
	if app.modal_panel.visible or not app.panel.visible or app.selected_loc_id != "factory" or app._selected_slot != 1:
		return "#30: il consiglio prezzo non apre lo slot corretto."
	app._hide_panel()
	app.btn_gazette.pressed.emit()
	await process_frame
	await process_frame
	var repair := _button_with_meta(app.modal_panel, "pending_kind", "broken")
	if repair == null or repair.get_meta("pending_loc") != "gym":
		return "#30: decisione di riparazione mancante."
	_click(repair.get_global_rect().get_center())
	var prestige: Dictionary = game.location_prestige("gym")
	if app.modal_panel.visible or not app.panel.visible or app.selected_loc_id != "gym" \
			or not _panel_has_text(app, "Prestigio: 75/100 (Alto) · traffico %+d%%" % prestige["delta_pct"]):
		return "#30/#35: il pendente deve aprire il distributore e mostrare il suo prestigio."
	app._hide_panel()

	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	var vp: Rect2 = app.get_viewport_rect()
	for button in [app.next_day, app.btn_gazette, app.gazette_badge, app.btn_menu]:
		if not app.hud_top_band.get_global_rect().encloses(button.get_global_rect()) or not vp.encloses(button.get_global_rect()):
			return "HUD portrait: azione o badge fuori barra."
	for i in [1, 2, 3, 4, 5, 0]:
		var chip: Button = app.data_chips[i]
		var bounds := chip.get_global_rect()
		if bounds.size.y < 44 or not vp.encloses(bounds) or bounds.intersects(app.minimap_panel.get_global_rect()) \
				or bounds.intersects(app.hud_top_band.get_global_rect()):
			return "#34: chip Dati sovrapposto o fuori viewport."
		_click(bounds.get_center())
		await process_frame
		if app.city_map.data_overlay != CityMapScript.DATA_MODES[i] or not chip.button_pressed \
				or app.data_legend.text != MainApp.DATA_LEGENDS[i]:
			return "#34: clic su Dati non seleziona strato o legenda."
		if i == 1 and (app.city_map._overlay_values["school"] != -1.0 or app.city_map._overlay_values["station"] < 0.0):
			return "#34: lo strato Domanda non rispetta la nebbia."
		if i == 2 and app.city_map._overlay_values["gym"] != 2.0:
			return "#34: lo strato Scorte non evidenzia il guasto."
		if i == 4 and app.city_map._overlay_values["gym"] != 20.0:
			return "#34: lo strato Usura non usa la condizione media."
		if i == 5 and (app.city_map._overlay_values.has("school")
				or app.city_map._overlay_values["gym"] != game.hq_service_info("hq_centro", "gym")["efficiency"]):
			return "#56: Distanza deve usare l'efficienza stradale, solo per le concessioni sbloccate."
	app.btn_gazette.pressed.emit()
	await process_frame
	await process_frame
	fit = _portrait_modal_error(app)
	if not fit.is_empty():
		return "#30 portrait: " + fit
	app._show_network()
	app._on_network_tab_pressed(5)
	await process_frame
	await process_frame
	fit = _portrait_modal_error(app, true)
	if not fit.is_empty():
		return "#34 portrait: " + fit
	board = game.city_demand_board()
	row = _button_with_meta(app.modal_panel, "demand_location", "gym")
	var district: Dictionary = board["locations"]["gym"]
	if row == null or not ("Potenziale %d · Coperto %d · Scoperto %d" % [
			district["total_potential"], district["covered"], district["uncovered"]]) in row.text:
		return "#34: i totali della riga del luogo devono corrispondere al core."
	_click(row.get_global_rect().get_center())
	if app.modal_panel.visible or not app.panel.visible or app.selected_loc_id != "gym":
		return "#34: una riga di lotto aperto deve portare al pannello macchina."
	app._hide_panel()
	app._show_network()
	app._on_network_tab_pressed(4)
	await process_frame
	await process_frame
	fit = _portrait_modal_error(app)
	if not fit.is_empty():
		return "#35 portrait: " + fit
	var weekly: Dictionary = game.weekly_balance()
	var chart := app.modal_panel.find_child("WeeklyBalanceChart", true, false) as Control
	if chart == null or chart.get("days") != weekly["days"] or chart.size.y < 90.0 \
			or not _modal_has_text(app, "Bilancio ultimi 7 giorni") \
			or not _modal_has_text(app, "Entrate €%.2f · Costi fissi €%.2f · Costi variabili €%.2f" % [
				weekly["revenue"], weekly["fixed"], weekly["variable"]]) \
			or not _modal_has_text(app, "Netto settimanale: %+.2f €" % weekly["net"]) \
			or not _modal_has_text(app, "Indagini di mercato €%.2f" % GameData.MARKET_SURVEY_COST):
		return "#35: riepilogo e grafico non rappresentano il bilancio del core."
	app._hide_modal()
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	return ""


func _button_with_meta(parent: Control, key: String, value: Variant) -> Button:
	for node in parent.find_children("*", "Button", true, false):
		if node.has_meta(key) and node.get_meta(key) == value:
			return node as Button
	return null


func _test_distributori_contabilita_previsione(app, game) -> String:
	app.seed_input.text = "12345"
	app._start_new_game()
	if app.forecast_label.text != "Prev. —" or not game.forecast_next_day()["neutral"]:
		return "#37: senza concessioni la previsione deve essere neutra."
	game.cash = 6000.0
	game.reputation = 80.0
	if not game.buy_hq("hq_centro") or not game.manage_hq("hq_centro", "buy_van") or not game.manage_hq("hq_centro", "hire"):
		return "Fixture UI: sede e squadra non disponibili."
	game.sign_agreement("gym")
	game.sign_agreement("office")
	game.submit_bid("station", game.rival_bid("station"))
	for lid in ["gym", "gym", "station"]:
		if not game.manage_warehouse("hq_centro", "buy"):
			return "Fixture UI: acquisto del distributore non riuscito."
		game.buy_machine(lid)
	if game.machine_count("gym") != 2 or game.machine_count("station") != 1 \
			or not game.manage_warehouse("hq_centro", "buy"):
		return "Fixture UI: servono tre distributori e una riserva in magazzino."
	# Il primo giro rifornisce uno slot, così contabilità, grafico e fine
	# partita hanno una quota trasporti realmente addebitata.
	game.restock("gym", 1)
	game.restock("station")
	game.advance_day()
	game.machine_at("gym", 0)["stock"] = 27
	game.machine_at("gym", 0)["broken"] = false
	game.machine_at("gym", 1)["stock"] = int(GameData.MACHINE_CAPACITY / 4.0)
	game.machine_at("gym", 1)["broken"] = false
	game.machine_at("station", 0)["broken"] = true
	game._location("office")["concessione"]["scaduta"] = true
	game._location("office")["concessione"]["scade_al"] = game.day - 1
	game._location("gym")["concessione"]["scade_al"] = game.day + 3
	game.changed.emit()

	var forecast: Dictionary = game.forecast_next_day()
	var tip: String = app.forecast_label.tooltip_text
	if forecast["neutral"] or app.forecast_label.text != "Prev. %+.2f €" % forecast["delta"] \
			or app.cash_label.tooltip_text != tip or app.cash_label.text != "€%.2f" % game.cash:
		return "#37: delta o etichetta della cassa incoerente con la previsione."
	for part in [["incassi ~", "income"], ["sede ", "hq_cost"], ["canoni ", "rent"],
			["consegne ", "deliveries"], ["riparazioni ", "repairs"]]:
		if not ("%s€%.2f" % [part[0], forecast[part[1]]]) in tip:
			return "#37: dettaglio della previsione mancante: " + String(part[1])
	if float(forecast["transport"]) <= 0.0 or not "(di cui trasporti €%.2f)" % forecast["transport"] in tip:
		return "#56: la previsione deve esplicitare la quota trasporti già inclusa nelle consegne."

	app._show_network()
	await process_frame
	await process_frame
	if not _press_network_tab(app, "Distributori"):
		return "#36: scheda Distributori assente."
	await process_frame
	await process_frame
	var fit := _modal_fit_error(app)
	if not fit.is_empty():
		return "#36 desktop: " + fit
	var rows := _machine_rows(app)
	if rows.size() != 5 or rows[0].get_meta("machine_loc") != "station" \
			or rows[1].get_meta("machine_loc") != "office" or rows[0].tooltip_text.find("Guasto") < 0:
		return "#36: l'ordine per urgenza deve iniziare con guasto e concessione scaduta."
	var low_row := _machine_row(rows, "gym", 1)
	var full_row := _machine_row(rows, "gym", 0)
	var stock := int(game.machine_at("gym", 1)["stock"])
	var margin: float = game.location_finances("gym")["net"]
	var demand: int = game.location_product_demands("gym")["water"]["sales"]
	var cond_low := int(float(game.machine_at("gym", 1)["condition"]))
	var cond_full := int(float(game.machine_at("gym", 0)["condition"]))
	if low_row == null or full_row == null or not "Scorte basse" in low_row.tooltip_text \
			or not "Scade tra 3 gg" in low_row.tooltip_text \
			or not ("%d/%d" % [stock, GameData.MACHINE_CAPACITY]) in low_row.tooltip_text \
			or not ("27/%d" % GameData.MACHINE_CAPACITY) in full_row.tooltip_text \
			or not ("Marg. 7 gg %+.2f €" % margin) in low_row.tooltip_text \
			or not ("Dom. ~%d/gg" % demand) in low_row.tooltip_text \
			or not "€1.00" in low_row.tooltip_text \
			or not ("Stato %d%%" % cond_low) in low_row.tooltip_text \
			or not ("Stato %d%%" % cond_full) in full_row.tooltip_text \
			or not ("Stato (condizione) %d%%" % cond_low) in low_row.tooltip_text:
		return "#36: scorte, stato, prezzo, domanda, margine o chip incoerenti."
	if not _click_button(app.modal_panel, "Ordine: per urgenza"):
		return "#36: interruttore dell'ordinamento assente."
	await process_frame
	await process_frame
	rows = _machine_rows(app)
	if rows[0].get_meta("machine_loc") != "gym" or int(rows[0].get_meta("machine_slot")) != 0:
		return "#36: per cliente deve ordinare per nome e poi per slot."
	# Verifica il clic reale anche sulle etichette sovrapposte al pulsante.
	_click(rows[1].get_global_rect().get_center())
	if app.modal_panel.visible or not app.panel.visible or app.selected_loc_id != "gym" \
			or app._selected_slot != 1:
		return "#36: il clic deve chiudere Rete e selezionare il secondo slot della Palestra."
	var demand_tooltip := false
	var price_tooltip := false
	for node in app.panel.find_children("*", "Label", true, false):
		var line := node as Label
		demand_tooltip = demand_tooltip or ("vendite/giorno" in line.text and "conversione" in line.tooltip_text)
		price_tooltip = price_tooltip or (line.text == "Prezzo:" and "(listino / prezzo)" in line.tooltip_text)
	if not demand_tooltip or not price_tooltip:
		return "#37: tooltip di formula mancanti nel pannello distributore."
	var service: Dictionary = game.hq_service_info("hq_centro", "gym")
	if not _panel_has_text(app, "Garage centrale · %d tile · efficienza %d%% · trasporto €%.2f/fermata" % [
			service["distance"], roundi(float(service["efficiency"]) * 100.0), service["transport_cost"]]):
		return "#56: distanza, efficienza o trasporto non corrispondono al servizio della sede."
	app._hide_panel()
	app._on_district_clicked("school")
	var bid_forecast := _modal_label_with(app, "vendite/giorno")
	if bid_forecast == null or not "listino" in bid_forecast.tooltip_text:
		return "#37: manca il tooltip sull'anteprima del bando."
	app._hide_modal()

	app._show_network()
	app._on_network_tab_pressed(3)
	await process_frame
	await process_frame
	var expired_row := _machine_row(_machine_rows(app), "office", 0)
	if expired_row == null or not "Concessione scaduta" in expired_row.tooltip_text:
		return "#36: manca la riga della concessione scaduta senza macchina."
	_click(expired_row.get_global_rect().get_center())
	if app.modal_loc_id != "office" or not _modal_has_text(app, "Concessione scaduta — Ufficio"):
		return "#36: la riga scaduta non apre il rinnovo."
	app._show_network()
	app._on_network_tab_pressed(3)
	await process_frame
	await process_frame
	var warehouse := _machine_row(_machine_rows(app), "", -1)
	if warehouse == null or not "In magazzino (1)" in warehouse.tooltip_text:
		return "#36: manca la riga dei distributori in magazzino."
	_click(warehouse.get_global_rect().get_center())
	if not _modal_has_text(app, "Garage centrale"):
		return "#36: la riga del magazzino non apre la sede."

	app._show_network()
	app._on_network_tab_pressed(4)
	await process_frame
	await process_frame
	var summary: Dictionary = game.accounting_summary()
	if not _has_accounting_values(app, summary, false) \
			or not _modal_has_text(app, "Media giornaliera · Entrate €%.2f · Uscite €%.2f" % [
					summary["avg_income"], summary["avg_expenses"]]) \
			or not _modal_has_text(app, "Scorte €%.2f" % summary["stock_cost"]) \
			or float(summary["logistics"]) <= 0.0 \
			or not _modal_has_text(app, "Trasporti €%.2f" % summary["logistics"]) \
			or not _modal_has_text(app, "Costi variabili: di cui Trasporti €%.2f" % game.weekly_balance()["logistics"]) \
			or not _modal_has_text(app, "Distributori €%.2f" % summary["invest_detail"]["invest_machine"]):
		return "#40: totali, dettaglio, risultato o media incoerenti."
	var chart := app.modal_panel.find_child("WeeklyBalanceChart", true, false) as Control
	var logged_day := false
	for index in game.weekly_balance()["days"].size():
		var row: Dictionary = game.weekly_balance()["days"][index]
		if float(row["logistics"]) > 0.0:
			var plot: Rect2 = chart.get("_plot")
			var point := plot.position + Vector2(plot.size.x * (index + 0.5) / 7.0, 0)
			logged_day = "Trasporti inclusi nei costi variabili: €%.2f" % row["logistics"] in chart._get_tooltip(point)
	if not logged_day:
		return "#56: il grafico non mostra il trasporto incluso nel netto della giornata."
	for omitted in ["Rivendite/rimborsi €", "Riparazioni/manutenzione €", "Tecnici €"]:
		if _modal_has_text(app, omitted):
			return "#40: una voce a zero non è stata omessa: " + omitted
	fit = _modal_fit_error(app, true)
	if not fit.is_empty():
		return "#40 desktop: " + fit

	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	var hud: Rect2 = app.hud_top_band.get_global_rect()
	if hud.end.x > 430.5 or not hud.encloses(app.forecast_label.get_global_rect()) \
			or not hud.encloses(app.rep_label.get_global_rect()):
		return "#37 portrait: cassa, previsione e reputazione devono rientrare nella barra HUD."
	for tab in [4, 3]:
		app._on_network_tab_pressed(tab)
		await process_frame
		await process_frame
		fit = _portrait_modal_error(app)
		if not fit.is_empty():
			return "Rete portrait, scheda %d: %s" % [tab, fit]
		if tab == 3:
			for row in _machine_rows(app):
				var details := row.get_child(0).get_child(1) as Label
				var text_width := details.get_theme_font("font").get_string_size(details.text,
						HORIZONTAL_ALIGNMENT_LEFT, -1, details.get_theme_font_size("font_size")).x
				if text_width > details.size.x:
					return "#36 portrait: il riepilogo della riga non è leggibile per intero: " + details.text
			# Issue #59: scorrimento touch anche partendo da un pulsante.
			var scrolls: Array = app.modal_panel.find_children("*", "ScrollContainer", true, false)
			if scrolls.is_empty():
				return "#59: in portrait il modal deve avere uno ScrollContainer."
			var sheet_scroll := scrolls[0] as ScrollContainer
			if sheet_scroll.scroll_deadzone < MainApp.SCROLL_DEADZONE:
				return "#59: lo scroll del modal deve avere un deadzone per il tocco (trovato %d)." \
						% sheet_scroll.scroll_deadzone
			var touch_rows := _machine_rows(app)
			if not touch_rows.is_empty():
				for row in touch_rows:
					if row.mouse_filter != Control.MOUSE_FILTER_PASS \
							or row.action_mode != BaseButton.ACTION_MODE_BUTTON_RELEASE:
						return "#59: i pulsanti nelle liste scorrevoli devono lasciare passare il trascinamento (PASS + rilascio)."
				app._scroll_guard_suspend(sheet_scroll)
				if not touch_rows[0].disabled:
					return "#59: durante lo scorrimento i pulsanti della lista devono essere sospesi (niente click accidentali)."
				app._on_scroll_ended(sheet_scroll)
				if touch_rows[0].disabled:
					return "#59: a fine scorrimento i pulsanti della lista devono riattivarsi."
	app._hide_modal()
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	return ""


func _test_multi_hq_layout(app, game) -> String:
	game.cash = 3000.0
	if not game.buy_hq("hq_est"):
		return "impossibile preparare la seconda sede."
	if app.map_home.text != "Sedi (2)" or app.minimap_view.owned_hq_ids != ["hq_centro", "hq_est"]:
		return "il tasto Sedi e i marker non mostrano entrambe le sedi."
	for vp_size in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = vp_size
		await process_frame
		await process_frame
		app.map_home.pressed.emit()
		await process_frame
		await process_frame
		var selector := _find_button(app.modal_panel, "Inquadra · Lotto est")
		if selector == null or _find_button(app.modal_panel, "Inquadra · Garage centrale") == null:
			return "il selettore Inquadra non elenca entrambe le sedi."
		var portrait: bool = vp_size.x < vp_size.y
		var fit := _portrait_modal_error(app, false, false) if portrait else _modal_fit_error(app)
		if not fit.is_empty():
			return "selettore Sedi: " + fit
		selector.pressed.emit()
		var site_center: Vector2 = app.city_map.hq_site_world_center("hq_est")
		if app.modal_panel.visible or not app.city_map.camera_world_view().has_point(site_center):
			return "Inquadra deve chiudere il selettore e mostrare il lotto scelto."
		app._show_network()
		app._on_network_tab_pressed(2)
		await process_frame
		await process_frame
		fit = _portrait_modal_error(app, false, false) if portrait else _modal_fit_error(app)
		if not fit.is_empty():
			return "elenco sedi: " + fit
		var manage: Button
		for node in app.modal_panel.find_children("*", "Button", true, false):
			if node.accessibility_name == "Gestisci Lotto est":
				manage = node as Button
		if manage == null or not _modal_has_text(app, "Garage centrale · Liv. 1") \
				or not _modal_has_text(app, "Lotto est · Liv. 1"):
			return "Rete → Sede deve elencare entrambi i lotti e le azioni Gestisci."
		manage.pressed.emit()
		await process_frame
		await process_frame
		if not _modal_has_text(app, "Lotto est"):
			return "Gestisci non apre il lotto selezionato."
		fit = _portrait_modal_error(app, false, false) if portrait else _modal_fit_error(app)
		if not fit.is_empty():
			return "gestione sede: " + fit
		app._show_hq_move("hq_est", "hq_centro")
		await process_frame
		await process_frame
		fit = _portrait_modal_error(app) if portrait else _modal_fit_error(app)
		if not fit.is_empty():
			return "spostamento risorse: " + fit
		app._hide_modal()
	root.size = Vector2i(1280, 720)
	await process_frame
	game.sign_agreement("gym")
	# La fixture del rinnovo poco sopra lascia la Palestra scaduta: qui serve
	# una concessione attiva per vedere le azioni sugli slot nel pannello.
	game._location("gym")["concessione"]["scaduta"] = false
	if not game.manage_warehouse("hq_centro", "buy") or not game.manage_warehouse("hq_est", "buy"):
		return "fixture scelta magazzino: nessun distributore pronto."
	var gym_before: int = game.machine_count("gym")
	app._on_machine_clicked("gym")
	await process_frame
	await process_frame
	# Il pulsante riporta i distributori disponibili: «Installa dal magazzino (2 disponibili)».
	var install_btn := _find_button(app.panel, "Installa dal magazzino")
	if install_btn == null or install_btn.disabled:
		return "manca l'installazione dallo slot."
	_click(install_btn.get_global_rect().get_center())
	if not app.modal_panel.visible:
		install_btn.pressed.emit()
	await process_frame
	await process_frame
	var usa := _find_button(app.modal_panel, "Lotto est")
	if usa == null:
		return "il selettore del magazzino non propone Lotto est."
	_click(usa.get_global_rect().get_center())
	if game.machine_count("gym") != gym_before + 1:
		usa.pressed.emit()
	if game.machine_count("gym") != gym_before + 1 \
			or game.hq_offer("hq_est")["resources"]["machines"] != 0 \
			or game.hq_offer("hq_centro")["resources"]["machines"] != 1:
		return "lo slot deve consumare un distributore solo dal magazzino scelto (gym=%d/%d est=%d centro=%d modal=%s log=%s)." % [game.machine_count("gym"), gym_before, int(game.hq_offer("hq_est")["resources"]["machines"]), int(game.hq_offer("hq_centro")["resources"]["machines"]), str(app.modal_panel.visible), (str(game.log_lines.back()) if not game.log_lines.is_empty() else "")]
	app._hide_panel()
	return ""


# --- Issue #64: overlay «Rete» (copertura sedi) + pannello HUD ----------------
# Fixture: mondo v3 (12 lotti sede, 72 locazioni), hq_centro + hq_est possedute
# (entrambe nuove: senza squadre), concessione Palestra attiva, desktop 1280×720.
# Copre: chip «Rete» (strato distance + legenda), lista sedi nel pannello,
# isolamento da riga e da tocco mappa (senza modali/centraggio), dettagli con
# fasce e «senza squadre», «Tutte le sedi»/«Inquadra», focus che si autovalida
# (lotto libero senza anteprima rifiutato; sede venduta azzera il focus),
# anteprime dai modal sede (posseduta, potenziamento, acquisto lotto libero,
# trasferimento al livello d'origine) e layout portrait 430×930 (chip,
# pannello, target touch, modal tipici senza scorrimento).
func _test_coverage_rete(app, game) -> String:
	const CityMapScript := preload("res://src/map/CityMap.gd")
	game.cash = 5000.0
	app._hide_modal()
	app._hide_panel()
	# Fixture squadre: hq_centro con 1 squadra operativa (furgone + operatore),
	# hq_est resta nuova (senza squadre) per il ramo «non consegna».
	if not game.manage_hq("hq_centro", "buy_van") or not game.manage_hq("hq_centro", "hire"):
		return "fixture #64: non riesco a formare una squadra a hq_centro."
	await process_frame
	await process_frame
	# 1) Chip «Rete»: strato distance, legenda e pannello con una riga per sede.
	app._select_data_overlay(CityMapScript.DATA_MODES.size() - 1)
	await process_frame
	await process_frame
	if app.city_map.data_overlay != "distance":
		return "#64: il chip «Rete» deve attivare lo strato distance."
	if not app.data_chips[5].button_pressed or app.data_legend.text != MainApp.DATA_LEGENDS[5]:
		return "#64: chip «Rete» non selezionato o legenda non aggiornata."
	if not app.coverage_panel.visible:
		return "#64: con sedi possedute il pannello «Rete» deve essere visibile."
	var owned_ids: Array = game.owned_hq_ids()
	if owned_ids.size() < 2:
		return "fixture #64: servono almeno due sedi possedute (trovate %d)." % owned_ids.size()
	var rows: Array[Button] = []
	for node in app.coverage_list.get_children():
		if node is Button and not node.is_queued_for_deletion():
			rows.append(node)
	if rows.size() != owned_ids.size():
		return "#64: il pannello deve elencare una riga per ogni sede (%d/%d)." % [rows.size(), owned_ids.size()]
	for i in rows.size():
		var cov: Dictionary = game.hq_coverage(owned_ids[i])
		var bands: Dictionary = cov["bands"]
		var expect := "%s · L%d · R%d · %d squadre · 100%%: %d · 85%%: %d · 70%%: %d · 55%%: %d" % [
			String(cov["name"]), int(cov["level"]), int(cov["radius"]), int(cov["teams"]),
			int(bands[100]), int(bands[85]), int(bands[70]), int(bands[55])]
		if bool(cov["no_teams"]):
			expect += " · senza squadre"
		if rows[i].text != expect:
			return "#64: riga lista errata: «%s» ≠ atteso «%s»." % [rows[i].text, expect]
	# Lo snapshot di CityMap rispecchia il core (copia difensiva).
	var snap: Dictionary = app.city_map.get_coverage_owned()
	if snap.size() != owned_ids.size():
		return "#64: lo snapshot di copertura deve elencare ogni sede posseduta."
	for sid: String in owned_ids:
		var a: Dictionary = snap[sid]
		var b: Dictionary = game.hq_coverage(sid)
		if int(a["radius"]) != int(b["radius"]) or a["bands"] != b["bands"] \
				or int(a["teams"]) != int(b["teams"]):
			return "#64: lo snapshot di copertura non rispecchia hq_coverage del core."
	# Senza focus il comportamento «distance» storico resta invariato: solo le
	# concessioni sbloccate, con l'efficienza stradale della sede di servizio.
	if app.city_map._overlay_values.has("school") \
			or app.city_map._overlay_values["gym"] != game.hq_service_info("hq_centro", "gym")["efficiency"]:
		return "#64: senza focus la distanza deve restare l'efficienza stradale delle concessioni attive."
	if not _coverage_has_text(app, "senza squadre"):
		return "#64: la sede senza squadre deve essere segnalata nella lista."
	# 2) Il tocco della riga isola la sede: nessun modal, nessuna centraggio.
	var view_before: Rect2 = app.city_map.camera_world_view()
	rows[0].pressed.emit()
	await process_frame
	await process_frame
	if app.city_map.get_coverage_focus() != "hq_centro" or app.city_map.get_coverage_focus_level() != 0:
		return "#64: il tocco della riga deve isolare la sede (focus id + Liv. 0)."
	if app.modal_panel.visible:
		return "#64: isolare una sede non deve aprire modali."
	if view_before.get_center().distance_to(app.city_map.camera_world_view().get_center()) > 0.5:
		return "#64: isolare dalla lista non deve spostare la camera."
	# Focus attivo: la copertura riempie TUTTE le locazioni con by_location.
	var cov_centro: Dictionary = game.hq_coverage("hq_centro")
	for loc in game.locations:
		var lid := String(loc["id"])
		var want := float(cov_centro["by_location"].get(lid, 0.0))
		if not app.city_map._overlay_values.has(lid) \
				or not is_equal_approx(float(app.city_map._overlay_values[lid]), want):
			return "#64: con focus attivo la copertura deve riempire tutte le locazioni (by_location)."
	# Il dettaglio sostituisce la lista e mostra tutte le cifre della sede.
	if not app.coverage_detail.visible or app.coverage_list_scroll.visible:
		return "#64: con focus attivo il dettaglio sostituisce la lista."
	if not _coverage_has_text(app, "Garage centrale") \
			or not _coverage_has_text(app, "Liv. 1 · Raggio %d tile" % int(cov_centro["radius"])) \
			or not _coverage_has_text(app, "%d squadre operative" % int(cov_centro["teams"])):
		return "#64: il dettaglio deve mostrare nome, livello, raggio e squadre."
	var cbands: Dictionary = cov_centro["bands"]
	if not _coverage_has_text(app, "100%%: %d · 85%%: %d · 70%%: %d · 55%%: %d" % [
			int(cbands[100]), int(cbands[85]), int(cbands[70]), int(cbands[55])]) \
			or not _coverage_has_text(app, "%d/%d locazioni coperte" % [
					int(cov_centro["reachable"]), int(cov_centro["locations"])]):
		return "#64: il dettaglio deve mostrare fasce e locazioni coperte."
	# «Tutte le sedi» azzera il focus e torna alla lista.
	var all_btn := _find_button(app.coverage_detail, "Tutte le sedi")
	if all_btn == null:
		return "#64: il dettaglio deve proporre «Tutte le sedi»."
	all_btn.pressed.emit()
	await process_frame
	await process_frame
	if not app.city_map.get_coverage_focus().is_empty() or not app.coverage_list_scroll.visible \
			or not app.coverage_panel.visible:
		return "#64: «Tutte le sedi» deve azzerare il focus e tornare alla lista."
	# Sede senza squadre: il dettaglio avvisa che non consegna.
	app._isolate_coverage_site("hq_est", 0)
	await process_frame
	await process_frame
	if app.city_map.get_coverage_focus() != "hq_est":
		return "#64: l'isolamento via API deve funzionare anche con focus vuoto."
	if not _coverage_has_text(app, "Senza squadre: non consegna"):
		return "#64: il dettaglio deve segnalare la sede senza squadre."
	if _coverage_has_text(app, "squadre operative"):
		return "#64: una sede senza squadre non deve mostrare squadre operative."
	# «Inquadra» centra il lotto della sede senza chiudere l'overlay «Rete».
	var frame_btn := _find_button(app.coverage_detail, "Inquadra")
	if frame_btn == null:
		return "#64: il dettaglio deve proporre «Inquadra»."
	frame_btn.pressed.emit()
	await process_frame
	await process_frame
	var est_center: Vector2 = app.city_map.hq_site_world_center("hq_est")
	if est_center != Vector2.ZERO and not app.city_map.camera_world_view().has_point(est_center):
		return "#64: «Inquadra» deve centrare il lotto della sede."
	if app.city_map.data_overlay != "distance":
		return "#64: «Inquadra» non deve chiudere l'overlay «Rete»."
	# Il tocco mappa su una sede posseduta alterna l'isolamento (2° tocco: tutte).
	app._on_hq_site_clicked("hq_centro")
	await process_frame
	await process_frame
	if app.city_map.get_coverage_focus() != "hq_centro" or app.modal_panel.visible:
		return "#64: sotto «Rete» il tocco di una sede posseduta isola senza modali."
	app._on_hq_site_clicked("hq_centro")
	await process_frame
	await process_frame
	if not app.city_map.get_coverage_focus().is_empty():
		return "#64: il secondo tocco sulla stessa sede deve tornare a tutte le sedi."
	# Focus che si autovalida: un lotto libero senza anteprima non si isola.
	app.city_map.set_coverage_focus("hq_nord", 0)
	if app.city_map.get_coverage_focus() == "hq_nord":
		return "#64: senza anteprima esplicita si isola solo ciò che è nostro."
	# Vendendo la sede isolata il focus si azzera (torna a tutte le sedi).
	app._isolate_coverage_site("hq_est", 0)
	await process_frame
	await process_frame
	if not game.sell_hq("hq_est"):
		return "fixture #64: vendita di hq_est non riuscita."
	await process_frame
	await process_frame
	if not app.city_map.get_coverage_focus().is_empty():
		return "#64: vendendo la sede isolata il focus deve tornarsene a tutte le sedi."
	# 3) Fuori da «Rete»: focus azzerato e pannello nascosto.
	app._select_data_overlay(0)
	await process_frame
	await process_frame
	if not app.city_map.get_coverage_focus().is_empty() or app.coverage_panel.visible:
		return "#64: fuori da «Rete» il focus deve azzerarsi e il pannello nascondersi."
	# Scheda sede posseduta: riassunto rete + «Mostra raggio sulla mappa».
	app._show_hq_site("hq_centro")
	await process_frame
	await process_frame
	var fit := _modal_fit_error(app)
	if not fit.is_empty():
		return "#64 desktop: scheda sede: " + fit
	if not _modal_has_text(app, "Rete: " + app._coverage_line(game.hq_coverage("hq_centro"))):
		return "#64: la scheda sede deve riassumere la rete con i numeri dell'HUD."
	var show_btn := _find_button(app.modal_panel, "Mostra raggio sulla mappa")
	if show_btn == null:
		return "#64: la scheda sede deve proporre «Mostra raggio sulla mappa»."
	show_btn.pressed.emit()
	await process_frame
	await process_frame
	if app.modal_panel.visible:
		return "#64: l'anteprima dalla scheda chiude il modal."
	if app.city_map.data_overlay != "distance" or app.city_map.get_coverage_focus() != "hq_centro" \
			or app.city_map.get_coverage_focus_level() != 0:
		return "#64: «Mostra raggio» deve aprire «Rete» con la sede isolata al livello attuale."
	if not _coverage_has_text(app, "Raggio %d tile" % int(GameData.hq_radius(1))):
		return "#64: il dettaglio dell'anteprima deve mostrare il raggio."
	# Preventivo potenziamento: conti hq_coverage_next + anteprima al Liv. 2.
	app._show_hq_site("hq_centro", false, true)
	await process_frame
	await process_frame
	fit = _modal_fit_error(app)
	if not fit.is_empty():
		return "#64 desktop: preventivo potenziamento: " + fit
	var nxt: Dictionary = game.hq_coverage_next("hq_centro")
	if nxt.is_empty():
		return "fixture #64: hq_centro Liv. 1 deve essere potenziabile."
	if not _modal_has_text(app, "Anteprima Liv. 2: migliorano %d locazioni · %d entrano al 100%%" % [
			int(nxt["improved"]), int(nxt["gained_100"])]) \
			or not _modal_has_text(app, "Anelli tratteggiati = livello successivo"):
		return "#64: il preventivo deve riportare i conti della rete del potenziamento."
	var up_btn := _find_button(app.modal_panel, "Mostra raggio sulla mappa")
	if up_btn == null:
		return "#64: il preventivo di potenziamento deve proporre l'anteprima sulla mappa."
	up_btn.pressed.emit()
	await process_frame
	await process_frame
	if app.city_map.get_coverage_focus() != "hq_centro" or app.city_map.get_coverage_focus_level() != 2:
		return "#64: l'anteprima del potenziamento isola la sede al livello successivo (Liv. 2)."
	if not _coverage_has_text(app, "Anteprima · Garage centrale") \
			or not _coverage_has_text(app, "Liv. 1 → Liv. 2") \
			or not _coverage_has_text(app, "migliorano %d locazioni · %d entrano al 100%%" % [
					int(nxt["improved"]), int(nxt["gained_100"])]):
		return "#64: il dettaglio deve mostrarsi come anteprima del livello successivo."
	# Lotto libero: anteprima d'acquisto al Liv. 1 SENZA comprare.
	app._show_hq_site("hq_nord")
	await process_frame
	await process_frame
	fit = _modal_fit_error(app)
	if not fit.is_empty():
		return "#64 desktop: lotto libero: " + fit
	if not _modal_has_text(app, "Lotto edificabile"):
		return "fixture #64: hq_nord deve essere un lotto libero."
	var cash_before: float = game.cash
	var buy_btn := _find_button(app.modal_panel, "Mostra raggio sulla mappa")
	if buy_btn == null:
		return "#64: il lotto libero deve proporre l'anteprima d'acquisto."
	buy_btn.pressed.emit()
	await process_frame
	await process_frame
	if game.owned_hq_ids().has("hq_nord") or game.cash != cash_before:
		return "#64: l'anteprima d'acquisto non deve comprare il lotto."
	if app.city_map.get_coverage_focus() != "hq_nord" or app.city_map.get_coverage_focus_level() != 1:
		return "#64: l'anteprima d'acquisto isola il lotto al Liv. 1."
	if not _coverage_has_text(app, "Anteprima · Lotto nord") \
			or not _coverage_has_text(app, "Anteprima acquisto/trasferimento · Liv. 1 · Raggio %d tile" % GameData.hq_radius(1)):
		return "#64: il dettaglio deve annunciare l'anteprima d'acquisto/trasferimento."
	# Trasferimento: copertura sul lotto di destinazione AL LIVELLO D'ORIGINE.
	if not game.upgrade_hq("hq_centro"):
		return "fixture #64: potenziamento di hq_centro non riuscito."
	await process_frame
	await process_frame
	app._preview_hq_transfer("hq_centro", "hq_sud_a")
	await process_frame
	await process_frame
	fit = _modal_fit_error(app)
	if not fit.is_empty():
		return "#64 desktop: preventivo trasferimento: " + fit
	var cov_move: Dictionary = game.hq_coverage("hq_sud_a", 2)
	if not _modal_has_text(app, "Copertura dopo il trasferimento (Liv. 2): " + app._coverage_line(cov_move)):
		return "#64: il preventivo di trasferimento deve mostrare la copertura al livello d'origine."
	var move_btn := _find_button(app.modal_panel, "Mostra raggio sulla mappa")
	if move_btn == null:
		return "#64: il preventivo di trasferimento deve proporre l'anteprima sulla mappa."
	move_btn.pressed.emit()
	await process_frame
	await process_frame
	if app.city_map.get_coverage_focus() != "hq_sud_a" or app.city_map.get_coverage_focus_level() != 2:
		return "#64: l'anteprima di trasferimento isola la destinazione al livello d'origine (Liv. 2)."
	if not _coverage_has_text(app, "Anteprima · Lotto sud A") or not _coverage_has_text(app, "Liv. 2"):
		return "#64: il dettaglio del trasferimento deve mostrare l'anteprima al Liv. 2."
	# «Tutte le sedi» anche dall'anteprima: focus vuoto e lista di nuovo attiva.
	var all_btn2 := _find_button(app.coverage_detail, "Tutte le sedi")
	if all_btn2 == null:
		return "#64: anche in anteprima serve «Tutte le sedi»."
	all_btn2.pressed.emit()
	await process_frame
	await process_frame
	if not app.city_map.get_coverage_focus().is_empty() or not app.coverage_list_scroll.visible:
		return "#64: «Tutte le sedi» deve azzerare il focus anche dall'anteprima."
	# 4) Portrait 430×930: chip, pannello, target touch e modal tipici.
	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	app._select_data_overlay(5)
	await process_frame
	await process_frame
	if not app.coverage_panel.visible or not app.coverage_list_scroll.visible:
		return "#64 portrait: con l'overlay «Rete» attivo il pannello deve mostrare la lista."
	var vp: Rect2 = app.get_viewport_rect()
	var panel_rect: Rect2 = app.coverage_panel.get_global_rect()
	for i in range(6):
		var bounds: Rect2 = app.data_chips[i].get_global_rect()
		if bounds.size.y < 44 or not vp.encloses(bounds) \
				or bounds.intersects(app.minimap_panel.get_global_rect()) \
				or bounds.intersects(app.hud_top_band.get_global_rect()) \
				or bounds.intersects(panel_rect):
			return "#64 portrait: chip Dati sovrapposti al pannello «Rete», al minimap o fuori viewport."
	if not vp.encloses(panel_rect) or panel_rect.intersects(app.minimap_panel.get_global_rect()) \
			or panel_rect.intersects(app.hud_top_band.get_global_rect()):
		return "#64 portrait: il pannello «Rete» non deve coprire minimap o barra top."
	if app.coverage_list_scroll.custom_minimum_size.y > 210.0:
		return "#64 portrait: la lista sedi deve restare entro ~210 px."
	if app.coverage_list_scroll.mouse_filter != Control.MOUSE_FILTER_PASS:
		return "#64 portrait: la lista sedi deve lasciare passare il touch (scroll)."
	for node in app.coverage_panel.find_children("*", "Button", true, false):
		var btn := node as Button
		if btn.visible and not btn.is_queued_for_deletion() \
				and btn.custom_minimum_size.y < MainApp.TOUCH_MIN_HEIGHT - 0.5:
			return "#64 portrait: pulsanti del pannello «Rete» sotto il target touch (44 px)."
	# Una riga è tocco reale: isola la sede posseduta (ora l'unica: hq_centro).
	var row := _find_button(app.coverage_list, "Garage centrale")
	if row == null:
		return "#64 portrait: la lista deve contenere la riga della sede posseduta."
	row.pressed.emit()
	await process_frame
	await process_frame
	if app.city_map.get_coverage_focus() != "hq_centro":
		return "#64 portrait: il tocco della riga deve isolare la sede."
	# Modal sede tipico: leggibile SENZA scorrere in portrait.
	app._show_hq_site("hq_centro")
	await process_frame
	await process_frame
	var pfit := _portrait_modal_error(app, false, false)
	if not pfit.is_empty():
		return "#64 portrait: scheda sede: " + pfit
	app._hide_modal()
	root.size = Vector2i(1280, 720)
	await process_frame
	app._select_data_overlay(0)
	return ""


func _test_bancarotta(app, game) -> String:
	# Cassa pari ai costi reali (sede e canoni): il giorno li paga e chiude
	# a zero. Il core non addebita spese maggiori della cassa disponibile.
	if not game.manage_hq("hq_centro", "sell_van") or not game.manage_hq("hq_centro", "hire_tech"):
		return "Fixture bancarotta: gestione della squadra non riuscita."
	game.repair("station")
	for loc in game.locations:
		for m in loc["machines"]:
			m["stock"] = 0
	var projected: Dictionary = game.forecast_next_day()
	game.cash = float(projected["hq_cost"]) + float(projected["rent"])
	app._set_auto_day(true)
	app._on_machine_clicked("gym")
	app._show_network()
	for i in range(3):
		game.advance_day()
		if game.is_bankrupt():
			break
	await process_frame
	await process_frame
	var title := _modal_label_with(app, "Bancarotta — fine dell'impresa")
	if not game.is_bankrupt() or title == null or not app.modal_panel.visible \
			or app.panel.visible or app._auto_running or not app.next_day.disabled \
			or not app.auto_day.disabled or app.forecast_label.text != "Prev. —":
		return "#39: la bancarotta non ha sostituito i pannelli o spento i controlli."
	var summary: Dictionary = game.accounting_summary()
	if not _has_accounting_values(app, summary, true) \
			or not _modal_has_text(app, "Giorni di attività: %d" % summary["days"]) \
			or not _modal_has_text(app, "Reputazione finale: %d/100" % int(summary["reputation"])) \
			or not _modal_has_text(app, "Concessioni attive: %d" % summary["active_concessions"]) \
			or not _modal_has_text(app, "Distributori installati: %d" % summary["machines"]) \
			or not _modal_has_text(app, "Sede posseduta: %s" % summary["hq_name"]) \
			or not _modal_has_text(app, "Valore residuo stimato: €%.2f" % summary["residual_value"]) \
			or not _modal_has_text(app, "Rivendite/rimborsi €%.2f" % summary["resale"]) \
			or not _modal_has_text(app, "Riparazioni/manutenzione €%.2f" % summary["maintenance"]) \
			or not _modal_has_text(app, "Trasporti €%.2f" % summary["logistics"]) \
			or not _modal_has_text(app, "Tecnici €%.2f" % summary["invest_detail"]["invest_techs"]):
		return "#39: statistiche finali incoerenti con accounting_summary()."
	var fit := _modal_fit_error(app)
	if not fit.is_empty():
		return "#39 desktop: " + fit
	_click(Vector2(15, 160))
	app.notification(1007)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	app._hide_modal()
	app._on_district_clicked("school")
	app._on_machine_clicked("gym")
	app._on_next_day()
	app._tick_auto_day(MainApp.AUTO_DAY_SECONDS * 2)
	if not app.modal_panel.visible or not app.modal_backdrop.visible or not title.is_inside_tree() \
			or app.menu_root.visible or app.panel.visible or int(game.day) != int(summary["days"]):
		return "#39: backdrop, Indietro, ESC o giorno/mappa hanno aggirato la schermata finale."

	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	fit = _portrait_modal_error(app)
	if not fit.is_empty():
		return "#39 portrait: " + fit
	var actions: Array[Node] = app.modal_panel.find_children("*", "Button", true, false)
	if actions.size() != 2 or _find_button(app.modal_panel, "Chiudi") != null:
		return "#39: il finale non deve esporre azioni di chiusura generiche."
	if not _click_button(app.modal_panel, "Torna al menu") or not app.menu_root.visible \
			or app.modal_panel.visible or app.playing or app.menu_resume.text != "Continua":
		return "#39: Torna al menu non ha riaperto il menu principale."
	# Cambia lo stato RAM senza salvare, per provare che Continua rilegga il
	# flag dal disco, non solo che riapra un popup già esistente.
	game._reset_state()
	app.menu_resume.pressed.emit()
	await process_frame
	await process_frame
	if not game.is_bankrupt() or not app.modal_panel.visible or app.menu_root.visible \
			or not _modal_has_text(app, "Bancarotta — fine dell'impresa"):
		return "#39: Continua non mostra immediatamente la bancarotta salvata."

	app.seed_input.text = "2147483647" # non deve essere riutilizzato
	if not _click_button(app.modal_panel, "Nuova partita"):
		return "#39: azione Nuova partita assente."
	summary = game.accounting_summary()
	if game.is_bankrupt() or int(game.day) != 1 or app.modal_panel.visible or app.menu_root.visible \
			or not app.playing or app.next_day.disabled or app.auto_day.disabled \
			or int(game.seed) <= 0 or int(game.seed) == 2147483647:
		return "#39: Nuova partita non è ripartita pulita con seme casuale."
	for key in ["income_total", "expenses_total", "result", "investments", "machines", "active_concessions"]:
		if not is_zero_approx(float(summary[key])):
			return "#39: contatore non azzerato in Nuova partita: " + key
	return ""


# Issue #47: con molte concessioni sbloccate il pulsante «Rinnova…» delle
# scadute deve restare visibile dentro il modal (non nascosto dallo scroll
# delle righe) in Panoramica, Concessioni e Distributori, a 1280×720 e
# 430×930; il click apre il modal di rinnovo della concessione scaduta.
func _test_rinnova_visibile(app, game) -> String:
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	app.seed_input.text = "12345"
	app._start_new_game()
	await process_frame
	for loc in game.locations:
		loc["unlocked"] = true
	var scaduta_id := String(game.locations[game.locations.size() - 1]["id"])
	var scaduta_name := String(game.locations[game.locations.size() - 1]["name"])
	game._location(scaduta_id)["concessione"]["scaduta"] = true
	for sz in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = sz
		await process_frame
		await process_frame
		app._layout_responsive(Vector2(sz))
		for tab_name in ["Panoramica", "Concessioni", "Distributori"]:
			app._show_network()
			await process_frame
			if tab_name != "Panoramica":
				if not _press_network_tab(app, tab_name):
					return "#47: la vista Rete non espone la scheda «%s»." % tab_name
				await process_frame
			await process_frame
			await process_frame
			var renew_btn := _find_button(app.modal_panel, "Rinnova…")
			if renew_btn == null or not renew_btn.is_visible_in_tree():
				return "#47: pulsante Rinnova… assente nella scheda %s (%s)." % [tab_name, str(sz)]
			var panel_rect: Rect2 = app.modal_panel.get_global_rect()
			var btn_rect := renew_btn.get_global_rect()
			if not panel_rect.encloses(btn_rect):
				return "#47: Rinnova… fuori dal modal in %s (%s): %s fuori da %s." \
						% [tab_name, str(sz), str(btn_rect), str(panel_rect)]
			var renew_sb := renew_btn.get_theme_stylebox("normal")
			if not (renew_sb is StyleBoxFlat) \
					or (renew_sb as StyleBoxFlat).bg_color != MapData.COL["highlight"]:
				return "#47: Rinnova… deve avere sfondo d'accento visibile (non nero/trasparente)."
			for node in app.modal_panel.find_children("*", "ScrollContainer", true, false):
				var sc := node as ScrollContainer
				if not sc.is_visible_in_tree() or not sc.is_ancestor_of(renew_btn):
					continue
				var sr := sc.get_global_rect()
				if btn_rect.position.y < sr.position.y or btn_rect.end.y > sr.end.y \
						or btn_rect.position.x < sr.position.x or btn_rect.end.x > sr.end.x:
					return "#47: Rinnova… nascosto dallo scroll in %s (%s): %s fuori da %s." \
							% [tab_name, str(sz), str(btn_rect), str(sr)]
			if sz == Vector2i(1280, 720) and tab_name == "Concessioni":
				renew_btn.pressed.emit()
				await process_frame
				if not app.modal_panel.visible \
						or not _modal_has_text(app, "Concessione scaduta — %s" % scaduta_name):
					return "#47: Rinnova… non apre il modal di rinnovo della concessione scaduta."
			app._hide_modal()
	root.size = Vector2i(1280, 720)
	await process_frame
	return ""


func _has_accounting_values(app, summary: Dictionary, final_report: bool) -> bool:
	var income := "Incassi totali" if final_report else "Entrate totali"
	var expenses := "Spese totali" if final_report else "Uscite totali"
	var cash := "Cassa finale" if final_report else "Cassa attuale"
	var result := _modal_label_with(app, "Risultato dell'impresa: %+.2f €" % summary["result"])
	return _modal_has_text(app, "%s: €%.2f" % [income, summary["income_total"]]) \
			and _modal_has_text(app, "%s: €%.2f" % [expenses, summary["expenses_total"]]) \
			and _modal_has_text(app, "%s: €%.2f" % [cash, summary["cash"]]) \
			and _modal_has_text(app, "Picco di cassa: €%.2f" % summary["peak_cash"]) \
			and result != null \
			and result.modulate == (MainApp.COL_ALERT if summary["result"] < 0 else MainApp.COL_OK)


func _machine_rows(app) -> Array[Button]:
	var rows: Array[Button] = []
	for node in app.modal_panel.find_children("*", "Button", true, false):
		if node.has_meta("machine_loc"):
			rows.append(node as Button)
	return rows


func _machine_row(rows: Array[Button], lid: String, slot: int) -> Button:
	for row in rows:
		if row.get_meta("machine_loc") == lid and int(row.get_meta("machine_slot")) == slot:
			return row
	return null


func _portrait_modal_error(app, allow_scroll := false, expect_details := true) -> String:
	var modal: Rect2 = app.modal_panel.get_global_rect()
	var vp: Rect2 = app.get_viewport_rect()
	if not vp.encloses(modal):
		return "modale oltre il viewport."
	var scrolls: Array[Node] = app.modal_panel.find_children("*", "ScrollContainer", true, false)
	if scrolls.size() != 1:
		return "in portrait serve solo lo scroll di sicurezza esterno."
	var scroll := scrolls[0] as ScrollContainer
	var content := scroll.get_child(0) as Control
	if not allow_scroll and content.get_combined_minimum_size().y > scroll.size.y + 2.0:
		return "il contenuto tipico deve essere leggibile senza scorrere."
	var titles := 0
	var details := 0
	for node in app.modal_panel.find_children("*", "Label", true, false):
		if node.visible:
			var font: int = node.get_theme_font_size("font_size")
			titles += int(font == MainApp.MODAL_TITLE_SIZE)
			details += int(font == MainApp.MODAL_SMALL_SIZE)
			if font < MainApp.MODAL_SMALL_SIZE or font > MainApp.MODAL_TITLE_SIZE:
				return "font fuori gerarchia."
	if titles != 1 or (expect_details and details == 0):
		return "titolo e dettagli non distinguibili."
	for node in app.modal_panel.find_children("*", "Button", true, false):
		if node.visible and (node.size.y < 44 or node.get_global_rect().end.x > modal.end.x):
			return "target touch troppo piccolo o fuori pannello: " + String(node.text)
	return ""


# Controllo strutturale dei modali compatti (issue #7). Ritorna "" se il modal
# visibile è a posto, altrimenti una descrizione dell'errore. Verifica:
#  - nessuno ScrollContainer annidato nei casi tipici (o, se presente, che il
#    contenuto non superi di più di 8 px l'altezza visibile dello scroll);
#  - il pannello resta 500×490 in desktop (non cresce per il contenuto);
#  - il bordo inferiore dei figli del contenuto rientra nell'altezza interna
#    del pannello (bounds reali, tolleranza 2 px: indipendente dai font).
func _modal_fit_error(app, allow_scroll := false) -> String:
	var modal: Control = app.modal_panel
	if not modal.visible:
		return "modal non visibile."
	var scrolls: Array[Node] = modal.find_children("*", "ScrollContainer", true, false)
	for node in scrolls:
		var sc := node as ScrollContainer
		var inner := sc.get_child(0) as Control if sc.get_child_count() > 0 else null
		if allow_scroll and (sc.size.y < 90.0 or not modal.get_global_rect().encloses(sc.get_global_rect())):
			return "area scorrevole troppo piccola o fuori pannello."
		if not allow_scroll and inner != null and inner.get_combined_minimum_size().y > sc.size.y + 8.0:
			return "ScrollContainer interno oltre l'altezza visibile (%.1f > %.1f + 8)." \
					% [inner.get_combined_minimum_size().y, sc.size.y]
	if not allow_scroll and not scrolls.is_empty():
		return "ScrollContainer annidato nel modal nel caso tipico (%d)." % scrolls.size()
	if modal.size.y > 490.5:
		return "il modal supera i 490 px di altezza (%.1f)." % modal.size.y
	if modal.get_child_count() == 0:
		return "modal vuoto."
	var content := modal.get_child(0) as Control
	if content == null:
		return "contenuto del modal non trovato."
	var bottom := 0.0
	for node in content.get_children():
		var child := node as Control
		if child == null or not child.visible:
			continue
		bottom = maxf(bottom, child.position.y + child.size.y)
	if bottom > content.size.y + 2.0:
		return "contenuto oltre l'altezza del modal (%.1f > %.1f)." % [bottom, content.size.y]
	return ""


# Selettore del catalogo prodotti (issue #12): l'OptionButton con una voce
# per prodotto di GameData. La priorità consegne ne ha meno (tre voci): il
# catalogo si riconosce dal conteggio.
func _product_option_of(app) -> OptionButton:
	for node in app.panel.find_children("*", "OptionButton", true, false):
		var opt := node as OptionButton
		if opt.item_count == GameData.PRODUCTS.size():
			return opt
	return null


func _test_diagnostics_from_menu(app: MainApp) -> String:
	var entry := _find_button(app.menu_settings_contents, "Esporta diagnostica")
	if entry == null or not entry.is_visible_in_tree():
		return "Diagnostica: voce assente nelle Impostazioni."
	_click(entry.get_global_rect().get_center())
	await process_frame
	if not app.modal_panel.visible or not _modal_has_text(app, "Nessun salvataggio disponibile") \
			or not _click_button(app.modal_panel, "Chiudi"):
		return "Diagnostica: il menu senza partita deve mostrare il messaggio e il pulsante Chiudi."
	await process_frame
	if app.modal_panel.visible or not app.menu_settings_contents.is_visible_in_tree() \
			or root.gui_get_focus_owner() != entry:
		return "Diagnostica: Chiudi deve tornare alle Impostazioni e ripristinare il focus."
	var before: Dictionary = app.game._build_snapshot()
	var saved := before.duplicate(true)
	saved["day"] = 17
	saved["cash"] = 251.0
	var backup := SaveSystem._backup_path(save_path)
	if SaveSystem._write_file(save_path, "principale corrotto") != OK \
			or SaveSystem._write_file(backup, JSON.stringify(saved)) != OK:
		return "Diagnostica: preparazione del backup di prova non riuscita."
	_click(entry.get_global_rect().get_center())
	await process_frame
	var preview := app.modal_panel.find_child("TestoDiagnostica", true, false) as RichTextLabel
	if preview == null or not "Giorno 17" in preview.text or not "251,00 €" in preview.text \
			or not _modal_has_text(app, "copia di riserva") or app.playing \
			or app.game._build_snapshot() != before or FileAccess.get_file_as_string(save_path) != "principale corrotto":
		return "Diagnostica: il backup va letto senza riparare il file o caricare la partita."
	_nav_key(KEY_ESCAPE)
	await process_frame
	DirAccess.remove_absolute(save_path)
	DirAccess.remove_absolute(backup)
	if app.modal_panel.visible or not app.menu_settings_contents.is_visible_in_tree():
		return "Diagnostica: ESC dal report del salvataggio deve tornare alle Impostazioni."
	return ""


func _test_diagnostics_in_game(app: MainApp) -> String:
	var initial_size := root.size
	var entry := _find_button(app.menu_settings_contents, "Esporta diagnostica")
	var initial_cash: float = app.game.cash
	app.game.cash += 0.13 # In memoria, non presente nell'autosave.
	var live_cash := ("%.2f €" % app.game.cash).replace(".", ",")
	for viewport_size in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = viewport_size
		await process_frame
		await process_frame
		_click(entry.get_global_rect().get_center())
		await process_frame
		await process_frame
		var vp := app.get_viewport_rect()
		var report_rect := app.modal_panel.get_global_rect()
		var scroll := app.modal_panel.find_child("AnteprimaDiagnostica", true, false) as ScrollContainer
		var preview := app.modal_panel.find_child("TestoDiagnostica", true, false) as RichTextLabel
		var opt_in := app.modal_panel.find_children("*", "CheckButton", true, false)
		var copy := _find_button(app.modal_panel, "Copia report")
		var save := _find_button(app.modal_panel, "Salva file")
		var close := _find_button(app.modal_panel, "Chiudi")
		if not app.playing or not app.modal_panel.visible or not vp.encloses(report_rect) \
				or not _modal_has_text(app, "Nessun problema rilevato") or not _modal_has_text(app, "Partita corrente") \
				or preview == null or not "Giorno %d" % int(app.game.day) in preview.text \
				or not live_cash in preview.text or not "AVVISI" in preview.text \
				or scroll == null or not report_rect.encloses(scroll.get_global_rect()) \
				or not scroll.get_v_scroll_bar().visible or preview.get_theme_font_size("normal_font_size") < 14 \
				or copy == null or save == null or close == null or opt_in.size() != 1 \
				or copy.get_global_rect().intersects(save.get_global_rect()) \
				or save.get_global_rect().intersects(close.get_global_rect()) \
				or not report_rect.encloses(close.get_global_rect()):
			return "Diagnostica: report, esito e azioni non leggibili o non raggiungibili a %s." % viewport_size
		var toggle := opt_in[0] as CheckButton
		if toggle.button_pressed or (viewport_size.x < viewport_size.y and close.size.y < 44.0):
			return "Diagnostica: il salvataggio completo dev'essere opt-in, con azioni touch da 44 px."
		if DisplayServer.get_name() == "headless":
			_click(copy.get_global_rect().get_center())
			if not _modal_has_text(app, "Appunti non disponibili"):
				return "Diagnostica: la copia headless deve mostrare il fallback senza usare gli appunti."
		_click(toggle.get_global_rect().get_center())
		var snapshot: Variant = JSON.parse_string(preview.text)
		if not toggle.button_pressed or copy.text != "Copia JSON" or not snapshot is Dictionary \
				or int(snapshot["schema_version"]) != 2 or SaveSystem.validate_snapshot(snapshot) != OK:
			return "Diagnostica: l'opzione deve esporre un salvataggio schema 2 valido."
		_click(toggle.get_global_rect().get_center())
		if viewport_size.x < viewport_size.y:
			app.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		else:
			_click(Vector2(3, 3))
		await process_frame
		if app.modal_panel.visible or not app.menu_settings_contents.is_visible_in_tree() \
				or root.gui_get_focus_owner() != entry:
			return "Diagnostica: tocco esterno e Indietro devono chiudere solo il modale."
	root.size = initial_size
	app.game.cash = initial_cash
	await process_frame
	await process_frame
	return ""


func _modal_label_with(app, text: String) -> Label:
	for node in app.modal_panel.find_children("*", "Label", true, false):
		var label := node as Label
		if text in label.text:
			return label
	return null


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


# Testo presente nel pannello copertura «Rete» (issue #64): label del dettaglio
# o testo dei pulsanti-riga della lista. I nodi in coda a queue_free (liste
# ricostruite) vengono ignorati.
func _coverage_has_text(app, text: String) -> bool:
	for label in app.coverage_panel.find_children("*", "Label", true, false):
		if not label.is_queued_for_deletion() and text in label.text:
			return true
	for button in app.coverage_panel.find_children("*", "Button", true, false):
		if not button.is_queued_for_deletion() and text in button.text:
			return true
	return false


# Pulsante di una scheda della vista Rete (meta network_tab, issue #43).
func _network_tab_button(app, text: String) -> Button:
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var btn := node as Button
		if btn.visible and btn.has_meta("network_tab") and btn.text == text:
			return btn
	return null


# Attiva il segnale della scheda anche prima del primo layout; i percorsi
# che verificano l'hitbox aspettano invece che il Container abbia le misure.
func _press_network_tab(app, text: String) -> bool:
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var btn := node as Button
		if btn.visible and btn.has_meta("network_tab") and btn.text == text:
			btn.pressed.emit()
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


# Posizione attesa di CityMap._clamp_camera per un punto del mondo: la vista
# resta entro i bordi del layout attivo (centrata se la mappa entra tutta nel
# viewport). Stessa regola del consumer, per asserzioni sulla centratura.
func _clamped_view_center(map, point: Vector2) -> Vector2:
	var vp: Vector2 = map.get_viewport().get_visible_rect().size
	var w := float(map._layout.get("world_w", MapData.WORLD_W))
	var h := float(map._layout.get("world_h", MapData.WORLD_H))
	var hx: float = vp.x / (2.0 * map.camera.zoom.x)
	var hy: float = vp.y / (2.0 * map.camera.zoom.y)
	var cx: float = w / 2.0 if hx * 2.0 >= w else clampf(point.x, hx, w - hx)
	var cy: float = h / 2.0 if hy * 2.0 >= h else clampf(point.y, hy, h - hy)
	return Vector2(cx, cy)


func _finish(failure: String) -> void:
	for slot in [save_path, manual_path]:
		for suffix: String in ["", ".bak", ".tmp"]:
			var path: String = slot + suffix
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
	if failure.is_empty():
		print("OK: menu e bando, rete e pannello multi-distributore, layout e navigazione touch, città viva, eventi della città (#31), elenco e salto allo slot (#36), previsione e formule (#37), fine partita e ripresa (#39), contabilità (#40), imprevisti (#49), navigazione e ritorno al contesto (#65).")
		quit()
	else:
		push_error(failure)
		quit(1)
