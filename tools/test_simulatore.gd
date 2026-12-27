extends SceneTree

const MAIN := preload("res://src/Main.tscn")
const Rhythm := preload("res://src/core/CityRhythm.gd")
var _path := "user://test_simulatore_%d.json" % OS.get_process_id()
var _manual_path := "user://test_simulatore_manuale_%d.json" % OS.get_process_id()

var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	var original_manual := SaveSystem.manual_save_path
	SaveSystem.save_path = _path
	SaveSystem.manual_save_path = _manual_path
	_clean()
	var app: MainApp = MAIN.instantiate()
	root.add_child(app)
	# Il test audio separato esercita la riproduzione; qui evitiamo playback
	# pendenti alla chiusura del driver headless.
	app._suoni_players.clear()
	var game = root.get_node("Game")

	# Crea un salvataggio realmente privo del nuovo campo e con seme non zero.
	var legacy: Dictionary = game._build_snapshot()
	legacy.erase("world_version")
	legacy["seed"] = 12345
	_check(SaveSystem.write_snapshot(legacy) == OK, "scrittura salvataggio storico")
	_check(game.load_saved_game() == OK and game.world_version == 1 and game.seed == 12345 \
			and game.locations.size() == 6, "ripresa città storica, stesso seme e sei locazioni")
	_check(app.city_map._district_by_id("stadium").is_empty(), "la città storica non mostra le strutture nuove")
	app.seed_input.text = "12345"
	app._start_new_game()
	_check(app.playing and game.world_version == GameData.LATEST_WORLD and game.locations.size() == 72, "nuova partita: 72 strutture (world v5)")
	var map = app.city_map
	var new_layout: Dictionary = MapData.generate_layout(12345, GameData.LATEST_WORLD)
	_check(map._layout == new_layout, "la mappa in gioco usa il seme della partita")
	_check(map._layout["grid_w"] == MapData.GRID_W3 and map._layout["grid_h"] == MapData.GRID_H3 \
			and map.camera.position == Vector2(MapData.WORLD_W3 / 2.0, MapData.WORLD_H3 / 2.0),
			"la camera si centra sulla nuova griglia (192×232, issue #62)")
	var viewport_center := root.get_visible_rect().size / 2.0
	map._zoom_at(viewport_center, 1.8)
	for location in game.locations:
		var id := String(location["id"])
		var district: Dictionary = map._district_by_id(id)
		_check(not district.is_empty(), "%s presente sulla mappa" % location["name"])
		if district.is_empty():
			continue
		var lot: Rect2 = district["rect"]
		var world := lot.get_center() * float(MapData.TILE)
		map.camera.position = world
		map._clamp_camera()
		map._handle_click(viewport_center + (world - map.camera.position) * map.camera.zoom.x)
		_check(app.modal_loc_id == id, "%s selezionabile dopo pan e zoom" % location["name"])
		app._hide_modal()
	_check(game._location("stadium")["tipo"] == "pubblico" \
			and game._location("factory")["tipo"] == "privato", "nuove strutture con contratti diversi")
	_check(game.traffic_for_day("stadium", 6) > game.traffic_for_day("stadium", 5) \
			and game.traffic_for_day("university", 6) < game.traffic_for_day("university", 5), "profili feriali e festivi distinti")
	for saturday in [6, 13]:
		var mods: Dictionary = game.event_modifiers(saturday)
		var expected := roundi(73.0 * 1.85 * float(mods["traffic_mult"])
				* float(mods["loc_traffic_mult"].get("stadium", 1.0)))
		_check(game.traffic_for_day("stadium", saturday) == expected, "stesso profilo di sabato, modificato dal calendario della città")
	var total := 0
	for phase in range(Rhythm.PHASES.size()):
		total += int(game.city_activity(6, phase)["stadium"])
	_check(total == game.traffic_for_day("stadium", 6), "le fasce orarie ripartiscono il passaggio senza alterare la domanda giornaliera")
	_check(game.city_activity(6, 0)["station"] > game.city_activity(6, 3)["station"] \
			and game.city_activity(6, 3)["gym"] > game.city_activity(6, 0)["gym"], "Stazione al mattino e Palestra la sera")
	_check(SaveSystem.load_snapshot()["snapshot"].get("world_version") == GameData.LATEST_WORLD, "versione città persistita")
	# Un salvataggio della mappa espansa precedente contiene solo le prime
	# dodici locazioni. Aprendolo, i lotti nuovi devono partire liberi.
	var old_expanded: Dictionary = game._build_snapshot()
	var new_snapshot: Dictionary = old_expanded.duplicate(true)
	old_expanded["world_version"] = 2
	var saved_locations: Array = old_expanded["locations"]
	old_expanded["locations"] = saved_locations.slice(0, 12)
	_check(SaveSystem.write_snapshot(old_expanded) == OK and game.load_saved_game() == OK,
			"caricamento di un salvataggio v2 con dodici lotti")
	var new_location: Dictionary = game._location("market")
	_check(game.world_version == 2 and game.locations.size() == 48 \
			and not new_location.is_empty() and not bool(new_location["unlocked"]),
			"il vecchio salvataggio riceve i lotti mancanti del catalogo v2, non quelli v3/v4/v5")
	_check(SaveSystem.write_snapshot(new_snapshot) == OK and game.load_saved_game() == OK \
			and game.world_version == GameData.LATEST_WORLD and game.seed == 12345 and map._layout == new_layout,
			"passaggio v5 → v2 → v5: il seme salvato ripristina la stessa mappa")
	legacy["world_version"] = 999
	_check(SaveSystem.validate_snapshot(legacy) == ERR_FILE_CORRUPT, "versione ignota rifiutata")

	# Una locazione nuova firmata e realmente vendente; il turno automatico
	# deve produrre le stesse vendite stimate con macchina nuova a listino.
	game.day = 5
	game.cash = 3000.0
	game.sign_agreement("factory")
	_check(game.buy_hq("hq_est") and game.manage_warehouse("hq_est", "buy")
		and game.buy_machine("factory", "hq_est"), "fabbrica servita dal magazzino del lotto est")
	game.set_product("factory", "coffee")
	game.restock("factory")
	var before: Dictionary = game._build_snapshot()
	var forecast: Dictionary = game.forecast_for_product("factory", "coffee")
	_check(forecast["sales"] > 0, "previsione utile per la Fabbrica")
	var interval := MainApp.AUTO_DAY_SECONDS
	app._tick_auto_day(interval)
	_check(game.day == 5, "la partita non avanza senza consenso")
	app.auto_day.pressed.emit()
	app._on_district_clicked("stadium")
	app._tick_auto_day(interval)
	_check(game.day == 5, "il bando sospende l'orologio")
	app._hide_modal()
	app._tick_auto_day(interval / 2.0)
	_check(game.day == 5, "nessun giorno prima della soglia")
	_check(app._city_phase == 2 and app.city_clock_label.text.begins_with("15:00"), \
			"la città cambia fascia prima della contabilità")
	var city_phase: int = app._city_phase
	app.auto_day.pressed.emit()
	app._tick_auto_day(interval)
	_check(app._city_phase == city_phase and app.city_clock_label.text.ends_with("In pausa"), "pausa: l'orologio mantiene la fascia")
	app.auto_day.pressed.emit()
	app._tick_auto_day(interval / 2.0)
	var after_auto: Dictionary = game._build_snapshot()
	var machine: Dictionary = game._location("factory")["machine"]
	_check(game.day == 6 and int(machine["stock"]) == GameData.MACHINE_CAPACITY - int(forecast["sales"]), \
			"turno automatico: vendite effettive coerenti con il sabato previsto")
	_check(SaveSystem.load_snapshot()["snapshot"]["day"] == 6, "turno automatico salvato")
	app.auto_day.pressed.emit()
	app._tick_auto_day(interval * 2.0)
	_check(game.day == 6, "il pulsante Pausa ferma i turni")
	_check(SaveSystem.write_snapshot(before) == OK and game.load_saved_game() == OK, "ripristino prima del turno")
	app.next_day.pressed.emit()
	_check(game._build_snapshot() == after_auto, "turno manuale e automatico identici")
	app.auto_day.pressed.emit()
	app._show_menu()
	app._resume_game()
	app._tick_auto_day(interval)
	_check(game.day == 6 and not app._auto_running, "ritorno dal menu senza avanzamento automatico")
	app.auto_day.pressed.emit()
	app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	app._tick_auto_day(interval)
	_check(game.day == 6 and not app._auto_running, "perdita del focus: niente avanzamento")

	game.cash = 30000.0
	game.reputation = 80.0
	for definition in GameData.LOCATIONS + GameData.EXPANDED_LOCATIONS:
		var id := String(definition["id"])
		if not game._location(id)["unlocked"]:
			if definition["tipo"] == "pubblico":
				game.submit_bid(id, game.rival_bid(id))
			else:
				game.sign_agreement(id)
		if game._location(id)["machine"] == null:
			_check(game.manage_warehouse("hq_est", "buy") and game.buy_machine(id, "hq_est"),
				"%s: installazione dal magazzino del lotto est" % definition["name"])
		game.restock(id)
		var installed: Variant = game._location(id)["machine"]
		_check(installed != null and int(installed["stock"]) == GameData.MACHINE_CAPACITY, \
				"%s: contratto, installazione e rifornimento" % definition["name"])
	await process_frame
	app.map_zoom_reset.pressed.emit()
	var fit: float = map.camera.zoom.x
	var fit_view: Rect2 = map.camera_world_view()
	for step in range(8):
		app.map_zoom_in.pressed.emit()
		if map.camera_world_view().size.x < float(MapData.WORLD_W3) \
				and map.camera_world_view().size.y < float(MapData.WORLD_H3):
			break
	var zoom_view: Rect2 = map.camera_world_view()
	_check(map.camera.zoom.x > fit and zoom_view.size.y < fit_view.size.y, "pulsante + restringe il riquadro di vista")
	var mini: Rect2 = app.minimap_view._map_rect()
	_check(app.minimap_panel.visible and mini.has_area(), "minimappa visibile durante la partita")
	_check(is_equal_approx(mini.size.x / mini.size.y, 3072.0 / 3712.0),
			"minimappa mantiene le proporzioni della mappa 192×232")
	app.minimap_view._navigate(mini.position + mini.size * 0.95)
	var camera_center: Vector2 = map.camera.position
	_check(camera_center.x > MapData.WORLD_W3 / 2.0 and camera_center.y > MapData.WORLD_H3 / 2.0,
			"la minimappa permette di spostarsi su entrambi gli assi (centro %s, vista %s)" % [camera_center, zoom_view.size])
	app.map_zoom_out.pressed.emit()
	_check(map.camera_world_view().size.x > zoom_view.size.x, "pulsante − mostra più mappa")
	app.map_zoom_reset.pressed.emit()
	_check(map.camera.position.is_equal_approx(Vector2(MapData.WORLD_W3 / 2.0, MapData.WORLD_H3 / 2.0)),
			"Centra ripristina la vista iniziale")
	_test_manual_save(app, game)
	app._layout_responsive(Vector2(390, 844))
	_check(app.guide_label.get_theme_font_size("font_size") >= 18 \
			and app.log_label.get_theme_font_size("normal_font_size") >= 15, "testi HUD più grandi in verticale")
	_check(app.map_zoom_in.custom_minimum_size.y >= 44.0, "zoom con bersaglio touch da 44 px")
	var modal_height := app.modal_panel.offset_bottom - app.modal_panel.offset_top
	var detail_height := app.panel.offset_bottom - app.panel.offset_top
	_check(is_equal_approx(modal_height, 759.0) and is_equal_approx(detail_height, modal_height),
			"schede mobile a quasi tutta altezza, senza uscire dallo schermo")
	_clean()
	SaveSystem.save_path = original
	SaveSystem.manual_save_path = original_manual
	app.queue_free()
	await process_frame
	quit(1 if failed else 0)


