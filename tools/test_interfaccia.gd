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
	_finish("")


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
		print("OK: Nuova partita e bando della Stazione raggiungibili tramite clic GUI.")
		quit()
	else:
		push_error(failure)
		quit(1)
