extends SceneTree

# Test UI mirati del mondo v5 (fase pre-release): consuma le zone REALI dei
# layout (block_zones) su semi 1 e 42, verifica lotti ai bordi, l'assenza di
# lavoro ripetuto a ogni frame (il rebuild accade solo al cambio di
# seme/mondo), costo del rebuild e i controlli di vista (input/minimappa,
# zoom/fit, HUD, overlay «Rete») sul mondo di default. I mondi v1-v4 non
# vengono toccati da questo test (vedi test_mappa_v4_ui_explicit.gd).

const City := preload("res://src/map/CityMap.gd")
const KNOWN_ZONES := ["residential", "commercial", "industrial", "green"]

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_mappa_v5_ui_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var app: MainApp = load("res://src/Main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var city: City = app.city_map
	var game := app.game

	app.seed_input.text = ""
	app.menu_new_game.pressed.emit()
	await process_frame
	_check(app.playing and not app.menu_root.visible and game.seed > 0 \
			and game.world_version == GameData.LATEST_WORLD and city._layout_wv == 5,
			"nuova partita dal menu: mondo v5 di default e HUD attivo")
	_check(app.hud_top_band.is_visible_in_tree(), "HUD superiore visibile in partita")

	for seed_value in [1, 42]:
		app.seed_input.text = str(seed_value)
		app._start_new_game()
		await process_frame
		_check(city._layout == MapData.layout_for_seed(seed_value, 5),
				"seme %d: layout attivo v5" % seed_value)
		_check_zones(app, seed_value)
		_check_edge_lots(app, seed_value)
		_check_view(app, seed_value)

	# Nessun lavoro ripetuto a ogni frame: il layout resta lo stesso oggetto
	# (nessun rebuild) finché non cambiano seme/mondo; il rebuild forzato
	# costa poco (tessuto ~470 blocchi).
	var layout_ref: Dictionary = city._layout
	var seed_before: int = city._layout_seed
	for i in range(12):
		await process_frame
		_seed_citizens_tick(app)
	_check(is_same(city._layout, layout_ref) and city._layout_seed == seed_before,
			"12 frame senza rebuild: layout identico, nessuna geometria rielaborata")
	var started := Time.get_ticks_usec()
	app.seed_input.text = "7"
	app._start_new_game()
	await process_frame
	var rebuild_ms := (Time.get_ticks_usec() - started) / 1000.0
	_check(rebuild_ms < 2000.0, "rebuild v5 (layout + tessitura vista) sotto 2 s: %.0f ms" % rebuild_ms)
	_check(city._layout.get("block_zones", []).size() > 0, "il rebuild porta block_zones")

	app.free()
	await process_frame
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	quit(1 if failures else 0)


# Le zone reali del layout: block_zones parallelo a blocks, tutte e quattro
# le zone presenti e risolvibili via l'helper puro del renderer; il fallback
# difensivo (indice fuori scala / zona ignota) ricade su "plaza".
func _check_zones(app: MainApp, seed_value: int) -> void:
	var city: City = app.city_map
	var layout: Dictionary = city._layout
	var blocks: Array = layout["blocks"]
	var zones: Array = layout["block_zones"]
	_check(zones.size() == blocks.size() and blocks.size() > 100,
			"seme %d: block_zones parallelo a blocks (%d blocchi)" % [seed_value, blocks.size()])
	var counts := {}
	var known := true
	for i in range(blocks.size()):
		var zone := City.urban_block_zone(zones, i)
		known = known and zone in KNOWN_ZONES
		counts[zone] = int(counts.get(zone, 0)) + 1
	_check(known and counts.size() == 4 and counts.get("residential", 0) > 0 \
			and counts.get("commercial", 0) > 0 and counts.get("industrial", 0) > 0 \
			and counts.get("green", 0) > 0,
			"seme %d: le 4 zone distinguibili nel tessuto %s" % [seed_value, str(counts)])
	_check(City.urban_block_zone(zones, blocks.size()) == "plaza" \
			and City.urban_block_zone([], 0) == "plaza" \
			and City.urban_block_zone(["bogus"], 0) == "plaza",
			"seme %d: fallback difensivo delle zone" % seed_value)


# Lotti ai bordi della griglia (concessioni e sedi che toccano il confine):
# corpi, targhe e pad restano dentro il lotto e le hitbox rispondono.
func _check_edge_lots(app: MainApp, seed_value: int) -> void:
	var city: City = app.city_map
	var layout: Dictionary = city._layout
	var gw := int(layout["grid_w"])
	var gh := int(layout["grid_h"])
	var edges := 0
	var ok := true
	for d: Dictionary in layout["districts"]:
		var r: Rect2 = d["rect"]
		if r.position.x != 0 and r.position.y != 0 and r.end.x != gw and r.end.y != gh:
			continue
		edges += 1
		var id := String(d["id"])
		var lot := city._tile_rect(r)
		var visual: Dictionary = city._district_visuals.get(id, {})
		ok = ok and not visual.is_empty() and lot.encloses(visual["body"]) \
				and lot.encloses(visual["label"])
		for pad: Rect2 in city._slot_pads.get(id, []):
			ok = ok and lot.encloses(pad)
	_check(edges > 0 and ok, "seme %d: %d lotti a filo bordi con corpi/targhe/pad interni" % [seed_value, edges])
	var site_edge := 0
	var sites_ok := true
	for site: Dictionary in layout["hq_sites"]:
		var sr: Rect2 = site["rect"]
		if sr.position.x != 0 and sr.position.y != 0 and sr.end.x != gw and sr.end.y != gh:
			continue
		site_edge += 1
		var center := city.hq_site_world_center(String(site["id"]))
		sites_ok = sites_ok and city._hq_site_at(center).get("id") == site["id"]
	_check(sites_ok, "seme %d: hitbox sedi valide anche ai bordi (%d sedi a filo)" % [seed_value, site_edge])


# Vista: minimappa naviga, fit/zoom sulla griglia 192×232, overlay «Rete»
# con anelli e focus sede disponibili sul mondo v5.
func _check_view(app: MainApp, seed_value: int) -> void:
	var city: City = app.city_map
	city.camera.zoom = Vector2.ONE
	var map: Rect2 = app.minimap_view._map_rect()
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = map.position + map.size * Vector2(0.5, 0.25)
	app.minimap_view._gui_input(mouse)
	var expected := Vector2(city._layout["world_w"], city._layout["world_h"]) * Vector2(0.5, 0.25)
	_check(map.has_area() and city.camera.position.is_equal_approx(expected),
			"seme %d: click sulla minimappa centra la vista" % seed_value)
	mouse.pressed = false
	app.minimap_view._gui_input(mouse)
	city.reset_camera_view()
	var fit: float = city.camera.zoom.x
	city.zoom_step(1)
	_check(is_equal_approx(fit, City.fit_zoom(root.get_visible_rect().size)) \
			and city.camera.zoom.x > fit, "seme %d: fit e zoom sulla griglia 192×232" % seed_value)
	city.set_data_overlay("distance")
	_check(city.data_overlay == "distance",
			"seme %d: overlay «Rete» attivabile sul mondo v5" % seed_value)
	# Focus/anteprima su una sede del catalogo: level_override > 0 è un
	# WHAT-IF (acquisto/potenziamento) e funziona anche senza sede posseduta,
	# quindi il controllo non dipende dall'economia (a inizio partita non ci
	# sono sedi possedute né locazioni sbloccate).
	var site_id := String(city._layout["hq_sites"][0]["id"])
	city.set_coverage_focus(site_id, 2)
	_check(city.get_coverage_focus() == site_id and city.get_coverage_focus_level() == 2,
			"seme %d: focus/anteprima livello dell'overlay Rete" % seed_value)
	city.set_coverage_focus("")
	city.set_data_overlay("")


# Un tick di cittadini senza mutazioni di layout: serve a verificare che i
# frame animati non ricostruiscano la geometria statica.
func _seed_citizens_tick(app: MainApp) -> void:
	app.game.changed.emit()


func _check(condition: bool, label: String) -> void:
	print(("OK: " if condition else "FAIL: ") + label)
	if not condition:
		failures += 1