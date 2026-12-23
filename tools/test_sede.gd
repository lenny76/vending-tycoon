extends SceneTree

const MAIN := preload("res://src/Main.tscn")
const Rules := preload("res://src/core/CareerRules.gd")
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
	for candidate in sites + map._layout["districts"]:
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
	_check(float(Rules.objectives(game)["margin"]) == -8.0, "il margine include il mantenimento")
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
	for suffix in ["", ".tmp", ".bak"]:
		var path := SaveSystem.save_path + String(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveSystem.save_path = original
	app.queue_free()
	await process_frame
	quit(1 if _failures else 0)


func _button(app: MainApp, text: String) -> Button:
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text.begins_with(text):
			return button
	return null


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		_failures += 1
		push_error(message)
