extends SceneTree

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
	var lot: Rect2 = map._tile_rect(MapData.district_by_id("station")["rect"])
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

	app._hide_modal()
	_click(station_point)
	_click(station_point)
	var options: Array[Node] = app.panel.find_children("*", "OptionButton", true, false)
	if options.is_empty() or options[0].item_count != GameData.PRODUCTS.size():
		_finish("Il distributore non mostra il catalogo dei prodotti.")
		return
	for index in range(options[0].item_count):
		var icon: Texture2D = options[0].get_item_icon(index)
		if icon == null or icon.get_size() != Vector2(16, 16):
			_finish("Icona del prodotto mancante o di dimensione errata.")
			return
	app._hide_panel()
	if not _click_button(app, "Obiettivi") or not app.modal_panel.visible:
		_finish("Il pulsante Obiettivi non apre il progresso della carriera.")
		return
	app._hide_modal()
	game.cash = 0.0
	game.advance_day()
	if not app.showing_career_end or not app.next_day.disabled:
		_finish("La sconfitta non mostra il finale o non blocca l’avanzamento.")
		return
	if not _click_button(app.modal_panel, "Torna al menu") or not app.menu_root.visible:
		_finish("Il finale non permette di tornare al menu.")
		return
	_finish("")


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
		print("OK: menu, bando, rete, prodotti, obiettivi e finale verificati tramite clic GUI.")
		quit()
	else:
		push_error(failure)
		quit(1)
