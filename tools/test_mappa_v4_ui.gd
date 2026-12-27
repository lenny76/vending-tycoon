extends SceneTree

const City := preload("res://src/map/CityMap.gd")
const SITE := "hq_centro"
const STATION := "station"
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_mappa_v4_ui_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var app: MainApp = load("res://src/Main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var city := app.city_map
	var game := app.game

	app.seed_input.text = ""
	app.menu_new_game.pressed.emit()
	await process_frame
	_check(app.playing and not app.menu_root.visible and game.seed > 0 and city._layout_wv == GameData.LATEST_WORLD,
		"Nuova partita con campo vuoto: seme casuale e mappa v5")

	app.seed_input.text = "1"
	app._start_new_game()
	await process_frame
	var first: Dictionary = city._layout
	var first_snapshot: Dictionary = game._build_snapshot()
	_check_layout(city, 1)
	var old_camera: Vector2 = city.camera.position
	city.camera.zoom = Vector2.ONE
	var map: Rect2 = app.minimap_view._map_rect()
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = map.position + map.size * Vector2(0.75, 0.75)
	app.minimap_view._gui_input(mouse)
	var expected := Vector2(first["world_w"], first["world_h"]) * 0.75
	_check(map.has_area() and city.camera.position.is_equal_approx(expected)
		and not city.camera.position.is_equal_approx(old_camera), "click sulla minimappa centra la vista")
	mouse.pressed = false
	app.minimap_view._gui_input(mouse)
	city.reset_camera_view()
	var fit: float = city.camera.zoom.x
	city.zoom_step(1)
	_check(is_equal_approx(fit, City.fit_zoom(root.get_visible_rect().size))
		and city.camera.zoom.x > fit, "fit e zoom sulla griglia 192×232")

	app.seed_input.text = "42"
	app._start_new_game()
	await process_frame
	_check_layout(city, 42)
	_check(first["districts"] != city._layout["districts"] and first["river"] != city._layout["river"]
		and app._world_identity == Vector2i(GameData.LATEST_WORLD, 42) and is_same(app.minimap_view._last_layout, city._layout),
		"il cambio seme rigenera la geometria e aggiorna UI/minimappa")
	await _check_interactions(app)

	_check(SaveSystem.write_snapshot(first_snapshot) == OK, "salvataggio isolato del primo seme")
	app.playing = false
	app._resume_game()
	await process_frame
	_check(app.playing and city._layout == first and game.seed == 1 and app._world_identity == Vector2i(GameData.LATEST_WORLD, 1),
		"Continua: stesso layout ripristinato dopo una partita con un altro seme")

	game.world_version = 3
	game._init_locations()
	game.changed.emit()
	await process_frame
	var legacy: Dictionary = city._layout
	_check(legacy == MapData.expanded_v3_layout() and city._district_visuals.is_empty()
		and City.bridge_span(legacy, legacy["bridges"][0]) == legacy["bridges"][0],
		"v3: layout fisso e resa legacy dei ponti/lotti")
	game.seed = 42
	game.changed.emit()
	await process_frame
	_check(city._layout == legacy, "v3 geometria invariata al cambio del seme")

	app.free()
	await process_frame
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	quit(1 if failures else 0)


func _check_layout(city: City, seed_value: int) -> void:
	var layout: Dictionary = city._layout
	_check(layout == MapData.layout_for_seed(seed_value, GameData.LATEST_WORLD)
		and layout["districts"].size() == 72 and layout["hq_sites"].size() == 12,
		"seme %d: tutti i lotti dal layout attivo" % seed_value)
	var river: Rect2 = layout["river"]
	var spans_match: bool = city._bridge_spans.size() == layout["bridges"].size()
	for i in range(layout["bridges"].size()):
		var crossing: Rect2 = (layout["bridges"][i] as Rect2).intersection(river)
		var span := city._tile_rect(crossing)
		spans_match = spans_match and crossing.size.y == river.size.y \
			and city._bridge_spans[i] == span and not city._water_effect_visible(span.grow(-1))
	_check(spans_match and city._water_effect_visible(city._tile_rect(Rect2(1, river.position.y + 1, 1, 1))),
		"seme %d: ringhiere e riflessi limitati al vero impalcato" % seed_value)
	var contained := true
	for d: Dictionary in layout["districts"]:
		var id := String(d["id"])
		var lot := city._tile_rect(d["rect"])
		var visual: Dictionary = city._district_visuals[id]
		contained = contained and lot.encloses(visual["body"]) and lot.encloses(visual["label"])
		for pad: Rect2 in city._slot_pads[id]:
			contained = contained and lot.encloses(pad) and not pad.intersects(visual["body"]) \
				and not pad.intersects(visual["label"])
	_check(contained, "seme %d: corpi e targhe interne, pad liberi su entrambi i fronti" % seed_value)
	var sites_match := true
	for site: Dictionary in layout["hq_sites"]:
		var id := String(site["id"])
		var center := city.hq_site_world_center(id)
		sites_match = sites_match and city._hq_site_at(center).get("id") == id \
			and city._hq_site_name(id) == site["name"]
	_check(sites_match, "seme %d: nomi e hitbox delle 12 sedi" % seed_value)


func _check_interactions(app: MainApp) -> void:
	var city := app.city_map
	var game := app.game
	city.camera.zoom = Vector2.ONE
	var site_center: Vector2 = city.hq_site_world_center(SITE)
	city.center_camera_on(site_center)
	await process_frame
	city._handle_click(city.get_canvas_transform() * site_center)
	_check(app.modal_panel.visible and String(app._route.get("key", "")).ends_with(":" + SITE),
		"il lotto sede apre il preventivo corretto")
	app._clear_navigation()
	game.submit_bid(STATION, game.rival_bid(STATION))
	_check(game.buy_hq(SITE) and game.manage_warehouse(SITE, "buy") and game.buy_machine(STATION, SITE)
		and game.manage_warehouse(SITE, "buy") and game.buy_machine(STATION, SITE),
		"installazione di due distributori reali per verificare lo slot")
	var pads: Array = city._slot_pads[STATION]
	var second: Vector2 = (pads[1] as Rect2).get_center()
	city.center_camera_on(second)
	await process_frame
	city._handle_click(city.get_canvas_transform() * second)
	_check(app.panel.visible and app.selected_loc_id == STATION and app._selected_slot == 1,
		"clic sul secondo pad verticale apre lo slot giusto")
	app._clear_navigation()
	city.set_data_overlay("distance")
	city.set_coverage_focus(SITE, 2)
	_check(city.get_coverage_focus() == SITE and city.get_coverage_focus_level() == 2,
		"Rete e anteprima livello disponibili in v5")
	city.set_time_of_day(1310, 0)
	city._event_fx = City.EventFx.CONCERT | City.EventFx.HEAT
	city.center_camera_on(city._stadium_lot.get_center())
	await process_frame


func _check(condition: bool, label: String) -> void:
	print(("OK: " if condition else "FAIL: ") + label)
	if not condition:
		failures += 1
