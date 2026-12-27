extends SceneTree

# Test UI del mondo v4 ESPPLICITO (isolati con fronti indipendenti): le nuove
# partite nascono sempre in v5 (GameData.LATEST_WORLD), quindi il mondo v4 va
# forzato come fa test_mappa_v4_ui.gd per v3 (world_version + _init_locations
# + changed). Verifica che il percorso UI v5 NON abbia rotto i mondi legacy:
# layout identico a MapData.layout_for_seed(seed, 4), nessuna chiave
# "block_zones" (il renderer compatto v5 resta disattivato sotto _layout_wv<5),
# contenzione di corpi/targhe/pad di tutti i quartieri e hitbox/nomi delle 12
# sedi, più minimappa, zoom/fit e HUD. I mondi v1-v3 non hanno questo percorso
# di test; il tessuto v5 è coperto da test_mappa_v5_ui.gd.

const City := preload("res://src/map/CityMap.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_mappa_v4_ui_explicit_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var app: MainApp = load("res://src/Main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var city: City = app.city_map
	var game := app.game

	for seed_value in [7, 42]:
		# Nuova partita (v5) col seme, poi passaggio ESPlicito al mondo v4.
		app.seed_input.text = str(seed_value)
		app._start_new_game()
		await process_frame
		game.world_version = 4
		game._init_locations()
		game.changed.emit()
		await process_frame
		_check(game.world_version == 4 and city._layout_wv == 4,
				"seme %d: mondo v4 attivo dopo il passaggio esplicito" % seed_value)
		_check(app.playing and app.hud_top_band.is_visible_in_tree(),
				"seme %d: HUD superiore visibile in partita (v4)" % seed_value)
		_check(city._layout == MapData.layout_for_seed(seed_value, 4),
				"seme %d: layout attivo identico a layout_for_seed(%d, 4)" % [seed_value, seed_value])
		_check(not city._layout.has("block_zones"),
				"seme %d: il layout v4 non porta block_zones (renderer storico invariato)" % seed_value)
		_check_containment(app, seed_value)
		_check_sites(app, seed_value)
		_check_view(app, seed_value)

	app.free()
	await process_frame
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	quit(1 if failures else 0)


# Contenzione di TUTTI i quartieri v4 (a differenza del tessuto v5, in v4 i
# lotti non toccano i bordi della griglia): corpo e targa dentro il lotto, pad
# dentro il lotto e mai sovrapposti a corpo/targa (fronti indipendenti).
func _check_containment(app: MainApp, seed_value: int) -> void:
	var city: City = app.city_map
	var layout: Dictionary = city._layout
	var contained := true
	for d: Dictionary in layout["districts"]:
		var id := String(d["id"])
		var lot := city._tile_rect(d["rect"])
		var visual: Dictionary = city._district_visuals[id]
		contained = contained and not visual.is_empty() \
				and lot.encloses(visual["body"]) and lot.encloses(visual["label"])
		for pad: Rect2 in city._slot_pads[id]:
			contained = contained and lot.encloses(pad) \
					and not pad.intersects(visual["body"]) and not pad.intersects(visual["label"])
	_check(contained, "seme %d: corpi e targhe interni, pad liberi su entrambi i fronti" % seed_value)


# Le 12 sedi v4: hitbox al centro del lotto e nome dal catalogo.
func _check_sites(app: MainApp, seed_value: int) -> void:
	var city: City = app.city_map
	var layout: Dictionary = city._layout
	var sites_match := true
	for site: Dictionary in layout["hq_sites"]:
		var id := String(site["id"])
		var center := city.hq_site_world_center(id)
		sites_match = sites_match and city._hq_site_at(center).get("id") == id \
				and city._hq_site_name(id) == site["name"]
	_check(sites_match and layout["hq_sites"].size() == 12,
			"seme %d: nomi e hitbox delle 12 sedi" % seed_value)


# Vista: minimappa naviga, fit/zoom corretti sulla griglia 192×232, overlay
# «Rete» attivabile sul mondo legacy.
func _check_view(app: MainApp, seed_value: int) -> void:
	var city: City = app.city_map
	city.camera.zoom = Vector2.ONE
	var map: Rect2 = app.minimap_view._map_rect()
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = map.position + map.size * Vector2(0.75, 0.75)
	app.minimap_view._gui_input(mouse)
	var expected := Vector2(city._layout["world_w"], city._layout["world_h"]) * 0.75
	_check(map.has_area() and city.camera.position.is_equal_approx(expected),
			"seme %d: click sulla minimappa centra la vista" % seed_value)
	mouse.pressed = false
	app.minimap_view._gui_input(mouse)
	city.reset_camera_view()
	var fit: float = city.camera.zoom.x
	city.zoom_step(1)
	_check(is_equal_approx(fit, City.fit_zoom(root.get_visible_rect().size)) \
			and city.camera.zoom.x > fit,
			"seme %d: fit e zoom sulla griglia 192×232" % seed_value)
	city.set_data_overlay("distance")
	_check(city.data_overlay == "distance",
			"seme %d: overlay «Rete» attivabile sul mondo v4" % seed_value)
	city.set_data_overlay("")


func _check(condition: bool, label: String) -> void:
	print(("OK: " if condition else "FAIL: ") + label)
	if not condition:
		failures += 1