func _test_manual_save(app: MainApp, game: Node) -> void:
	var saved_day := int(game.day)
	var saved_cash := float(game.cash)
	app.btn_menu.pressed.emit()
	_check(app.menu_save_game.is_visible_in_tree() and app.menu_load_manual.disabled,
			"il menu di gioco offre Salva e segnala lo slot manuale vuoto")
	app.menu_save_game.pressed.emit()
	_check(game.has_manual_save() and not app.menu_load_manual.disabled, "Salva crea uno slot manuale caricabile")
	app.menu_save_game.pressed.emit()
	_check(app.checkpoint_prompt.visible, "sovrascrivere uno slot manuale richiede conferma")
	app.checkpoint_cancel.pressed.emit()
	app.menu_resume.pressed.emit()
	game.cash += 10.0
	_check(game.save_game() == OK, "l'autosalvataggio prosegue dopo la copia manuale")
	app.btn_menu.pressed.emit()
	app.menu_load_manual.pressed.emit()
	_check(app.checkpoint_prompt.visible and is_equal_approx(float(game.cash), saved_cash + 10.0),
			"Carica richiede conferma e non modifica subito la partita")
	app.checkpoint_cancel.pressed.emit()
	_check(app.menu_contents.visible and is_equal_approx(float(game.cash), saved_cash + 10.0),
			"Annulla lascia intatti i progressi")
	app.menu_load_manual.pressed.emit()
	app.checkpoint_confirm.pressed.emit()
	_check(app.playing and not app.menu_root.visible and int(game.day) == saved_day
			and is_equal_approx(float(game.cash), saved_cash), "la copia manuale riprende dalla giornata e dalla cassa salvate")


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		failed += 1
		push_error(message)


func _clean() -> void:
	for save_file in [_path, _manual_path]:
		for ext in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(save_file + ext):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(save_file + ext))
