extends SceneTree

var settings_file := "user://test_schermo_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	MainApp.settings_path = settings_file
	SaveSystem.save_path = settings_file + ".save"
	SaveSystem.manual_save_path = settings_file + ".manual"
	# Fixture precedente a #74: nessuna chiave schermo_intero.
	var fixture := FileAccess.open(settings_file, FileAccess.WRITE)
	if fixture == null:
		_finish("Impossibile creare il file di test.")
		return
	fixture.store_string('{"musica_attiva":false,"volume_monete":0.37}')
	fixture.close()

	root.size = Vector2i(1280, 720)
	change_scene_to_file("res://src/Main.tscn")
	await scene_changed
	var app := current_scene as MainApp
	app.menu_settings.pressed.emit()
	for viewport_size in [Vector2i(1280, 720), Vector2i(430, 930)]:
		root.size = viewport_size
		for i in range(3):
			await process_frame
		var check := app._fullscreen_toggle
		var section := false
		for label in app.menu_settings_contents.find_children("*", "Label", true, false):
			if label.text == "Schermo" and label.is_visible_in_tree():
				section = true
		if not section or check.text != "Schermo intero" or not check.is_visible_in_tree() \
				or check.disabled or check.button_pressed or app._schermo_intero:
			_finish("Schermo intero deve essere visibile, abilitato e spento con il vecchio file.")
			return
		var rect := check.get_global_rect()
		if rect.size.y < 44 or not root.get_visible_rect().encloses(rect) \
				or rect.intersects(app._musica_toggle.get_global_rect()) \
				or not root.get_visible_rect().encloses(app.menu_settings_back.get_global_rect()):
			_finish("Layout Impostazioni non valido a %s." % str(viewport_size))
			return
	app._show_fullscreen_feedback("Il browser non ha consentito il cambio di modalità.")
	for i in range(3):
		await process_frame
	if not root.get_visible_rect().encloses(app._fullscreen_feedback.get_global_rect()) \
			or not root.get_visible_rect().encloses(app.menu_settings_back.get_global_rect()):
		_finish("Il messaggio del browser non deve coprire i comandi in portrait.")
		return
	app._show_fullscreen_feedback("")
	for i in range(3):
		await process_frame

	_click(app._fullscreen_toggle.get_global_rect().get_center())
	if not _has_fullscreen(app, true):
		_finish("Il clic headless deve attivare stato, preferenza e CheckButton.")
		return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(settings_file))
	if saved is not Dictionary or saved.get("schermo_intero") != true \
			or saved.get("musica_attiva") != false or saved.get("volume_monete") != 0.37:
		_finish("Il salvataggio dello schermo intero deve conservare anche le impostazioni audio.")
		return

	reload_current_scene()
	await scene_changed
	app = current_scene as MainApp
	if not _has_fullscreen(app, true):
		_finish("La preferenza attiva va ricaricata, anche senza una finestra.")
		return
	_f11(true)
	if not _has_fullscreen(app, true):
		_finish("La ripetizione del tasto F11 non deve invertire lo stato.")
		return
	_f11(false)
	if not _has_fullscreen(app, false):
		_finish("F11 deve disattivare lo schermo intero anche fuori da Impostazioni.")
		return
	app.menu_settings.pressed.emit()
	app.menu_settings_back.pressed.emit()
	if root.gui_get_focus_owner() != app.menu_settings:
		_finish("Torna al menu deve ripristinare il focus su Impostazioni.")
		return
	app._schermo_intero = true
	app._load_impostazioni()
	if app._schermo_intero:
		_finish("La preferenza disattivata da F11 va riletta dal file.")
		return
	_finish()


func _has_fullscreen(app: MainApp, expected: bool) -> bool:
	return app._fullscreen_active == expected and app._schermo_intero == expected \
			and app._fullscreen_toggle.button_pressed == expected


func _click(pos: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = pos
		root.push_input(event, true)


func _f11(echo: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F11
	event.pressed = true
	event.echo = echo
	root.push_input(event, true)


func _finish(error := "") -> void:
	for path in [settings_file, SaveSystem.save_path, SaveSystem.manual_save_path]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if error.is_empty():
		print("OK: Schermo intero")
	else:
		printerr("FAIL: ", error)
	quit(0 if error.is_empty() else 1)
