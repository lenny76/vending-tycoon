extends SceneTree

# ---------------------------------------------------------------------------
# Test headless della generazione deterministica dei layout di mappa (v0.5.0),
# della città espansa 128×152 (issue #55, world_version 2; dalla v0.8.5 con la
# classificazione a zone dei blocchi urbani) e del world v3 192×232 (issue
# #62, world_version 3 — fase geometria).
# Eseguire con:
#   godot --headless --path . -s tools/test_layout.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre (world_version 1 — generatore storico, invariato):
#  1. Seme 0 => layout ESATTAMENTE come le costanti legacy (ROADS/DISTRICTS):
#     compatibilità con i salvataggi v0.4.x.
#  2. Determinismo: stesso seme => layout identico (generazioni ripetute).
#  3. Validità su 50 semi: 6 id unici e fissi, nessun overlap
#     Quartiere-Quartiere / Quartiere-Strada, tutto dentro la griglia 64×40,
#     ogni quartiere adiacente a una strada, pad 3×2 valido — controlli
#     strutturali diretti + MapData.layout_errors().
#  4. Varietà: ≥30 layout distinti su 50 semi e tutte e tre le reti
#     (1–3 avenues verticali) rappresentate.
#  5. Validatore: layout manomatti vengono segnalati con errori in italiano.
#  6. pad_for legacy == pad_for_in sul layout legacy; pad_for_in difensivo
#     con quartiere vuoto.
#
# Copre (world_version 2 — città espansa):
#  7. API unificata: generate_layout(seed, wv) == layout_for_seed(seed, wv);
#     default world_version = 1; layout_for_seed(0, 2) NON è il legacy.
#  8. Geometria fissa 128×152 (world 2048×2432 px; issue #55), indipendente dal seme:
#     48 quartieri con id/nomi/colori di DISTRICTS_V2 (i 6 legacy + i 42 di
#     GameData.EXPANDED_LOCATIONS), fiume,
#     esattamente 2 ponti che lo attraversano, strade locali mai sul fiume,
#     45 blocchi urbani interni; le 12 divisioni v0.8.0 lasciano un vicolo di
#     1 tile tra metà ovest e metà est.
#  8b. Quartieri compatti: ogni quartiere è una striscia di 8 tile che tocca un
#     viale assiale (distanza ≤ 0.001) — lotti servibili, non lastre di pieno
#     blocco; la città resta leggibile da lontano.
#  8c. Otto lotti sede cliccabili (hq_sites): id/nomi fissi (combaciano con
#     GameData.HQ_SITES), rect esatti di HQ_SITES_V2, senza sovrapposizioni
#     (quartieri, strade, fiume, blocchi, fra loro), adiacenti a una strada.
#  9. Determinismo v2: stesso layout per semi diversi (geometria fissa).
# 10. Validità v2 su 50 semi: layout_errors vuoto + controlli diretti
#     (overlap, adiacenza, pad 3×2 rivolto a un viale, id completi, HQ).
# 11. Validatore v2 negativo: layout manomatti segnalati in italiano.
# 12. I layout v1 non contengono MAI gli id della città espansa né la chiave
#     'hq_sites' (i lotti sede esistono solo dalla versione del mondo 2).
# 13. Zone dei blocchi urbani v2 (v0.8.5): block_zone_v2 classifica ogni
#     BLOCKS_V2 con una chiave di BLOCK_ZONES_V2 (residential/commercial/
#     industrial/green); gruppi posizionali contigui e FISSI (nessuna
#     assegnazione casuale, stesso esito per ogni seme) — residenziale ovest/
#     nord-ovest, commerciale attorno ai viali centrali, industriale sud-est/
#     Fabbrica, verde nei cuscinetti tra i gruppi; ≥4 blocchi per zona
#     principale.
# 14. Snapshot di geometria (byte per byte): v1 (ROADS + 6 lotti legacy) e v2
#     (45 blocchi, 48 lotti, fiume, ponti, viali, 8 lotti sede).
# 15. Helper puri «città viva» (issue #18): frame LED dei distributori, alpha
#     della tinta serale (0 di giorno, smoothstep monotono fino a 0.42 a
#     mezzanotte), pioggia deterministica per (seme, giorno) e visibilità dei
#     passanti in funzione della quota di transito.
# ---------------------------------------------------------------------------

const CityMapScript := preload("res://src/map/CityMap.gd")

var _failures := 0


func _init() -> void:
	print("=== Test layout ===")
	_test_seme_zero_legacy()
	_test_determinismo()
	_test_validita_50_semi()
	_test_varieta()
	_test_validatore_negativo()
	_test_pad_legacy()
	_test_v2_api()
	_test_v2_geometria()
	_test_v2_determinismo()
	_test_v2_validita_50_semi()
	_test_v2_validatore_negativo()
	_test_v2_zone_blocchi()
	_test_v3_geometria()
	_test_v3_zone_blocchi()
	_test_geometria_snapshot()
	_test_v1_nuovi_id_assenti()
	_test_citta_viva_helpers()
	_test_city_details()
	_test_data_layers()
	_test_visual_depth()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


func _test_visual_depth() -> void:
	var roof := Rect2(100, 100, 80, 80)
	var shade := CityMapScript.building_shadow(roof)
	_check(roof.intersects(shade) and shade.get_area() < roof.get_area()
		and shade.get_center().x > roof.get_center().x and shade.get_center().y > roof.get_center().y,
		"L'ombra resta compatta e cade verso sud-est")
	_check(not CityMapScript.close_detail(0.60) and CityMapScript.close_detail(1.0),
		"LOD: i piccoli dettagli non competono con la sagoma in vista città")
	_check(CityMapScript.window_light(720, true) == 0.0
		and CityMapScript.window_light(1440, false) == 0.0
		and CityMapScript.window_light(1190, true) < CityMapScript.window_light(1440, true),
		"Finestre spente di giorno e in blackout, crescendo serale con alimentazione")
	_check(CityMapScript.dawn_light(420) > CityMapScript.dawn_light(515)
		and CityMapScript.dawn_light(720) == 0.0, "Foschia calda circoscritta all'alba")
	_check(CityMapScript.morning_haze(390) > CityMapScript.morning_haze(485)
		and CityMapScript.morning_haze(485) > CityMapScript.morning_haze(600),
		"Velo mattutino: picco all'alba e dissolvenza prima del giorno")
	_check(CityMapScript.twilight_alpha(960) == 0.0
		and CityMapScript.twilight_alpha(1040) > CityMapScript.twilight_alpha(1140)
		and CityMapScript.twilight_alpha(1140) > CityMapScript.twilight_alpha(1160)
		and CityMapScript.twilight_alpha(1440) == 0.0, "Tramonto dorato, distinto dalla notte blu")
	var early := CityMapScript.light_delay(0)
	var late := CityMapScript.light_delay(8)
	_check(early < late and early >= -28 and late <= 28
		and CityMapScript.window_light(1190 - early, true) > CityMapScript.window_light(1190 - late, true),
		"Accensione scaglionata a parità d'orario")
	var flags := CityMapScript.event_visual_flags([
		{"id": "heatwave"}, {"id": "stadium_concert"}, {"id": "blackout"}, {"id": "boom"},
	])
	_check(flags == (CityMapScript.EventFx.HEAT | CityMapScript.EventFx.CONCERT | CityMapScript.EventFx.BLACKOUT)
		and CityMapScript.event_visual_flags([{"id": "boom"}]) == 0
		and CityMapScript.event_visual_flags([]) == 0, "Cache FX: eventi indipendenti, ignora i non visivi")
	var covered := 0
	var umbrella_ok := true
	for i in range(100):
		var seed_value := float(i) / 100.0
		var slot := CityMapScript.citizen_umbrella(seed_value)
		umbrella_ok = umbrella_ok and slot == CityMapScript.citizen_umbrella(seed_value) \
				and slot >= -1 and slot < CityMapScript.UMBRELLA_COLORS.size()
		if slot >= 0:
			covered += 1
	_check(umbrella_ok and covered >= 50 and covered <= 70, "Ombrelli: quota e colore deterministici")
	var neighborhood: Dictionary = CityMapScript.V3_NEIGHBORHOOD_FRAMES
	var city: Dictionary = CityMapScript.V3_BUILDING_FRAMES
	var signatures := {}
	var tints := {}
	var art_ok := true
	for district: Dictionary in MapData.DISTRICTS_V3_NEW:
		var id := String(district["id"])
		var local_atlas := neighborhood.has(id)
		var frame := int(neighborhood.get(id, city.get(id, -1)))
		var signature := frame if local_atlas else 100 + frame
		art_ok = art_ok and local_atlas != city.has(id) and frame >= 0 \
				and frame < (12 if local_atlas else 15) and not signatures.has(signature)
		signatures[signature] = true
		var tint := CityMapScript.v3_building_tint(id)
		art_ok = art_ok and tint != Color.WHITE and tint == CityMapScript.v3_building_tint(id) \
				and absf(tint.r - 1.0) <= 0.05001
		tints[tint] = true
	_check(art_ok and signatures.size() == 24 and tints.size() > 5,
		"V3: 24 sagome distinte negli atlanti e modulazione discreta per lotto")


# --- Scenari ----------------------------------------------------------------

func _test_data_layers() -> void:
	var map = CityMapScript
	_check(map.overlay_tint("", 0.0) == Color.TRANSPARENT, "overlay spento trasparente")
	_check(map.overlay_tint("demand", -1.0) == map.DATA_UNKNOWN
			and map.overlay_tint("demand", 0.0) == map.DATA_BAD
			and map.overlay_tint("demand", 0.5) == map.DATA_ALERT
			and map.overlay_tint("demand", 1.0) == map.DATA_OK, "domanda: quattro stati distinti")
	_check(map.overlay_tint("stock", 2.0) == map.DATA_BAD and map.overlay_tint("stock", 1.0) == map.DATA_ALERT
			and map.overlay_tint("stock", 0.0) == map.DATA_OK, "scorte: gravità dello slot peggiore")
	_check(map.overlay_tint("wear", 29.99) == map.DATA_BAD and map.overlay_tint("wear", 30.0) == map.DATA_ALERT
			and map.overlay_tint("wear", 59.99) == map.DATA_ALERT and map.overlay_tint("wear", 60.0) == map.DATA_OK,
			"usura: soglie 30 e 60")
	_check(map.overlay_tint("rent", 0.0).lerp(map.overlay_tint("rent", 1.0), 0.5)
			.is_equal_approx(map.overlay_tint("rent", 0.5)), "canone: gradiente normalizzato")
	_check(map.prestige_tint(39.99) == map.DATA_BAD and map.prestige_tint(40.0) == Color8(255, 215, 120)
			and map.prestige_tint(59.99) == map.prestige_tint(40.0) and map.prestige_tint(60.0) == map.DATA_OK,
			"prestigio: soglie 40 e 60")
	var plot := Rect2(4, 10, 70, 40)
	var bars := MainApp.weekly_bar_rects([0, 0, 4, -2, 0, 0, 0], plot)
	_check(bars.size() == 7 and bars[0].size.y == 0.0 and bars[2].position.y == 10.0
			and bars[2].end.y == 30.0 and bars[3].position.y == 30.0 and bars[3].size.y == 10.0,
			"grafico: scala comune, zero centrale, positivi sopra e negativi sotto")
	_check(MainApp.weekly_bar_rects([0, 0], plot)[1].size.y == 0.0
			and MainApp.weekly_bar_rects([], plot).is_empty(), "grafico: settimana nulla e serie vuota")
	# Issue #64: il chip «Rete» resta «distance» all'indice 5 di DATA_MODES
	# (il nome interno non cambia) e l'anello di copertura all'85% usa la
	# stessa tinta lotti di distance_tint, distinta da 100% e 70%.
	_check(map.DATA_MODES == ["", "demand", "stock", "rent", "wear", "distance"],
			"Rete: DATA_MODES invariato, «distance» all'indice 5 del chip «Rete»")
	_check(map.COVERAGE_RING_85 == map.distance_tint(0.85)
			and map.COVERAGE_RING_85 != map.DATA_OK and map.COVERAGE_RING_85 != map.DATA_ALERT,
			"Rete: l'anello 85% coincide con la tinta lotti e distingue le fasce")


func _test_city_details() -> void:
	print("-- Dettagli città (issue #46) --")
	for wv in [1, 2]:
		var layout := MapData.layout_for_seed(46, wv)
		var p := CityMapScript.street_detail_plan(layout, 46)
		_check(p == CityMapScript.street_detail_plan(layout, 46), "dettagli v%d: piano identico a parità di seme" % wv)
		_check(p["props"] != CityMapScript.street_detail_plan(layout, 47)["props"], "dettagli v%d: cambia l'arredo, a parità di strade" % wv)
		_check(p["traffic"].size() <= 28 and p["wet"].size() <= 24, "dettagli v%d: limiti traffico/pioggia" % wv)
		_check(not p["crossings"].is_empty() and not p["zebras"].is_empty(), "dettagli v%d: incroci e attraversamenti" % wv)
		var valid := true
		var kinds := {}
		for prop: Vector4 in p["props"]:
			var point := Vector2(prop.x, prop.y) / float(MapData.TILE)
			var on_street := false
			for road: Rect2 in layout["roads"]:
				on_street = on_street or road.has_point(point)
			for cross: Rect2 in p["crossings"]:
				valid = valid and not cross.grow(10).has_point(Vector2(prop.x, prop.y))
			var river: Rect2 = layout.get("river", Rect2())
			valid = valid and on_street and not river.has_point(point)
			kinds[int(prop.w)] = true
		_check(valid and kinds.size() == 4, "dettagli v%d: quattro famiglie sul marciapiede, fuori da incroci e acqua" % wv)
		var directions := {}
		var traffic_roads := {}
		var bikes := 0
		for vehicle: Vector4 in p["traffic"]:
			directions[vehicle.y] = true
			traffic_roads[int(vehicle.x)] = true
			if vehicle.w < 0:
				bikes += 1
		_check(directions.size() == 2 and bikes >= 1, "dettagli v%d: traffico bidirezionale e bici" % wv)
		_check(traffic_roads.size() == layout["roads"].size(),
				"dettagli v%d: il limite del traffico non esclude nessuna strada" % wv)
		if wv == 2:
			_check(p["crossings"].has(Rect2(480, 1664, 32, 16))
					and p["crossings"].has(Rect2(1376, 1664, 32, 16)),
					"dettagli v2: i due ponti confluiscono nel viale C con un innesto a T")
	_check(CityMapScript.signal_green(0.0, 0.0) and not CityMapScript.signal_green(4.5, 0.0)
			and CityMapScript.signal_green(10.0, 0.0), "semaforo: verde, finestra rossa, loop")
	var safe := true
	for tick in range(100):
		var t := float(tick) / 10.0
		safe = safe and not (CityMapScript.signal_green(t, 1.25) and CityMapScript.signal_green(t, 6.25))
	_check(safe, "semaforo: le teste ortogonali non sono entrambe verdi")
	var colors := {}
	for i in range(5):
		colors[CityMapScript.street_vehicle_color(i)] = true
	_check(colors.size() == 5 and CityMapScript.street_vehicle_color(5) == CityMapScript.street_vehicle_color(0),
			"traffico: cinque colori e indice ciclico")
	_check(CityMapScript.hq_van_count(0, 3) == 0 and CityMapScript.hq_van_count(2, 3) == 2
			and CityMapScript.hq_van_count(4, 3) == 3 and CityMapScript.hq_van_count(-1, 3) == 0
			and CityMapScript.hq_van_count(3, 0) == 0, "HQ: numero furgoni limitato ai posti disponibili")
	var atlas_ok := CityMapScript.HQ_ATLAS.get_size() == Vector2(432, 72)
	for level in range(1, 7):
		atlas_ok = atlas_ok and CityMapScript.hq_level_frame(level) == Rect2(72 * (level - 1), 0, 72, 72)
	_check(atlas_ok, "HQ: sei celle 72×72, una per livello")
	var distance_colors := {}
	for efficiency in [-1.0, 0.55, 0.70, 0.85, 1.0]:
		distance_colors[CityMapScript.overlay_tint("distance", efficiency)] = true
	_check(distance_colors.size() == 5 and CityMapScript.distance_tint(0.0) == CityMapScript.DATA_UNKNOWN
		and CityMapScript.distance_tint(1.0) == CityMapScript.DATA_OK
		and CityMapScript.distance_tint(0.55) == CityMapScript.DATA_BAD
		and CityMapScript.distance_tint(0.70) == CityMapScript.DATA_ALERT
		and CityMapScript.overlay_tint("", 1.0) == Color.TRANSPARENT,
		"Distanza: quattro fasce distinte, grigio senza servizio e overlay spento invariato")


func _test_seme_zero_legacy() -> void:
	print("-- Seme 0: layout legacy esatto --")
	var layout := MapData.layout_for_seed(0)
	_check(layout["roads"].size() == MapData.ROADS.size(), "seme 0: stesso numero di strade di ROADS")
	for i in range(MapData.ROADS.size()):
		_check(layout["roads"][i] == MapData.ROADS[i], "seme 0: strada %d identica a ROADS[%d]" % [i, i])
	_check(layout["districts"].size() == MapData.DISTRICTS.size(), "seme 0: stesso numero di quartieri di DISTRICTS")
	for i in range(MapData.DISTRICTS.size()):
		var d: Dictionary = layout["districts"][i]
		var ref: Dictionary = MapData.DISTRICTS[i]
		var id := String(ref["id"])
		_check(String(d["id"]) == id, "seme 0: quartiere %d ha id '%s'" % [i, id])
		_check(String(d["name"]) == String(ref["name"]), "seme 0: '%s' ha il nome fisso" % id)
		_check(d["rect"] == ref["rect"], "seme 0: '%s' ha il rect legacy" % id)
		_check(d["color"] == ref["color"], "seme 0: '%s' ha il colore legacy" % id)
	_check(MapData.validate_layout(layout), "seme 0: layout legacy valido per layout_errors")
	# legacy_layout() e layout_for_seed(0) coincidono.
	var legacy := MapData.legacy_layout()
	_check(_signature(layout) == _signature(legacy), "seme 0: identico a legacy_layout()")


func _test_determinismo() -> void:
	print("-- Determinismo: stesso seme => stesso layout --")
	for s in [1, 5, 6, 42, 777, 123456, 2000000000]:
		var a := MapData.layout_for_seed(s)
		var b := MapData.layout_for_seed(s)
		_check(_signature(a) == _signature(b), "seme %d: due generazioni consecutive identiche" % s)
	# Semi diversi => layout diversi (il seme guida davvero la generazione).
	_check(_signature(MapData.layout_for_seed(1)) != _signature(MapData.layout_for_seed(2)),
			"semi 1 e 2: layout diversi")


func _test_validita_50_semi() -> void:
	print("-- Validità su 50 semi --")
	var semi := _semi_di_test()
	_check(semi.size() == 50, "campione: 50 semi")
	var invalid := 0
	for s in semi:
		var layout := MapData.layout_for_seed(s)
		var problems: Array = _direct_invariant_violations(layout)
		var errors: Array = MapData.layout_errors(layout)
		if not problems.is_empty() or not errors.is_empty():
			invalid += 1
			if invalid <= 5:
				for p in problems:
					print("  FAIL  seme %d (diretto): %s" % [s, String(p)])
				for e in errors:
					print("  FAIL  seme %d (validatore): %s" % [s, String(e)])
	_failures += invalid
	_check(invalid == 0, "50 semi: tutti i layout rispettano gli invarianti (%d non validi)" % invalid)


func _test_varieta() -> void:
	print("-- Varietà: layout distinti su 50 semi --")
	var semi := _semi_di_test()
	var seen := {}
	var networks := {}
	for s in semi:
		var layout := MapData.layout_for_seed(s)
		seen[_signature(layout)] = true
		var n_av: int = layout["roads"].size() - 1
		networks[n_av] = true
	_check(seen.size() >= 30, "almeno 30 layout distinti su 50 semi (trovati %d)" % seen.size())
	_check(networks.has(1) and networks.has(2) and networks.has(3),
			"tutte e tre le reti (1–3 avenues) compaiono nel campione")


func _test_validatore_negativo() -> void:
	print("-- Validatore: layout manomatti segnalati --")
	# Layout senza chiavi.
	_check(_has_error({}, "manca la chiave 'roads'"), "layout {}: errore 'manca la chiave roads'")
	_check(MapData.layout_errors({"roads": [], "districts": []}).size() >= 2,
			"layout con liste vuote: errori su strade e quartieri")
	# Quartiere che attraversa un'avenue (lotto >= 4 tile: salta il controllo
	# "lotto troppo piccolo" e arriva al controllo di sovrapposizione).
	var l1 := MapData.layout_for_seed(5)
	var av: Rect2 = l1["roads"][1]
	l1["districts"][0]["rect"] = Rect2(av.position.x - 1.0, 5.0, 8.0, 10.0)
	_check(_has_error(l1, "sovrapposto alla strada"), "quartiere che attraversa un'avenue: errore di sovrapposizione strada")
	# Lotto più stretto di 4 tile (rect di un'avenue: 2×40).
	var l1b := MapData.layout_for_seed(5)
	l1b["districts"][0]["rect"] = av
	_check(_has_error(l1b, "lotto troppo piccolo"), "lotto 2×40: errore 'lotto troppo piccolo'")
	# Due quartieri sovrapposti.
	var l2 := MapData.layout_for_seed(5)
	l2["districts"][1]["rect"] = l2["districts"][0]["rect"]
	_check(_has_error(l2, "sovrapposti"), "due quartieri sullo stesso lotto: errore di sovrapposizione")
	# Quartiere fuori dalla griglia.
	var l3 := MapData.layout_for_seed(5)
	l3["districts"][0]["rect"] = Rect2(70, 5, 10, 10)
	_check(_has_error(l3, "fuori dalla griglia"), "quartiere oltre i 64×40: errore 'fuori dalla griglia'")
	# Id sconosciuto e id duplicato.
	var l4 := MapData.layout_for_seed(5)
	l4["districts"][0]["id"] = "zoo"
	_check(_has_error(l4, "id sconosciuto"), "id non previsto: errore 'id sconosciuto'")
	var l5 := MapData.layout_for_seed(5)
	l5["districts"][1]["id"] = String(l5["districts"][0]["id"])
	_check(_has_error(l5, "id duplicato"), "due quartieri con lo stesso id: errore 'id duplicato'")
	# Nome non fisso.
	var l6 := MapData.layout_for_seed(5)
	l6["districts"][0]["name"] = "Zoo"
	_check(_has_error(l6, "nome non fisso"), "nome del quartiere modificato: errore 'nome non fisso'")
	# Strada con larghezza errata.
	var l7 := MapData.layout_for_seed(5)
	l7["roads"][1] = Rect2(l7["roads"][1].position, Vector2(3, MapData.GRID_H))
	_check(_has_error(l7, "larghezza != 2 tile"), "avenue larga 3 tile: errore di larghezza")
	# Quartiere non adiacente a nessuna strada (layout minimale costruita a mano).
	var l8 := {
		"roads": [Rect2(0, 19, MapData.GRID_W, 2)],
		"districts": [
			_mk_district("station", Rect2(1, 1, 11, 18)),
			_mk_district("office", Rect2(13, 1, 11, 18)),
			_mk_district("hospital", Rect2(25, 1, 11, 18)),
			_mk_district("park", Rect2(37, 1, 11, 18)),
			_mk_district("school", Rect2(49, 1, 14, 18)),
			_mk_district("gym", Rect2(1, 30, 19, 8)),
		],
	}
	var e8: Array = MapData.layout_errors(l8)
	_check(e8.size() == 1 and String(e8[0]).contains("non adiacente"),
			"quartiere isolato in basso: unico errore 'non adiacente' (trovati %d: %s)" % [e8.size(), "; ".join(e8)])


func _test_pad_legacy() -> void:
	print("-- Pad: compatibilità legacy e difese --")
	var legacy := MapData.legacy_layout()
	for d in MapData.DISTRICTS:
		_check(MapData.pad_for(d) == MapData.pad_for_in(legacy, d),
				"pad_for == pad_for_in(legacy) per '%s'" % String(d["id"]))
	_check(MapData.pad_for_in(legacy, {}) == Rect2(), "pad_for_in con quartiere vuoto: Rect2 vuoto")
	# Su ogni layout generato il pad è 3×2, dentro il lotto e dentro la griglia.
	var ok := true
	for s in _semi_di_test():
		var layout := MapData.layout_for_seed(s)
		for d in layout["districts"]:
			var pad: Rect2 = MapData.pad_for_in(layout, d)
			var lot: Rect2 = d["rect"]
			if pad.size != Vector2(3, 2) \
					or pad.position.x < lot.position.x or pad.position.y < lot.position.y \
					or pad.end.x > lot.end.x or pad.end.y > lot.end.y \
					or pad.position.x < 0 or pad.position.y < 0 \
					or pad.end.x > MapData.GRID_W or pad.end.y > MapData.GRID_H:
				ok = false
	_check(ok, "50 semi: pad 3×2 sempre dentro il lotto e dentro la griglia")


# --- Città espansa (world_version 2) --------------------------------------------

func _test_v2_api() -> void:
	print("-- v2: API unificata generate_layout / layout_for_seed --")
	# Default world_version = 1: i chiamanti esistenti non cambiano comportamento.
	_check(_signature(MapData.layout_for_seed(0)) == _signature(MapData.generate_layout(0)),
			"generate_layout(0) == layout_for_seed(0) (default v1)")
	_check(_signature(MapData.generate_layout(0, 1)) == _signature(MapData.legacy_layout()),
			"generate_layout(0, 1) == legacy_layout()")
	_check(int(MapData.layout_for_seed(0)["world_version"]) == 1, "layout v1: world_version == 1")
	# v2 esplicito: diverso dal legacy, world_version == 2.
	var v2 := MapData.layout_for_seed(0, 2)
	_check(int(v2["world_version"]) == 2, "layout v2: world_version == 2")
	_check(_signature(v2) != _signature(MapData.legacy_layout()),
			"layout_for_seed(0, 2) NON coincide con il legacy")
	_check(_signature(MapData.generate_layout(12345, 2)) == _signature(v2),
			"generate_layout(seme, 2) == layout_for_seed(seme, 2): geometria fissa")


func _test_v2_geometria() -> void:
	print("-- v2: geometria fissa 128×152, fiume, ponti, 48 quartieri compatti --")
	var layout := MapData.expanded_layout()
	_check(int(layout["grid_w"]) == 128 and int(layout["grid_h"]) == 152, "griglia 128×152 tile")
	_check(int(layout["world_w"]) == 2048 and int(layout["world_h"]) == 2432, "mondo 2048×2432 px")
	var districts: Array = layout["districts"]
	_check(districts.size() == 48, "48 quartieri (trovati %d)" % districts.size())
	var ids := {}
	for d in districts:
		ids[String(d["id"])] = true
	_check(ids.size() == 48, "48 id unici (trovati %d)" % ids.size())
	# Gli id combaciano con l'economia (LOCATIONS + EXPANDED_LOCATIONS).
	var eco_ids := {}
	for loc in GameData.LOCATIONS:
		eco_ids[String(loc["id"])] = true
	for loc in GameData.EXPANDED_LOCATIONS:
		eco_ids[String(loc["id"])] = true
	_check(eco_ids.size() == 48, "l'economia espone 48 locazioni (trovate %d)" % eco_ids.size())
	var mismatch := 0
	for id in ids:
		if not eco_ids.has(id):
			mismatch += 1
	_check(mismatch == 0, "tutti gli id dei quartieri esistono in GameData (%d sconosciuti)" % mismatch)
	# Nomi e colori identici al catalogo DISTRICTS_V2 (per la v2 la fonte è
	# DISTRICTS_V2 con la palette flat moderno evoluta; i 6 id legacy in v1
	# mantengono i colori storici di DISTRICTS via district_by_id).
	for d in districts:
		var id := String(d["id"])
		var ref := MapData._district_v2_ref(id)
		var contract := GameData.location_def(id)
		_check(d["name"] == ref.get("name") and d["name"] == contract.get("name"),
				"'%s': nome == DISTRICTS_V2 e GameData" % id)
		_check(d["color"] == ref.get("color"), "'%s': colore == DISTRICTS_V2" % id)
		var count := int(contract.get("max_machines", 0))
		_check(count >= 2 and MapData.max_slots_for_in(layout, d) >= count
				and MapData.pads_for_in(layout, d, count).size() == count,
				"'%s': %d pad fisici disponibili come da contratto" % [id, count])
	# I sei legacy rispondono alle voci DISTRICTS (percorsi v1 invariati).
	for d in MapData.DISTRICTS:
		var ref := MapData.district_by_id(String(d["id"]))
		_check(ref == d, "district_by_id('%s') restituisce la voce legacy" % String(d["id"]))
	# Quartieri compatti: ogni quartiere è una striscia di 8 tile che tocca un
	# viale assiale (distanza <= 0.001): niente più lastre di pieno blocco.
	var roads: Array = layout["roads"]
	var strip_ok := true
	var touch_artery := true
	for d in districts:
		var lot: Rect2 = d["rect"]
		if int(lot.size.y) != 8:
			strip_ok = false
		var nearest := INF
		for i in range(4):
			nearest = minf(nearest, _rect_dist(lot, roads[i]))
		if nearest > 0.001:
			touch_artery = false
	_check(strip_ok, "48 quartieri: strisce compatte di 8 tile (non lastre)")
	_check(touch_artery, "ogni quartiere tocca un viale assiale (distanza <= 0.001)")
	# Densità v0.9.0: ogni lotto v0.8.0 è stato diviso a metà — metà OVEST
	# (vecchio id), vicolo di 1 tile, metà EST (nuovo id). Le metà condividono
	# fila e altezza striscia; tra le due c'è ESATTAMENTE 1 tile di vicolo.
	var split_pairs := [
		["park", "market"], ["station", "clinic"], ["office", "library"],
		["hospital", "museum"], ["school", "sports_center"], ["gym", "bakery"],
		["supermarket", "cinema"], ["stadium", "workshop"],
		["university", "swimming_pool"], ["factory", "post_office"],
		["mall", "hotel"], ["bus_terminal", "coworking"],
	]
	var lots_by_id := {}
	for d in districts:
		lots_by_id[String(d["id"])] = d["rect"]
	var alleys_ok := true
	for pair in split_pairs:
		var wid := String(pair[0])
		var eid := String(pair[1])
		if not lots_by_id.has(wid) or not lots_by_id.has(eid):
			alleys_ok = false
			continue
		var west: Rect2 = lots_by_id[wid]
		var east: Rect2 = lots_by_id[eid]
		if east.position.x - west.end.x != 1.0 \
				or east.position.y != west.position.y \
				or east.size.y != west.size.y \
				or int(west.size.y) != 8:
			alleys_ok = false
	_check(alleys_ok, "12 divisioni v0.8.0: vicolo di 1 tile tra metà ovest ed est (stessa fila/altezza)")
	# Fiume: a tutta larghezza, 8 tile (issue #26: righe 48..55).
	var river: Rect2 = layout["river"]
	_check(river == MapData.RIVER_V2 and int(river.size.x) == 128 and int(river.size.y) == 8,
			"fiume Rect2(0,48,128,8)")
	# Ponti: esattamente 2, verticali, si fermano a y 104.
	var bridges: Array = layout["bridges"]
	_check(bridges.size() == 2, "esattamente 2 ponti (trovati %d)" % bridges.size())
	for b in bridges:
		var bridge: Rect2 = b
		_check(int(bridge.size.x) == 2 and int(bridge.size.y) == 104,
				"ponte largo 2 tile fino a y 104: %s" % str(bridge))
		_check(_strict_overlap(bridge, river), "ponte %s attraversa il fiume" % str(bridge))
	# Strade locali (indici 4..9) mai sul fiume.
	_check(roads.size() == 12, "12 strade (4 viali + 6 locali + 2 ponti)")
	var locals_on_river := 0
	for i in range(4, 10):
		if _strict_overlap(roads[i], river):
			locals_on_river += 1
	_check(locals_on_river == 0, "nessuna strada locale attraversa il fiume")
	# Viali esatti, in testa all'elenco per il pareggio nella scelta del pad.
	for i in range(4):
		var y: int = [30, 72, 104, 122][i]
		_check(roads[i] == Rect2(0, y, 128, 2), "roads[%d]: viale a tutta larghezza, y %d" % [i, y])
	# Blocchi urbani interni: 24 originali più 12 nell'espansione.
	var blocks: Array = layout["blocks"]
	_check(blocks.size() == 45, "45 blocchi urbani (trovati %d)" % blocks.size())
	var blk_ok := true
	for blk in blocks:
		var br: Rect2 = blk
		if not Rect2(0, 0, 128, 152).encloses(br) or not br.has_area():
			blk_ok = false
		for d in districts:
			if _strict_overlap(br, d["rect"]):
				blk_ok = false
		for r in roads:
			if _strict_overlap(br, r):
				blk_ok = false
		if _strict_overlap(br, river):
			blk_ok = false
	_check(blk_ok, "blocchi urbani senza sovrapposizioni")
	# Lotti sede: otto lotti edificabili, id/nomi fissi e combacianti con
	# GameData.HQ_SITES (la bilancia economica), rect esatti di HQ_SITES_V2.
	var hq_sites: Array = layout.get("hq_sites", [])
	_check(hq_sites.size() == 8, "8 lotti sede (trovati %d)" % hq_sites.size())
	_check(hq_sites.size() == GameData.HQ_SITES.size(),
			"lotti sede allineati a GameData.HQ_SITES (%d vs %d)" % [hq_sites.size(), GameData.HQ_SITES.size()])
	var hq_ids := {}
	var hq_names_ok := true
	var hq_rects_ok := true
	var hq_geom_ok := true
	var hq_adjacent_ok := true
	for site in hq_sites:
		var sid := String(site["id"])
		if hq_ids.has(sid):
			hq_geom_ok = false
		hq_ids[sid] = true
		if not GameData.HQ_SITES.has(sid) or String(GameData.HQ_SITES[sid]["name"]) != String(site["name"]):
			hq_names_ok = false
		var ref := MapData._hq_site_ref(sid)
		if ref.is_empty() or site["rect"] != ref["rect"]:
			hq_rects_ok = false
		var lot: Rect2 = site["rect"]
		for d in districts:
			if _strict_overlap(lot, d["rect"]):
				hq_geom_ok = false
		for r in roads:
			if _strict_overlap(lot, r):
				hq_geom_ok = false
		if _strict_overlap(lot, river):
			hq_geom_ok = false
		for blk in blocks:
			if _strict_overlap(lot, blk):
				hq_geom_ok = false
		var nearest := INF
		for r in roads:
			nearest = minf(nearest, _rect_dist(lot, r))
		if nearest > 2.0:
			hq_adjacent_ok = false
	_check(hq_ids.size() == 8, "8 id lotto sede unici (trovati %d)" % hq_ids.size())
	_check(hq_names_ok, "nomi dei lotti == GameData.HQ_SITES")
	_check(hq_rects_ok, "rect dei lotti == HQ_SITES_V2")
	_check(hq_geom_ok, "lotti sede senza sovrapposizioni (quartieri/strade/fiume/blocchi)")
	_check(hq_adjacent_ok, "ogni lotto sede adiacente a una strada")
	# Validatore: il layout espanso è valido.
	_check(MapData.layout_errors(layout).is_empty(),
			"expanded_layout(): layout_errors vuoto (trovati: %s)" % "; ".join(MapData.layout_errors(layout)))


func _test_v2_determinismo() -> void:
	print("-- v2: geometria fissa, indipendente dal seme --")
	var sig0 := _signature(MapData.layout_for_seed(0, 2))
	var same := true
	for s in _semi_di_test():
		if _signature(MapData.layout_for_seed(s, 2)) != sig0:
			same = false
			break
	_check(same, "50 semi: layout v2 identici (geometria fissa)")
	# Due generazioni consecutive identiche.
	_check(_signature(MapData.layout_for_seed(42, 2)) == _signature(MapData.layout_for_seed(42, 2)),
			"seme 42: due generazioni v2 consecutive identiche")


func _test_v2_validita_50_semi() -> void:
	print("-- v2: validità su 50 semi (controlli diretti) --")
	var layout := MapData.layout_for_seed(7, 2)
	var problems: Array = _direct_invariant_violations_v2(layout)
	var errors: Array = MapData.layout_errors(layout)
	if not problems.is_empty():
		for p in problems:
			print("  FAIL  v2 (diretto): %s" % String(p))
	if not errors.is_empty():
		for e in errors:
			print("  FAIL  v2 (validatore): %s" % String(e))
	_failures += problems.size() + errors.size()
	_check(problems.is_empty() and errors.is_empty(),
			"layout v2: invarianti diretti e validatore coerenti (%d + %d problemi)" \
					% [problems.size(), errors.size()])


func _test_v2_validatore_negativo() -> void:
	print("-- v2: validatore, layout manomatti segnalati --")
	# Quartiere che attraversa un viale.
	var l1 := MapData.expanded_layout()
	l1["districts"][0]["rect"] = Rect2(0, 29, 10, 6)  # sopra il viale nord (y 30..32)
	_check(_has_error(l1, "sovrapposto alla strada"), "v2: quartiere sul viale: errore di sovrapposizione")
	# Id sconosciuto per la città espansa.
	var l2 := MapData.expanded_layout()
	l2["districts"][6]["id"] = "zoo"
	_check(_has_error(l2, "id sconosciuto"), "v2: id 'zoo': errore 'id sconosciuto'")
	# Id duplicato.
	var l3 := MapData.expanded_layout()
	l3["districts"][7]["id"] = String(l3["districts"][6]["id"])
	_check(_has_error(l3, "id duplicato"), "v2: id duplicato segnalato")
	# Nome non fisso.
	var l4 := MapData.expanded_layout()
	l4["districts"][8]["name"] = "Zoo"
	_check(_has_error(l4, "nome non fisso"), "v2: nome del quartiere modificato: errore 'nome non fisso'")
	# Strada locale che attraversa il fiume.
	var l5 := MapData.expanded_layout()
	l5["roads"][4] = Rect2(14, 30, 2, 40)
	_check(_has_error(l5, "strada locale attesa su una sponda"),
			"v2: strada locale sul fiume: errore di sponda")
	# Fiume mancante.
	var l6 := MapData.expanded_layout()
	l6.erase("river")
	_check(_has_error(l6, "manca la chiave 'river'"), "v2: senza fiume: errore 'manca la chiave river'")
	# Ponti: uno solo.
	var l7 := MapData.expanded_layout()
	l7["bridges"] = [l7["bridges"][0]]
	_check(_has_error(l7, "bridges"), "v2: un solo ponte: errore sul numero di ponti")
	# Ponte che non attraversa il fiume (alto solo la sponda nord).
	var l8 := MapData.expanded_layout()
	l8["bridges"][0] = Rect2(30, 0, 2, 36)
	_check(_has_error(l8, "fino a y 104"), "v2: ponte alto 36 tile rifiutato")
	# Blocco urbano sovrapposto a un quartiere.
	var l9 := MapData.expanded_layout()
	l9["blocks"][0] = Rect2(10, 30, 10, 10)  # interseca 'station' (16,32,6,8), 'market' (7,32,7,8) e il viale nord
	_check(_has_error(l9, "blocco urbano"), "v2: blocco su quartiere: errore di sovrapposizione")
	# Griglia sbagliata.
	var l10 := MapData.expanded_layout()
	l10["grid_w"] = 64
	_check(_has_error(l10, "griglia attesa"), "v2: grid_w 64: errore 'griglia attesa'")
	# Due quartieri sovrapposti.
	var l11 := MapData.expanded_layout()
	l11["districts"][1]["rect"] = l11["districts"][0]["rect"]
	_check(_has_error(l11, "sovrapposti"), "v2: due quartieri sullo stesso lotto: errore di sovrapposizione")
	# Chiave hq_sites mancante.
	var l12 := MapData.expanded_layout()
	l12.erase("hq_sites")
	_check(_has_error(l12, "manca la chiave 'hq_sites'"), "v2: senza hq_sites: errore 'manca la chiave hq_sites'")
	# Numero sbagliato di lotti sede.
	var l13 := MapData.expanded_layout()
	l13["hq_sites"] = [l13["hq_sites"][0], l13["hq_sites"][1]]
	_check(_has_error(l13, "attesi 8, trovati 2"), "v2: 2 lotti sede: errore sul numero")
	# Id sconosciuto.
	var l14 := MapData.expanded_layout()
	l14["hq_sites"][0]["id"] = "hq_zoo"
	_check(_has_error(l14, "id sconosciuto"), "v2: id lotto sede sconosciuto: errore 'id sconosciuto'")
	# Id duplicato.
	var l15 := MapData.expanded_layout()
	l15["hq_sites"][1]["id"] = String(l15["hq_sites"][0]["id"])
	_check(_has_error(l15, "id duplicato"), "v2: id lotto sede duplicato: errore 'id duplicato'")
	# Nome non fisso.
	var l16 := MapData.expanded_layout()
	l16["hq_sites"][0]["name"] = "Zoo"
	_check(_has_error(l16, "nome non fisso"), "v2: nome del lotto sede modificato: errore 'nome non fisso'")
	# Sovrapposizione con un quartiere (si sposta sopra la striscia nord).
	var l17 := MapData.expanded_layout()
	l17["hq_sites"][0]["rect"] = l17["districts"][2]["rect"]
	_check(_has_error(l17, "sovrapposto al quartiere"), "v2: lotto sede su quartiere: errore di sovrapposizione")
	# Sovrapposizione con una strada.
	var l18 := MapData.expanded_layout()
	l18["hq_sites"][0]["rect"] = Rect2(58, 41, 4, 6)  # tocca la strada locale x=58..60
	_check(_has_error(l18, "sovrapposto alla strada"), "v2: lotto sede su strada: errore di sovrapposizione")
	# Lotto non adiacente a nessuna strada (in mezzo alla fascia nord, lontano
	# da strade locali, ponti e viale: distanza 4 tile dal ponte ovest).
	var l19 := MapData.expanded_layout()
	l19["hq_sites"][0]["rect"] = Rect2(36, 6, 12, 8)
	_check(_has_error(l19, "non adiacente a una strada"), "v2: lotto sede isolato: errore 'non adiacente'")
	# Due lotti sede sovrapposti fra loro.
	var l20 := MapData.expanded_layout()
	l20["hq_sites"][1]["rect"] = l20["hq_sites"][0]["rect"]
	_check(_has_error(l20, "sovrapposti"), "v2: due lotti sede sovrapposti: errore di sovrapposizione")
	var l21 := MapData.expanded_layout()
	l21["roads"][2] = Rect2(0, 103, 128, 2)
	_check(_has_error(l21, "viale assiale atteso"), "v2: viale C spostato rifiutato")
	var l22 := MapData.expanded_layout()
	l22["districts"][26]["rect"] = Rect2(16, 106, 6, 8)
	_check(_has_error(l22, "slot fisici insufficienti"), "v2: lotto della Pizzeria ristretto a due pad rifiutato")
	var l23 := MapData.expanded_layout()
	l23["blocks"].pop_back()
	_check(_has_error(l23, "blocchi: attesi 45"), "v2: blocco mancante segnalato")


func _test_v2_zone_blocchi() -> void:
	print("-- v2: zone dei blocchi urbani (block_zone_v2) --")
	var blocks: Array = MapData.BLOCKS_V2
	_check(blocks.size() == 45, "45 blocchi da classificare (trovati %d)" % blocks.size())
	# Chiavi ammesse: esattamente le quattro zone, nessuna altra.
	var zone_keys := {}
	for k in MapData.BLOCK_ZONES_V2:
		zone_keys[String(k)] = true
	_check(zone_keys.size() == 4 and zone_keys.has("residential") \
			and zone_keys.has("commercial") and zone_keys.has("industrial") \
			and zone_keys.has("green"),
			"BLOCK_ZONES_V2 = {residential, commercial, industrial, green}")
	# Ogni blocco riceve una chiave valida.
	var invalid_keys := 0
	for blk in blocks:
		if not zone_keys.has(MapData.block_zone_v2(blk)):
			invalid_keys += 1
	_check(invalid_keys == 0, "ogni blocco riceve una chiave valida (%d non valide)" % invalid_keys)
	# Assegnazione attesa, blocco per blocco (gruppi posizionali fissi).
	var expected_zones := ["residential", "residential", "commercial", "commercial", "commercial", "commercial", "commercial", "commercial",
			"residential", "green", "commercial", "commercial", "commercial", "commercial",
			"residential", "green", "commercial", "industrial", "industrial", "industrial",
			"residential", "residential", "green", "industrial", "industrial", "industrial", "industrial", "industrial",
			"residential", "residential", "green", "green", "commercial", "industrial", "industrial", "industrial", "industrial",
			"residential", "residential", "green", "commercial", "commercial", "commercial", "industrial", "industrial"]
	_check(expected_zones.size() == blocks.size(), "tabella zone: 45 voci")
	var mismatch := 0
	for i in range(blocks.size()):
		var blk: Rect2 = blocks[i]
		var got := MapData.block_zone_v2(blk)
		if got != expected_zones[i]:
			mismatch += 1
			if mismatch <= 5:
				print("  FAIL  blocco %d %s: attesa '%s', ottenuta '%s'" \
						% [i, str(blk), expected_zones[i], got])
	_check(mismatch == 0, "assegnazione posizionale attesa per tutti i 45 blocchi (%d differenze)" % mismatch)
	# Conteggi e presenza di tutte le zone.
	var counts := {}
	for blk in blocks:
		var z := MapData.block_zone_v2(blk)
		counts[z] = int(counts.get(z, 0)) + 1
	var n_res := int(counts.get("residential", 0))
	var n_com := int(counts.get("commercial", 0))
	var n_ind := int(counts.get("industrial", 0))
	var n_green := int(counts.get("green", 0))
	_check(n_res >= 4, "residenziale ≥ 4 blocchi (trovati %d)" % n_res)
	_check(n_com >= 4, "commerciale ≥ 4 blocchi (trovati %d)" % n_com)
	_check(n_ind >= 4, "industriale ≥ 4 blocchi (trovati %d)" % n_ind)
	_check(n_green >= 1 and n_green <= 6, "verde cuscinetto presente ma contenuto (trovati %d)" % n_green)
	_check(n_res + n_com + n_ind + n_green == blocks.size(), "conteggi: somma == 45 blocchi")
	# Geografia attesa dei gruppi.
	var factory := Rect2()
	for d in MapData.DISTRICTS_V2:
		if String(d["id"]) == "factory":
			factory = d["rect"]
	var res_west_ok := true
	var res_north := 0
	var ind_south_ok := true
	var ind_se := 0
	var ind_factory_ok := false
	var com_bands := {}
	for blk in blocks:
		var br: Rect2 = blk
		var c := br.get_center()
		var z := MapData.block_zone_v2(br)
		if z == "residential":
			if c.x >= 30.0:
				res_west_ok = false
			if c.y < 23.0:
				res_north += 1
		elif z == "industrial":
			if c.y <= MapData.RIVER_V2.end.y:
				ind_south_ok = false
			if c.x >= 88.0:
				ind_se += 1
			if _rect_dist(br, factory) <= MapData.ADJACENT_MAX:
				ind_factory_ok = true
		elif z == "commercial":
			# Quote della mappa 128×104 (issue #26): fasce a center y 15/44/60/89.
			if c.y < 30.0:
				com_bands["nord"] = true
			elif c.y < 52.0:
				com_bands["media"] = true
			else:
				com_bands["sponda"] = true
	_check(res_west_ok, "residenziale: tutti i blocchi nella colonna ovest (centro x < 30)")
	_check(res_north >= 2, "residenziale: presenza a nord-ovest (%d blocchi a nord)" % res_north)
	_check(ind_south_ok, "industriale: tutti i blocchi a sud del fiume")
	_check(ind_se >= 4, "industriale: ≥4 blocchi a sud-est (centro x >= 88, trovati %d)" % ind_se)
	_check(ind_factory_ok, "industriale: almeno un blocco adiacente alla Fabbrica")
	_check(com_bands.has("nord") and com_bands.has("media") and com_bands.has("sponda"),
			"commerciale: presente nelle tre fasce centrali (nord/media/sponda sud)")
	# I verdi sono cuscinetti: ogni striscia confina (oltre una strada/vicolo)
	# con il residenziale e con una zona principale diversa, e non tocca altri
	# verdi al di fuori della stessa striscia (il lotto sud A la ritaglia).
	var south_green := Rect2(38, 114, 20, 8)
	var green_ok := true
	for i in range(blocks.size()):
		var g: Rect2 = blocks[i]
		if MapData.block_zone_v2(g) != "green":
			continue
		var near_res := false
		var near_other := false
		var near_green := false
		for j in range(blocks.size()):
			if i == j:
				continue
			var d := _rect_dist(g, blocks[j])
			var zj := MapData.block_zone_v2(blocks[j])
			if d <= MapData.ADJACENT_MAX + 2.0:
				if zj == "residential":
					near_res = true
				if zj != "green":
					near_other = true
				elif not (south_green.encloses(g) and south_green.encloses(blocks[j])):
					near_green = true
		if not near_res or not near_other or near_green:
			green_ok = false
			print("  FAIL  blocco verde %d %s: vicino res=%s altra zona=%s vicino verde=%s" \
					% [i, str(g), near_res, near_other, near_green])
	_check(green_ok, "verde: ogni striscia separa residenziale da un'altra zona principale e non tocca altri verdi")
	# Determinismo tra semi: stessa geometria v2 => stesse zone per ogni seme
	# (nessuna assegnazione casuale, gruppi fissi).
	var seed_zones_ok := true
	for s in [0, 1, 42, 777, 2000000000]:
		var lay := MapData.layout_for_seed(s, 2)
		var lay_blocks: Array = lay["blocks"]
		if lay_blocks.size() != blocks.size():
			seed_zones_ok = false
			continue
		for i in range(blocks.size()):
			if lay_blocks[i] != blocks[i] \
					or MapData.block_zone_v2(lay_blocks[i]) != MapData.block_zone_v2(blocks[i]):
				seed_zones_ok = false
	_check(seed_zones_ok, "zone identiche per tutti i semi (nessuna assegnazione casuale)")
	# Difensivo: rect arbitrarî/degeneri producono comunque una chiave valida.
	var probes := [Rect2(), Rect2(-10, -10, 4, 4), Rect2(200, 200, 10, 10), Rect2(64, 40, 0, 0)]
	var probes_ok := true
	for p in probes:
		if not zone_keys.has(MapData.block_zone_v2(p)):
			probes_ok = false
	_check(probes_ok, "rect arbitrarî/degeneri: sempre una chiave valida")


# --- World v3 (issue #62, geometria + dati core) -------------------------------

# Tabella LOCALE delle 24 nuove locazioni v3: nome italiano e max_machines
# attesi (docs/analisi_mappa_v3.md). Le definizioni economiche sono arrivate
# in fase core (GameData.V3_LOCATIONS): qui l'allineamento tra geometria
# (MapData.DISTRICTS_V3_NEW), dati (GameData) e questa tabella.
const _V3_NEW_EXPECTED := {
	"airport":          {"name": "Aeroporto",           "max": 4},
	"high_school":      {"name": "Liceo",               "max": 2},
	"dental_clinic":    {"name": "Studio dentistico",   "max": 2},
	"media_library":    {"name": "Mediateca",           "max": 2},
	"electronics":      {"name": "Negozio elettronica", "max": 2},
	"bookstore":        {"name": "Libreria",            "max": 2},
	"community_center": {"name": "Centro civico",       "max": 3},
	"veterinary":       {"name": "Clinica veterinaria", "max": 2},
	"aquarium":         {"name": "Acquario",            "max": 3},
	"science_museum":   {"name": "Museo della scienza", "max": 3},
	"food_hall":        {"name": "Mercato coperto",     "max": 3},
	"bowling":          {"name": "Bowling",             "max": 2},
	"arcade":           {"name": "Sala giochi",         "max": 2},
	"live_club":        {"name": "Live club",           "max": 2},
	"skate_park":       {"name": "Skate park",          "max": 2},
	"hostel":           {"name": "Ostello",             "max": 3},
	"business_park":    {"name": "Parco aziendale",     "max": 4},
	"logistics_hub":    {"name": "Centro logistico",    "max": 3},
	"data_center":      {"name": "Data center",         "max": 2},
	"solar_farm":       {"name": "Parco solare",        "max": 2},
	"print_shop":       {"name": "Tipografia",          "max": 2},
	"kindergarten":     {"name": "Asilo",               "max": 2},
	"water_park":       {"name": "Parco acquatico",     "max": 3},
	"marina":           {"name": "Marina",              "max": 3},
}

# L'arteria della fascia di un lotto nuovo: strisce E y 152, F y 184, G y 212.
func _v3_band_artery(lot: Rect2) -> Rect2:
	if lot.position.y == 152.0:
		return MapData.ARTERY_E_V3
	if lot.position.y == 184.0:
		return MapData.ARTERY_F_V3
	return MapData.ARTERY_G_V3


func _test_v3_geometria() -> void:
	print("-- v3: geometria fissa 192×232, 72 quartieri, 3 ponti, 78 blocchi, 12 lotti sede --")
	var layout := MapData.expanded_v3_layout()
	_check(int(layout["grid_w"]) == 192 and int(layout["grid_h"]) == 232, "griglia 192×232 tile")
	_check(int(layout["world_w"]) == 3072 and int(layout["world_h"]) == 3712, "mondo 3072×3712 px")
	_check(int(layout["world_version"]) == 3, "layout v3: world_version == 3")
	# Determinismo: geometria fissa come v2, indipendente dal seme.
	var sig := _signature(layout)
	_check(_signature(MapData.layout_for_seed(5, 3)) == sig, "layout_for_seed(5, 3) == expanded_v3_layout()")
	_check(_signature(MapData.layout_for_seed(9, 3)) == sig, "layout_for_seed(9, 3) == expanded_v3_layout()")
	var same := true
	for s in _semi_di_test():
		if _signature(MapData.layout_for_seed(s, 3)) != sig:
			same = false
			break
	_check(same, "50 semi: layout v3 identici (geometria fissa)")
	_check(_signature(MapData.generate_layout(12345, 3)) == sig,
			"generate_layout(seme, 3) == layout_for_seed(seme, 3): geometria fissa")
	# v3 non coincide con v2 né con il legacy.
	_check(sig != _signature(MapData.expanded_layout()), "layout v3 NON coincide con la città v2")
	_check(sig != _signature(MapData.legacy_layout()), "layout v3 NON coincide con il legacy")

	# --- Quartieri: 72 (48 v2 traslati + 24 nuovi), id unici ---
	var districts: Array = layout["districts"]
	_check(districts.size() == 72, "72 quartieri (trovati %d)" % districts.size())
	var ids := {}
	for d in districts:
		ids[String(d["id"])] = true
	_check(ids.size() == 72, "72 id unici (trovati %d)" % ids.size())
	var lots_by_id := {}
	for d in districts:
		lots_by_id[String(d["id"])] = d["rect"]
	# I 48 quartieri v2 sono traslati di +V3_OX in x, con nome/colore fissi.
	var shifted_ok := true
	for src in MapData.DISTRICTS_V2:
		var sid := String(src["id"])
		var got: Rect2 = lots_by_id.get(sid, Rect2())
		var want: Rect2 = src["rect"]
		want.position.x += MapData.V3_OX
		if got != want:
			shifted_ok = false
			print("  FAIL  quartiere v2 '%s': rect atteso %s, ottenuto %s" % [sid, str(want), str(got)])
	_check(shifted_ok, "i 48 quartieri v2 sono traslati di +32 in x (rect esatti)")
	# Le 24 nuove locazioni: rect del catalogo, nome italiano della tabella
	# locale, striscia di 8 tile che tocca l'arteria della propria fascia e
	# capacità fisica da contratto (max della tabella).
	var new_names_ok := true
	var new_rects_ok := true
	var new_bands_ok := true
	var new_capacity_ok := true
	for id in _V3_NEW_EXPECTED:
		var exp: Dictionary = _V3_NEW_EXPECTED[id]
		var ref := MapData._district_v3_ref(id)
		if not lots_by_id.has(id):
			new_rects_ok = false
			continue
		var lot: Rect2 = lots_by_id[id]
		var d_entry: Dictionary = {}
		for d in districts:
			if String(d["id"]) == id:
				d_entry = d
				break
		if String(d_entry.get("name", "")) != String(exp["name"]) \
				or String(d_entry.get("name", "")) != String(ref.get("name", "")):
			new_names_ok = false
		if lot != ref["rect"] or int(lot.size.y) != 8:
			new_rects_ok = false
		if _rect_dist(lot, _v3_band_artery(lot)) > 0.001:
			new_bands_ok = false
		var max_slots := MapData.max_slots_for_in(layout, d_entry)
		var pads: Array = MapData.pads_for_in(layout, d_entry, int(exp["max"]))
		if max_slots < int(exp["max"]) or pads.size() != int(exp["max"]):
			new_capacity_ok = false
			print("  FAIL  '%s': slot fisici %d, pad richieste %d (attese %d)" \
					% [id, max_slots, pads.size(), int(exp["max"])])
	_check(new_names_ok, "le 24 nuove locazioni: nomi italiani della tabella v3")
	_check(new_rects_ok, "le 24 nuove locazioni: rect del catalogo DISTRICTS_V3_NEW, strisce di 8 tile")
	_check(new_bands_ok, "le 24 nuove locazioni: ogni striscia tocca l'arteria della propria fascia")
	_check(new_capacity_ok, "le 24 nuove locazioni: capacità fisica >= max della tabella v3")
	# Fase core: le 24 nuove locazioni ESISTONO in GameData e combaciano con
	# la geometria (id/nomi di DISTRICTS_V3_NEW) e con la tabella locale.
	var defs_ok := true
	var align_ok := true
	for id in _V3_NEW_EXPECTED:
		var def := GameData.location_def(id)
		var exp: Dictionary = _V3_NEW_EXPECTED[id]
		if def.is_empty() or String(def.get("name", "")) != String(exp["name"]) \
				or int(def.get("max_machines", -1)) != int(exp["max"]):
			defs_ok = false
			print("  FAIL  GameData.location_def('%s'): definizione inattesa %s" % [id, str(def)])
		var ref := MapData._district_v3_ref(id)
		if ref.is_empty() or String(ref.get("name", "")) != String(def.get("name", "")):
			align_ok = false
	_check(defs_ok, "fase core: GameData.location_def definisce le 24 nuove locazioni (nome + max_machines)")
	_check(align_ok, "fase core: id/nomi delle 24 nuove locazioni combaciano con MapData.DISTRICTS_V3_NEW")
	var v3_defs: Array = GameData.V3_LOCATIONS
	_check(v3_defs.size() == MapData.DISTRICTS_V3_NEW.size() and v3_defs.size() == 24,
			"V3_LOCATIONS ha 24 voci come DISTRICTS_V3_NEW (trovate %d)" % v3_defs.size())
	var cat_ok := true
	for def in v3_defs:
		if MapData._district_v3_ref(String(def["id"])).is_empty():
			cat_ok = false
	_check(cat_ok, "ogni id di GameData.V3_LOCATIONS esiste in MapData.DISTRICTS_V3_NEW")

	# --- Strade: 16 nell'ordine esatto (7 arterie + 6 locali + 3 ponti) ---
	var roads: Array = layout["roads"]
	_check(roads.size() == 16, "16 strade (7 arterie + 6 locali + 3 ponti; trovati %d)" % roads.size())
	var roads_ok := true
	var artery_ys := [30, 72, 104, 122, 150, 182, 210]
	for i in range(7):
		if roads[i] != Rect2(0, artery_ys[i], 192, 2):
			roads_ok = false
	var north_locals := [Rect2(46, 0, 2, 48), Rect2(90, 0, 2, 48), Rect2(138, 0, 2, 48)]
	var south_locals := [Rect2(46, 56, 2, 176), Rect2(90, 56, 2, 176), Rect2(138, 56, 2, 176)]
	for i in range(3):
		if roads[7 + i] != north_locals[i] or roads[10 + i] != south_locals[i]:
			roads_ok = false
	var bridge_axes := [Rect2(62, 0, 2, 104), Rect2(118, 0, 2, 104), Rect2(172, 0, 2, 104)]
	for i in range(3):
		if roads[13 + i] != bridge_axes[i]:
			roads_ok = false
	_check(roads_ok, "rete v3 nell'ordine esatto: arterie N/S/C/D/E/F/G a tutta larghezza, locali nord y 0..48 e sud y 56..232, ponti fino a y 104")
	# Fiume: a tutta larghezza, 8 tile (issue #62: righe 48..55).
	var river: Rect2 = layout["river"]
	_check(river == MapData.RIVER_V3 and int(river.size.x) == 192 and int(river.size.y) == 8,
			"fiume Rect2(0,48,192,8)")
	# Ponti: esattamente 3, verticali, si fermano a y 104 e attraversano il fiume.
	var bridges: Array = layout["bridges"]
	_check(bridges.size() == 3, "esattamente 3 ponti (trovati %d)" % bridges.size())
	var bridges_ok := true
	for b in bridges:
		var bridge: Rect2 = b
		if int(bridge.size.x) != 2 or int(bridge.size.y) != 104 \
				or bridge.position.y != 0.0 or bridge.end.y != 104.0 \
				or not _strict_overlap(bridge, river):
			bridges_ok = false
	_check(bridges_ok, "i 3 ponti sono larghi 2 tile da y 0 a y 104 e attraversano il fiume")
	# Strade locali (indici 7..12) mai sul fiume.
	var locals_on_river := 0
	for i in range(7, 13):
		if _strict_overlap(roads[i], river):
			locals_on_river += 1
	_check(locals_on_river == 0, "nessuna strada locale attraversa il fiume")

	# --- Blocchi urbani: 78 (45 v2 traslati/ritagliati + 33 nuovi) ---
	var blocks: Array = layout["blocks"]
	_check(blocks.size() == 78, "78 blocchi urbani (trovati %d)" % blocks.size())
	var blk_ok := true
	for blk in blocks:
		var br: Rect2 = blk
		if not Rect2(0, 0, 192, 232).encloses(br) or not br.has_area():
			blk_ok = false
		for d in districts:
			if _strict_overlap(br, d["rect"]):
				blk_ok = false
		for r in roads:
			if _strict_overlap(br, r):
				blk_ok = false
		if _strict_overlap(br, river):
			blk_ok = false
	_check(blk_ok, "blocchi urbani dentro la griglia, senza sovrapposizioni (quartieri/strade/fiume)")
	# I blocchi v2 che arrivavano all'arteria E sono ritagliati a y 150: nessun
	# blocco deve penetrare la fascia E (y 150..152 è l'arteria, 152..160 i lotti).
	var clipped_ok := true
	for blk in blocks:
		var br: Rect2 = blk
		if br.end.y > 150.0 and br.position.y < 150.0:
			clipped_ok = false
	_check(clipped_ok, "nessun blocco varca l'arteria E (ritaglio a y 150 dei blocchi v2 traslati)")

	# --- Lotti sede: 12 (8 v2 traslati + 4 nuovi), id/nomi/rect fissi ---
	var hq_sites: Array = layout.get("hq_sites", [])
	_check(hq_sites.size() == 12, "12 lotti sede (trovati %d)" % hq_sites.size())
	var hq_ids := {}
	var hq_geom_ok := true
	var hq_adjacent_ok := true
	for site in hq_sites:
		var sid := String(site["id"])
		if hq_ids.has(sid):
			hq_geom_ok = false
		hq_ids[sid] = true
		var ref := MapData._hq_site_v3_ref(sid)
		if ref.is_empty() or site["rect"] != ref["rect"] \
				or String(site["name"]) != String(ref["name"]):
			hq_geom_ok = false
		var lot: Rect2 = site["rect"]
		if lot.size != Vector2(10, 6):
			hq_geom_ok = false
		for d in districts:
			if _strict_overlap(lot, d["rect"]):
				hq_geom_ok = false
		for r in roads:
			if _strict_overlap(lot, r):
				hq_geom_ok = false
		if _strict_overlap(lot, river):
			hq_geom_ok = false
		for blk in blocks:
			if _strict_overlap(lot, blk):
				hq_geom_ok = false
		var nearest := INF
		for r in roads:
			nearest = minf(nearest, _rect_dist(lot, r))
		if nearest > 2.0:
			hq_adjacent_ok = false
	_check(hq_ids.size() == 12, "12 id lotto sede unici (trovati %d)" % hq_ids.size())
	_check(hq_ids.has("hq_nord") and hq_ids.has("hq_lungofiume") \
			and hq_ids.has("hq_sud_d") and hq_ids.has("hq_sud_e"),
			"i 4 nuovi lotti sede (hq_nord, hq_lungofiume, hq_sud_d, hq_sud_e) sono presenti")
	_check(hq_geom_ok, "lotti sede: rect/nomi del catalogo v3, senza sovrapposizioni")
	_check(hq_adjacent_ok, "ogni lotto sede è adiacente a una strada")

	# --- Pad: 3×2 dentro il lotto e la griglia, rivolto a un'arteria (0..6) ---
	var pads_ok := true
	for d in districts:
		var pad: Rect2 = MapData.pad_for_in(layout, d)
		var lot: Rect2 = d["rect"]
		if pad.size != Vector2(3, 2) \
				or pad.position.x < lot.position.x or pad.position.y < lot.position.y \
				or pad.end.x > lot.end.x or pad.end.y > lot.end.y \
				or pad.position.x < 0 or pad.position.y < 0 \
				or pad.end.x > MapData.GRID_W3 or pad.end.y > MapData.GRID_H3:
			pads_ok = false
			continue
		var on_artery := false
		for k in range(7):
			if _rect_dist(pad, roads[k]) <= 0.001:
				on_artery = true
		if not on_artery:
			pads_ok = false
		for r in roads:
			if _strict_overlap(pad, r):
				pads_ok = false
	_check(pads_ok, "72 pad 3×2 validi: dentro lotto e griglia, rivolti a un'arteria, mai su una strada")

	# --- Validatore e invarianti diretti ---
	var problems: Array = _direct_invariant_violations_v3(layout)
	var errors: Array = MapData.layout_errors(layout)
	if not problems.is_empty():
		for p in problems:
			print("  FAIL  v3 (diretto): %s" % String(p))
	if not errors.is_empty():
		for e in errors:
			print("  FAIL  v3 (validatore): %s" % String(e))
	_failures += problems.size() + errors.size()
	_check(problems.is_empty() and errors.is_empty(),
			"layout v3: invarianti diretti e validatore coerenti (%d + %d problemi)" \
					% [problems.size(), errors.size()])

	# --- Validatore v3 negativo: layout manomotti segnalati in italiano ---
	# Quartiere che attraversa un viale.
	var n1 := MapData.expanded_v3_layout()
	n1["districts"][0]["rect"] = Rect2(0, 29, 10, 6)  # sopra il viale nord (y 30..32)
	_check(_has_error(n1, "sovrapposto alla strada"), "v3: quartiere sul viale: errore di sovrapposizione")
	# Id sconosciuto per il world v3.
	var n2 := MapData.expanded_v3_layout()
	n2["districts"][50]["id"] = "zoo"
	_check(_has_error(n2, "id sconosciuto"), "v3: id 'zoo': errore 'id sconosciuto'")
	# Id duplicato.
	var n3 := MapData.expanded_v3_layout()
	n3["districts"][49]["id"] = String(n3["districts"][48]["id"])
	_check(_has_error(n3, "id duplicato"), "v3: id duplicato segnalato")
	# Nome non fisso.
	var n4 := MapData.expanded_v3_layout()
	n4["districts"][50]["name"] = "Zoo"
	_check(_has_error(n4, "nome non fisso"), "v3: nome del quartiere modificato: errore 'nome non fisso'")
	# Strada locale spostata (non più l'asse atteso).
	var n5 := MapData.expanded_v3_layout()
	n5["roads"][7] = Rect2(14, 30, 2, 40)
	_check(_has_error(n5, "strada locale attesa"), "v3: strada locale spostata: errore di asse")
	# Fiume mancante.
	var n6 := MapData.expanded_v3_layout()
	n6.erase("river")
	_check(_has_error(n6, "manca la chiave 'river'"), "v3: senza fiume: errore 'manca la chiave river'")
	# Ponti: solo due.
	var n7 := MapData.expanded_v3_layout()
	n7["bridges"] = [n7["bridges"][0], n7["bridges"][1]]
	_check(_has_error(n7, "bridges"), "v3: solo due ponti: errore sul numero di ponti")
	# Ponte con asse diverso da y 0..104.
	var n8 := MapData.expanded_v3_layout()
	n8["bridges"][0] = Rect2(30, 0, 2, 36)
	_check(_has_error(n8, "ponti: attesi tre assi"), "v3: ponte con asse sbagliato rifiutato")
	# Griglia sbagliata.
	var n9 := MapData.expanded_v3_layout()
	n9["grid_w"] = 128
	_check(_has_error(n9, "griglia attesa"), "v3: grid_w 128: errore 'griglia attesa'")
	# Due quartieri sovrapposti.
	var n10 := MapData.expanded_v3_layout()
	n10["districts"][1]["rect"] = n10["districts"][0]["rect"]
	_check(_has_error(n10, "sovrapposti"), "v3: due quartieri sullo stesso lotto: errore di sovrapposizione")
	# Chiave hq_sites mancante.
	var n11 := MapData.expanded_v3_layout()
	n11.erase("hq_sites")
	_check(_has_error(n11, "manca la chiave 'hq_sites'"), "v3: senza hq_sites: errore 'manca la chiave hq_sites'")
	# Numero sbagliato di lotti sede.
	var n12 := MapData.expanded_v3_layout()
	n12["hq_sites"] = [n12["hq_sites"][0], n12["hq_sites"][1]]
	_check(_has_error(n12, "attesi 12, trovati 2"), "v3: 2 lotti sede: errore sul numero")
	# Id lotto sede sconosciuto / duplicato / nome non fisso.
	var n13 := MapData.expanded_v3_layout()
	n13["hq_sites"][0]["id"] = "hq_zoo"
	_check(_has_error(n13, "id sconosciuto"), "v3: id lotto sede sconosciuto: errore 'id sconosciuto'")
	var n14 := MapData.expanded_v3_layout()
	n14["hq_sites"][1]["id"] = String(n14["hq_sites"][0]["id"])
	_check(_has_error(n14, "id duplicato"), "v3: id lotto sede duplicato: errore 'id duplicato'")
	var n15 := MapData.expanded_v3_layout()
	n15["hq_sites"][0]["name"] = "Zoo"
	_check(_has_error(n15, "nome non fisso"), "v3: nome del lotto sede modificato: errore 'nome non fisso'")
	# Lotto sede sovrapposto a un quartiere e a una strada.
	var n16 := MapData.expanded_v3_layout()
	n16["hq_sites"][0]["rect"] = n16["districts"][2]["rect"]
	_check(_has_error(n16, "sovrapposto al quartiere"), "v3: lotto sede su quartiere: errore di sovrapposizione")
	var n17 := MapData.expanded_v3_layout()
	n17["hq_sites"][0]["rect"] = Rect2(44, 41, 4, 6)  # tocca la locale nord x=46..48 (y 0..48)
	_check(_has_error(n17, "sovrapposto alla strada"), "v3: lotto sede su strada: errore di sovrapposizione")
	# Lotto sede isolato (lontano da strade, ponti e arterie).
	var n18 := MapData.expanded_v3_layout()
	n18["hq_sites"][0]["rect"] = Rect2(100, 165, 10, 6)
	_check(_has_error(n18, "non adiacente a una strada"), "v3: lotto sede isolato: errore 'non adiacente'")
	# Due lotti sede sovrapposti fra loro.
	var n19 := MapData.expanded_v3_layout()
	n19["hq_sites"][1]["rect"] = n19["hq_sites"][0]["rect"]
	_check(_has_error(n19, "sovrapposti"), "v3: due lotti sede sovrapposti: errore di sovrapposizione")
	# Blocco mancante.
	var n20 := MapData.expanded_v3_layout()
	n20["blocks"].pop_back()
	_check(_has_error(n20, "blocchi: attesi 78"), "v3: blocco mancante segnalato")
	# Arteria E spostata (non più a tutta larghezza).
	var n21 := MapData.expanded_v3_layout()
	n21["roads"][4] = Rect2(32, 150, 128, 2)
	_check(_has_error(n21, "arteria assiale attesa"), "v3: arteria E spostata rifiutata")


func _test_v3_zone_blocchi() -> void:
	print("-- v3: zone dei blocchi urbani (block_zone_v3) --")
	var blocks: Array = MapData._blocks_v3()
	_check(blocks.size() == 78, "78 blocchi da classificare (trovati %d)" % blocks.size())
	var zone_keys := {}
	for k in MapData.BLOCK_ZONES_V2:
		zone_keys[String(k)] = true
	# Ogni blocco riceve una chiave valida.
	var invalid := 0
	for blk in blocks:
		if not zone_keys.has(MapData.block_zone_v3(blk)):
			invalid += 1
	_check(invalid == 0, "ogni blocco v3 riceve una chiave valida (%d non valide)" % invalid)
	# I 45 blocchi v2 traslati mantengono la zona v2 (coordinate locali).
	var shifted_ok := true
	for i in range(MapData.BLOCKS_V2.size()):
		var dst: Rect2 = blocks[i]
		var local := Rect2(dst.position.x - MapData.V3_OX, dst.position.y,
				dst.size.x, dst.size.y)
		if MapData.block_zone_v3(dst) != MapData.block_zone_v2(local):
			shifted_ok = false
			print("  FAIL  blocco v2 #%d: zona v3 '%s' != zona v2 '%s'" \
					% [i, MapData.block_zone_v3(dst), MapData.block_zone_v2(local)])
	_check(shifted_ok, "i 45 blocchi v2 traslati hanno la stessa zona di block_zone_v2 (coordinate locali)")
	# Geografia dei 33 blocchi nuovi.
	var new_blocks: Array = MapData.BLOCKS_V3_NEW
	var west_ok := true
	var east_ok := true
	var band_e_ok := true
	var band_f_ok := true
	var band_g_ok := true
	for blk in new_blocks:
		var br: Rect2 = blk
		var c := br.get_center()
		var z := MapData.block_zone_v3(br)
		if br.end.y <= 150.0:
			if c.x < 32.0:
				# Margine ovest: residenziale a nord (y < 100), verde a sud.
				if (c.y < 100.0 and z != "residential") or (c.y >= 100.0 and z != "green"):
					west_ok = false
			elif c.x >= 160.0 and z != "commercial":
				east_ok = false
		elif c.y < 190.0:
			# Fascia E (y 160..182): ovest residenziale, centro commerciale, est industriale.
			var want := "residential" if c.x < 46.0 else ("industrial" if c.x >= 140.0 else "commercial")
			if z != want:
				band_e_ok = false
		elif c.y < 214.0:
			# Fascia F (y 192..210): ovest verde, centro commerciale, est industriale.
			var want_f := "green" if c.x < 46.0 else ("industrial" if c.x >= 140.0 else "commercial")
			if z != want_f:
				band_f_ok = false
		else:
			# Fascia G bassa (y >= 220): ovest/centro verde, est industriale.
			if (c.x < 90.0 and z != "green") or (c.x >= 90.0 and z != "industrial"):
				band_g_ok = false
	_check(west_ok, "margine ovest: residenziale a nord, verde cuscinetto a sud")
	_check(east_ok, "margine est: commerciale (lungofiume/sud-est)")
	_check(band_e_ok, "fascia E: residenziale ovest / commerciale centrale / industriale est")
	_check(band_f_ok, "fascia F: verde ovest / commerciale centrale / industriale est")
	_check(band_g_ok, "fascia G: verde ovest-centro / industriale est")
	# Conteggi: tutte e quattro le zone presenti, ≥4 per zona principale.
	var counts := {}
	for blk in blocks:
		var z := MapData.block_zone_v3(blk)
		counts[z] = int(counts.get(z, 0)) + 1
	_check(int(counts.get("residential", 0)) >= 4, "residenziale ≥ 4 blocchi (trovati %d)" % int(counts.get("residential", 0)))
	_check(int(counts.get("commercial", 0)) >= 4, "commerciale ≥ 4 blocchi (trovati %d)" % int(counts.get("commercial", 0)))
	_check(int(counts.get("industrial", 0)) >= 4, "industriale ≥ 4 blocchi (trovati %d)" % int(counts.get("industrial", 0)))
	_check(int(counts.get("green", 0)) >= 2, "verde presente (trovati %d)" % int(counts.get("green", 0)))
	var total := 0
	for z in counts:
		total += int(counts[z])
	_check(total == 78, "conteggi: somma == 78 blocchi")
	# Determinismo: stessa geometria fissa => stesse zone per ogni seme.
	var seed_ok := true
	for s in [0, 1, 42, 777, 2000000000]:
		var lay := MapData.layout_for_seed(s, 3)
		var lay_blocks: Array = lay["blocks"]
		if lay_blocks.size() != blocks.size():
			seed_ok = false
			continue
		for i in range(blocks.size()):
			if lay_blocks[i] != blocks[i] \
					or MapData.block_zone_v3(lay_blocks[i]) != MapData.block_zone_v3(blocks[i]):
				seed_ok = false
	_check(seed_ok, "zone identiche per tutti i semi (nessuna assegnazione casuale)")
	# Difensivo: rect arbitrarî/degeneri producono comunque una chiave valida.
	var probes_ok := true
	for p in [Rect2(), Rect2(-10, -10, 4, 4), Rect2(200, 300, 10, 10), Rect2(64, 40, 0, 0)]:
		if not zone_keys.has(MapData.block_zone_v3(p)):
			probes_ok = false
	_check(probes_ok, "rect arbitrarî/degeneri: sempre una chiave valida")


# Controlli strutturali DIRETTI per il world v3 (indipendenti da
# MapData.layout_errors): gli invarianti del piano urbano v3 verificati a mano.
# Ritorna la lista (vuota se tutto a posto) delle violazioni.
func _direct_invariant_violations_v3(layout: Dictionary) -> Array:
	var out: Array = []
	var roads: Array = layout.get("roads", [])
	var districts: Array = layout.get("districts", [])
	var river: Rect2 = layout.get("river", Rect2())
	var blocks: Array = layout.get("blocks", [])
	# 72 quartieri, id unici del catalogo v3 (48 v2 + 24 nuovi).
	if districts.size() != 72:
		out.append("attesi 72 quartieri, trovati %d" % districts.size())
	var ids := {}
	for d in districts:
		var id := String(d.get("id", ""))
		if MapData._district_v3_ref(id).is_empty():
			out.append("id inatteso '%s'" % id)
		if ids.has(id):
			out.append("id duplicato '%s'" % id)
		ids[id] = true
	# Strade: dentro la griglia, assiali, larghezza 2; locali mai sul fiume.
	var bridges: Array = layout.get("bridges", [])
	for r in roads:
		var rect: Rect2 = r
		if rect.position.x < 0 or rect.position.y < 0 \
				or rect.end.x > MapData.GRID_W3 or rect.end.y > MapData.GRID_H3:
			out.append("strada fuori dalla griglia: %s" % str(rect))
		if int(rect.size.x) != 2 and int(rect.size.y) != 2:
			out.append("strada non larga 2 tile: %s" % str(rect))
		if int(rect.size.x) == 2 and not bridges.has(rect) \
				and _strict_overlap(rect, river):
			out.append("strada verticale sul fiume: %s" % str(rect))
	# Quartieri: dentro la griglia, senza overlap (fra loro, strade, fiume, blocchi),
	# adiacenti a una strada, pad 3×2 valido e rivolto a un'arteria.
	for i in range(districts.size()):
		var lot: Rect2 = districts[i]["rect"]
		var id := String(districts[i]["id"])
		if lot.position.x < 0 or lot.position.y < 0 \
				or lot.end.x > MapData.GRID_W3 or lot.end.y > MapData.GRID_H3:
			out.append("quartiere '%s' fuori dalla griglia" % id)
		for j in range(i + 1, districts.size()):
			if _strict_overlap(lot, districts[j]["rect"]):
				out.append("quartieri '%s' e '%s' sovrapposti" % [id, String(districts[j]["id"])])
		for r in roads:
			var road: Rect2 = r
			if _strict_overlap(lot, road):
				out.append("quartiere '%s' sovrapposto alla strada" % id)
		if _strict_overlap(lot, river):
			out.append("quartiere '%s' sovrapposto al fiume" % id)
		for blk in blocks:
			if _strict_overlap(lot, blk):
				out.append("quartiere '%s' sovrapposto a un blocco urbano" % id)
		var nearest := INF
		for r in roads:
			nearest = minf(nearest, _rect_dist(lot, r))
		if nearest > 2.0:
			out.append("quartiere '%s' non adiacente a una strada (%.1f)" % [id, nearest])
		var pad: Rect2 = MapData.pad_for_in(layout, districts[i])
		if pad.size != Vector2(3, 2):
			out.append("quartiere '%s': pad non 3×2" % id)
		elif pad.position.x < lot.position.x or pad.position.y < lot.position.y \
				or pad.end.x > lot.end.x or pad.end.y > lot.end.y:
			out.append("quartiere '%s': pad fuori dal lotto" % id)
		elif pad.position.x < 0 or pad.position.y < 0 \
				or pad.end.x > MapData.GRID_W3 or pad.end.y > MapData.GRID_H3:
			out.append("quartiere '%s': pad fuori dalla griglia" % id)
		else:
			# Il pad deve affacciarsi su una delle sette arterie (indici 0..6).
			var on_artery := false
			for k in range(7):
				if _rect_dist(pad, roads[k]) <= 0.001:
					on_artery = true
			if not on_artery:
				out.append("quartiere '%s': pad non rivolto a un'arteria" % id)
			for r in roads:
				if _strict_overlap(pad, r):
					out.append("quartiere '%s': pad sovrapposto alla strada" % id)
	# Ponti: esattamente 3, attraversano il fiume e terminano a y 104.
	if bridges.size() != 3:
		out.append("attesi 3 ponti, trovati %d" % bridges.size())
	for b in bridges:
		var bridge: Rect2 = b
		if bridge.position.y != 0.0 or bridge.end.y != 104.0:
			out.append("asse del ponte diverso da y 0..104: %s" % str(bridge))
		if not _strict_overlap(bridge, river):
			out.append("ponte che non attraversa il fiume: %s" % str(bridge))
	# Lotti sede: esattamente 12, id unici del catalogo v3, rect pari a
	# _hq_site_v3_ref, dentro la griglia, senza overlap e adiacenti a una strada.
	var hq_sites: Array = layout.get("hq_sites", [])
	if hq_sites.size() != 12:
		out.append("attesi 12 lotti sede, trovati %d" % hq_sites.size())
	var hq_ids := {}
	for i in range(hq_sites.size()):
		var sid := String(hq_sites[i].get("id", ""))
		if MapData._hq_site_v3_ref(sid).is_empty():
			out.append("hq_sites: id inatteso '%s'" % sid)
		if hq_ids.has(sid):
			out.append("hq_sites: id duplicato '%s'" % sid)
		hq_ids[sid] = true
		var lot: Rect2 = hq_sites[i]["rect"]
		if lot.position.x < 0 or lot.position.y < 0 \
				or lot.end.x > MapData.GRID_W3 or lot.end.y > MapData.GRID_H3:
			out.append("hq_sites '%s' fuori dalla griglia" % sid)
		for d in districts:
			if _strict_overlap(lot, d["rect"]):
				out.append("hq_sites '%s' sovrapposto al quartiere '%s'" % [sid, String(d["id"])])
		for r in roads:
			if _strict_overlap(lot, r):
				out.append("hq_sites '%s' sovrapposto alla strada" % sid)
		if _strict_overlap(lot, river):
			out.append("hq_sites '%s' sovrapposto al fiume" % sid)
		for blk in blocks:
			if _strict_overlap(lot, blk):
				out.append("hq_sites '%s' sovrapposto a un blocco urbano" % sid)
		var nearest := INF
		for r in roads:
			nearest = minf(nearest, _rect_dist(lot, r))
		if nearest > 2.0:
			out.append("hq_sites '%s' non adiacente a una strada (%.1f)" % [sid, nearest])
	for i in range(hq_sites.size()):
		for j in range(i + 1, hq_sites.size()):
			if _strict_overlap(hq_sites[i]["rect"], hq_sites[j]["rect"]):
				out.append("hq_sites '%s' e '%s' sovrapposti" \
						% [String(hq_sites[i]["id"]), String(hq_sites[j]["id"])])
	return out


func _test_geometria_snapshot() -> void:
	print("-- Snapshot geometria: v1 invariata, v2 con ritagli sede --")
	# v1: strade e 6 lotti legacy contro i letterali storici.
	var v1_roads_ok := MapData.ROADS.size() == 3 \
			and MapData.ROADS[0] == Rect2(0, 19, 64, 2) \
			and MapData.ROADS[1] == Rect2(20, 0, 2, 40) \
			and MapData.ROADS[2] == Rect2(42, 0, 2, 40)
	var v1_lots := {"station": Rect2(1, 1, 19, 18), "office": Rect2(22, 1, 20, 18),
			"hospital": Rect2(44, 1, 19, 18), "park": Rect2(1, 21, 19, 18),
			"school": Rect2(22, 21, 20, 18), "gym": Rect2(44, 21, 19, 18)}
	var v1_lots_ok := MapData.DISTRICTS.size() == v1_lots.size()
	for d in MapData.DISTRICTS:
		var did := String(d["id"])
		if not v1_lots.has(did) or d["rect"] != v1_lots[did]:
			v1_lots_ok = false
	_check(v1_roads_ok, "v1: ROADS invariato (snapshot esatto)")
	_check(v1_lots_ok, "v1: 6 lotti legacy invariati (snapshot esatto)")
	# v2: tutti i blocchi nell'ordine previsto, con i ritagli degli otto lotti sede.
	var blk_expected := [
		Rect2(0, 0, 14, 30), Rect2(16, 0, 14, 30),
		Rect2(32, 0, 26, 12), Rect2(42, 12, 16, 6), Rect2(32, 18, 26, 12),
		Rect2(60, 0, 26, 30), Rect2(88, 0, 18, 30), Rect2(108, 0, 20, 30),
		Rect2(0, 40, 14, 8), Rect2(16, 40, 14, 8), Rect2(32, 40, 26, 8),
		Rect2(70, 40, 16, 8), Rect2(88, 40, 18, 8), Rect2(118, 40, 10, 8),
		Rect2(0, 56, 14, 8), Rect2(16, 56, 14, 8), Rect2(32, 56, 16, 8),
		Rect2(60, 56, 26, 8), Rect2(88, 56, 18, 8), Rect2(108, 56, 20, 8),
		Rect2(0, 74, 14, 30), Rect2(16, 74, 14, 30), Rect2(32, 74, 26, 30),
		Rect2(60, 74, 26, 30), Rect2(88, 74, 18, 30),
		Rect2(108, 74, 20, 10), Rect2(118, 84, 10, 6), Rect2(108, 90, 20, 14),
		Rect2(0, 114, 14, 8), Rect2(16, 114, 21, 8),
		Rect2(38, 114, 20, 2), Rect2(38, 116, 10, 6),
		Rect2(60, 114, 23, 8), Rect2(84, 114, 22, 2),
		Rect2(84, 116, 4, 6), Rect2(98, 116, 8, 6), Rect2(108, 114, 20, 8),
		Rect2(0, 132, 14, 20), Rect2(16, 132, 21, 20), Rect2(38, 132, 20, 20),
		Rect2(60, 132, 23, 4), Rect2(70, 136, 13, 6), Rect2(60, 142, 23, 10),
		Rect2(84, 132, 22, 20), Rect2(108, 132, 20, 20),
	]
	var blocks_ok := MapData.BLOCKS_V2.size() == blk_expected.size()
	for i in range(mini(MapData.BLOCKS_V2.size(), blk_expected.size())):
		if MapData.BLOCKS_V2[i] != blk_expected[i]:
			blocks_ok = false
	_check(blocks_ok, "v2: 45 blocchi urbani con ritagli sede (snapshot esatto)")
	# v2: 24 lotti quartiere contro i letterali di DISTRICTS_V2 (issue #26:
	# fascia nord y 32, fascia sud y 64).
	var lots_expected := {
		"station": Rect2(16, 32, 6, 8), "office": Rect2(32, 32, 12, 8),
		"hospital": Rect2(60, 32, 12, 8), "park": Rect2(0, 32, 6, 8),
		"school": Rect2(88, 32, 8, 8), "gym": Rect2(108, 32, 9, 8),
		"supermarket": Rect2(0, 64, 6, 8), "stadium": Rect2(16, 64, 6, 8),
		"university": Rect2(32, 64, 12, 8), "factory": Rect2(60, 64, 12, 8),
		"mall": Rect2(88, 64, 8, 8), "bus_terminal": Rect2(108, 64, 9, 8),
		"market": Rect2(7, 32, 7, 8), "clinic": Rect2(23, 32, 7, 8),
		"library": Rect2(45, 32, 13, 8), "museum": Rect2(73, 32, 13, 8),
		"sports_center": Rect2(97, 32, 9, 8), "bakery": Rect2(118, 32, 10, 8),
		"cinema": Rect2(7, 64, 7, 8), "workshop": Rect2(23, 64, 7, 8),
		"swimming_pool": Rect2(45, 64, 13, 8), "post_office": Rect2(73, 64, 13, 8),
		"hotel": Rect2(97, 64, 9, 8), "coworking": Rect2(118, 64, 10, 8),
	}
	var south_ids := [
		["theater", "pharmacy", "pizzeria", "metro", "council", "gallery", "planetarium",
				"academy", "research", "nightclub", "courthouse", "florist"],
		["fish_market", "lido", "harbor", "bike_shop", "botanical", "convention", "brewery",
				"observatory", "ice_rink", "tech_hub", "tram_depot", "spa"],
	]
	var x_ranges := [Vector2i(0, 6), Vector2i(7, 7), Vector2i(16, 9), Vector2i(26, 9),
			Vector2i(36, 9), Vector2i(46, 12), Vector2i(60, 9), Vector2i(70, 9),
			Vector2i(80, 12), Vector2i(93, 13), Vector2i(108, 9), Vector2i(118, 10)]
	for band in range(south_ids.size()):
		for i in range(x_ranges.size()):
			lots_expected[south_ids[band][i]] = Rect2(x_ranges[i].x, 106 + band * 18, x_ranges[i].y, 8)
	var lots_ok := MapData.DISTRICTS_V2.size() == lots_expected.size()
	for d in MapData.DISTRICTS_V2:
		var lid := String(d["id"])
		if not lots_expected.has(lid) or d["rect"] != lots_expected[lid]:
			lots_ok = false
	_check(lots_ok, "v2: 24 lotti invariati + 24 nuovi (snapshot esatto con vicoli)")
	# v2: fiume, ponti, quattro viali, strade locali e otto lotti sede.
	var roads_expected := [
		Rect2(0, 30, 128, 2), Rect2(0, 72, 128, 2),
		Rect2(0, 104, 128, 2), Rect2(0, 122, 128, 2),
		Rect2(14, 0, 2, 48), Rect2(58, 0, 2, 48), Rect2(106, 0, 2, 48),
		Rect2(14, 56, 2, 96), Rect2(58, 56, 2, 96), Rect2(106, 56, 2, 96),
		Rect2(30, 0, 2, 104), Rect2(86, 0, 2, 104),
	]
	var roads_ok := MapData.ROADS_V2.size() == roads_expected.size()
	for i in range(mini(MapData.ROADS_V2.size(), roads_expected.size())):
		if MapData.ROADS_V2[i] != roads_expected[i]:
			roads_ok = false
	var landmarks_ok := MapData.RIVER_V2 == Rect2(0, 48, 128, 8) \
			and MapData.BRIDGE_W_V2 == Rect2(30, 0, 2, 104) \
			and MapData.BRIDGE_E_V2 == Rect2(86, 0, 2, 104) \
			and MapData.ARTERY_N_V2 == Rect2(0, 30, 128, 2) \
			and MapData.ARTERY_S_V2 == Rect2(0, 72, 128, 2) \
			and MapData.ARTERY_C_V2 == Rect2(0, 104, 128, 2) \
			and MapData.ARTERY_D_V2 == Rect2(0, 122, 128, 2) \
			and MapData.GRID_W2 == 128 and MapData.GRID_H2 == 152
	var hq_expected := {"hq_centro": Rect2(60, 41, 10, 6),
			"hq_quartiere": Rect2(48, 57, 10, 6), "hq_periferia": Rect2(108, 41, 10, 6),
			"hq_ovest": Rect2(32, 12, 10, 6), "hq_est": Rect2(108, 84, 10, 6),
			"hq_sud_a": Rect2(48, 116, 10, 6), "hq_sud_b": Rect2(88, 116, 10, 6),
			"hq_sud_c": Rect2(60, 136, 10, 6)}
	var hq_ok := MapData.HQ_SITES_V2.size() == hq_expected.size()
	for s in MapData.HQ_SITES_V2:
		var sid := String(s["id"])
		if not hq_expected.has(sid) or s["rect"] != hq_expected[sid]:
			hq_ok = false
	_check(roads_ok, "v2: 12 strade nell'ordine previsto (snapshot esatto)")
	_check(landmarks_ok, "v2: fiume, ponti, viali e griglia coerenti con la 128×152 (issue #55)")
	_check(hq_ok, "v2: 8 lotti sede 10×6 (snapshot esatto)")
	# Il layout espanso resta valido dopo l'introduzione delle zone.
	_check(MapData.layout_errors(MapData.expanded_layout()).is_empty(),
			"v2: expanded_layout() sempre valido (layout_errors vuoto)")


func _test_v1_nuovi_id_assenti() -> void:
	print("-- v1: id espansi e lotti sede assenti nei layout legacy --")
	var new_ids := ["supermarket", "stadium", "university", "factory", "mall", "bus_terminal",
			"market", "clinic", "library", "museum", "sports_center", "bakery",
			"cinema", "workshop", "swimming_pool", "post_office", "hotel", "coworking"]
	var leaked := 0
	var hq_leaked := 0
	for s in _semi_di_test():
		var layout := MapData.layout_for_seed(s)
		for d in layout["districts"]:
			if new_ids.has(String(d["id"])):
				leaked += 1
		if layout.has("hq_sites"):
			hq_leaked += 1
	_check(leaked == 0, "50 semi v1: nessuno dei 18 nuovi id nei layout legacy (%d troppi)" % leaked)
	_check(hq_leaked == 0, "50 semi v1: nessuna chiave 'hq_sites' nei layout legacy (%d troppi)" % hq_leaked)
	# E il validatore v1 non li accetta.
	var bad := MapData.legacy_layout()
	bad["districts"].append(_mk_district("stadium", Rect2(1, 1, 8, 8)))
	_check(_has_error(bad, "id sconosciuto"), "v1: id 'stadium' nel layout legacy: errore 'id sconosciuto'")


# Helper puri «città viva» (issue #18): funzioni statiche di CityMap,
# verificabili senza scena né rendering.
func _test_citta_viva_helpers() -> void:
	print("-- Città viva: helper puri (issue #18) --")
	# Frame LED: guasto > scorte basse (stock <= capacità/4, vuoto compreso) > attivo.
	_check(CityMapScript.machine_led_frame({"broken": true, "stock": 40}) == 2,
			"LED: distributore guasto => frame rosso (2)")
	_check(CityMapScript.machine_led_frame({"broken": false, "stock": 0}) == 1,
			"LED: distributore vuoto => frame giallo (1)")
	var soglia_led := int(GameData.MACHINE_CAPACITY / 4.0)
	_check(CityMapScript.machine_led_frame({"broken": false, "stock": soglia_led}) == 1,
			"LED: stock al limite 1/4 della capacità (%d) => frame giallo (1)" % soglia_led)
	_check(CityMapScript.machine_led_frame({"broken": false, "stock": soglia_led + 1}) == 0,
			"LED: stock sopra 1/4 della capacità (%d) => frame verde (0)" % (soglia_led + 1))
	_check(CityMapScript.machine_led_frame({"broken": true, "stock": 0}) == 2,
			"LED: il guasto ha la precedenza sulle scorte")
	# Issue #63 (v0.22): tre tipi di distributore (caffè/snack/bibite) scelti
	# dal prodotto; il foglio premium è 3 righe (tipi) × 3 colonne (stati).
	_check(GameData.machine_type_for_product("coffee") == "coffee"
			and GameData.machine_type_for_product("snack") == "snack"
			and GameData.machine_type_for_product("sandwich") == "snack"
			and GameData.machine_type_for_product("water") == "drinks"
			and GameData.machine_type_for_product("soda") == "drinks"
			and GameData.machine_type_for_product("energy") == "drinks"
			and GameData.machine_type_for_product("ignoto") == "drinks",
			"Distributori: mappatura prodotto → tipo (caffè / snack / bibite)")
	_check(CityMapScript.machine_type_row("coffee") == 0
			and CityMapScript.machine_type_row("snack") == 1
			and CityMapScript.machine_type_row("sandwich") == 1
			and CityMapScript.machine_type_row("water") == 2
			and CityMapScript.machine_type_row("soda") == 2
			and CityMapScript.machine_type_row("energy") == 2,
			"Distributori: riga del foglio tipi (0 caffè, 1 snack, 2 bibite)")
	_check(CityMapScript.MACHINE_SHEET.get_size() == Vector2(96, 96)
			and CityMapScript.MACHINE_SHEET.resource_path.ends_with("distributori_tipi_mappa.png"),
			"Distributori: atlante premium 3×3 (9 celle 32×32)")
	# Issue #61 (v0.22): atlanti edifici/sedi premium (stessi indici/griglie).
	_check(CityMapScript.BUILDING_ATLAS.get_size() == Vector2(288, 288)
			and CityMapScript.BUILDING_ATLAS.resource_path.ends_with("edifici_citta_premium.png")
			and CityMapScript.NEIGHBORHOOD_ATLAS.get_size() == Vector2(288, 216)
			and CityMapScript.NEIGHBORHOOD_ATLAS.resource_path.ends_with("edifici_quartiere_premium.png")
			and CityMapScript.HQ_ATLAS.get_size() == Vector2(432, 72)
			and CityMapScript.HQ_ATLAS.resource_path.ends_with("sedi_livelli_premium.png"),
			"Atlanti premium di edifici e sedi (griglie e indici invariati)")
	# Tinta serale: 0 di giorno, smoothstep monotono fino a 0.42 a mezzanotte.
	_check(is_equal_approx(CityMapScript.time_tint_alpha(600), 0.0),
			"Tinta: alle 10:00 (600) nessuna tinta serale")
	_check(is_equal_approx(CityMapScript.time_tint_alpha(960), 0.0),
			"Tinta: alle 16:00 (960) nessuna tinta serale")
	_check(CityMapScript.time_tint_alpha(1440) > 0.3,
			"Tinta: a mezzanotte (1440) alpha oltre 0.3 (atteso 0.42)")
	var mono := true
	var prev := -1.0
	for m in range(960, 1441, 12):
		var a := CityMapScript.time_tint_alpha(m)
		if a < prev:
			mono = false
		prev = a
	_check(mono, "Tinta: monotona non decrescente fra 960 e 1440 minuti")
	_check(CityMapScript.sign_lights_enabled([]),
			"Insegne: accese con calendario neutro (#31)")
	_check(CityMapScript.sign_lights_enabled([{"id": "rain"}, {"id": "crisis"}]),
			"Insegne: pioggia e ciclo economico non spengono le luci (#31)")
	_check(not CityMapScript.sign_lights_enabled([{"id": "boom"}, {"id": "blackout"}]),
			"Insegne: il blackout spegne le luci anche insieme a un ciclo (#31)")
	# Pioggia deterministica: stesso (seme, giorno) => stesso esito; su 40
	# giorni col seme 12345 devono comparire sia giorni di pioggia sia asciutti.
	var rain_stable := true
	var rain_trues := 0
	for day in range(1, 41):
		var r1 := CityMapScript.rain_on_day(12345, day)
		var r2 := CityMapScript.rain_on_day(12345, day)
		if r1 != r2:
			rain_stable = false
		if r1:
			rain_trues += 1
	_check(rain_stable, "Pioggia: deterministica (stesso seme e giorno => stesso esito)")
	_check(rain_trues > 0 and rain_trues < 40,
			"Pioggia: seme 12345 ha giorni piovosi e asciutti su 40 (%d piovosi)" % rain_trues)
	# Visibilità passanti: al picco di transito tutti, a quota 0 resta il 25%.
	_check(CityMapScript.crowd_visible(0.3, 1.0),
			"Folla: seme 0.3 visibile a transito pieno (share 1.0)")
	_check(not CityMapScript.crowd_visible(0.9, 0.0),
			"Folla: seme 0.9 NON visibile a transito nullo (share 0.0)")
	_check(CityMapScript.crowd_visible(0.2, 0.0),
			"Folla: seme 0.2 visibile anche a transito nullo (base 25%)")
	_check(CityMapScript.crowd_visible(0.99, 1.0),
			"Folla: al picco (share 1.0) ogni seme < 1 è visibile")
	# Passanti (issue #41, aggiornati issue #66): il foglio premium
	# ha 8 righe archetipo × 4 colonne di camminata, celle 32×32.
	# La variante [0..7] è direttamente la riga e resta fissa per passante; il
	# fotogramma è una funzione pura di distanza percorsa + offset individuale
	# (nessuna modifica alla simulazione).
	var celle := {}
	var celle_ok := true
	for v in range(8):
		var o: Vector2 = CityMapScript.citizen_cell_origin(v)
		celle[o] = true
		if o != Vector2(0, v * 32):
			celle_ok = false
	_check(celle.size() == 8 and celle_ok,
			"Passanti: 8 varianti su 8 righe distinte del foglio premium (issue #66)")
	_check(CityMapScript.citizen_cell_origin(0) == Vector2(0, 0) \
			and CityMapScript.citizen_cell_origin(5) == Vector2(0, 160) \
			and CityMapScript.citizen_cell_origin(-3) == Vector2(0, 0) \
			and CityMapScript.citizen_cell_origin(99) == Vector2(0, 224),
			"Passanti: variante → riga e clamp fuori range")
	_check(CityMapScript.citizen_cell_origin(2, 3) == Vector2(96, 64) \
			and CityMapScript.citizen_cell_origin(2, 0) == Vector2(0, 64),
			"Passanti: fotogramma → colonna (frame*32)")
	var stride := CityMapScript.CITIZEN_STRIDE
	var walk_ok := CityMapScript.citizen_walk_frame(0.0, 0.0) == 0
	for v in range(4):
		walk_ok = walk_ok and CityMapScript.citizen_walk_frame(float(v) * stride / 4.0 + stride / 8.0, 0.0) == v
	_check(walk_ok, "Passanti: un fotogramma ogni CITIZEN_STRIDE/4 px percorsi (ciclo 0..3)")
	_check(CityMapScript.citizen_walk_frame(0.0, 0.5) == 2
			and CityMapScript.citizen_walk_frame(-1.0, 0.0) == 3,
			"Passanti: offset individuale sposta la fase, distanze negative restano nel ciclo")


# --- Helper -------------------------------------------------------------------

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  " + msg)
	else:
		_failures += 1
		print("  FAIL " + msg)


# 50 semi di test: i primi 46 consecutivi + casi limite (seme massimo clampato).
func _semi_di_test() -> Array:
	var semi: Array = []
	for i in range(1, 47):
		semi.append(i)
	for s in [100, 777, 123456, 2000000000]:
		semi.append(s)
	return semi


# Firma canonica di un layout (stringa): confronta layout per uguaglianza e
# varietà. JSON.stringify non gestisce i Rect2, quindi la costruzione è a mano.
# Include anche blocchi e lotti sede (v2): due layout v2 con geometria diversa
# non devono risultare "uguali" per la firma.
func _signature(layout: Dictionary) -> String:
	var parts: PackedStringArray = []
	for r in layout["roads"]:
		parts.append("R%.0f,%.0f,%.0f,%.0f" % [r.position.x, r.position.y, r.size.x, r.size.y])
	for d in layout["districts"]:
		var rect: Rect2 = d["rect"]
		parts.append("D%s:%.0f,%.0f,%.0f,%.0f#%s" % [String(d["id"]),
				rect.position.x, rect.position.y, rect.size.x, rect.size.y,
				String(d["color"].to_html())])
	for blk in layout.get("blocks", []):
		var br: Rect2 = blk
		parts.append("B%.0f,%.0f,%.0f,%.0f" % [br.position.x, br.position.y, br.size.x, br.size.y])
	for s in layout.get("hq_sites", []):
		var sr: Rect2 = s["rect"]
		parts.append("H%s:%.0f,%.0f,%.0f,%.0f" % [String(s["id"]),
				sr.position.x, sr.position.y, sr.size.x, sr.size.y])
	return "|".join(parts)


func _has_error(layout: Dictionary, needle: String) -> bool:
	return _joined_errors(layout).contains(needle)


func _joined_errors(layout: Dictionary) -> String:
	return "; ".join(MapData.layout_errors(layout))


# Entry quartiere con nome/colore fissi (costanti DISTRICTS) e il rect dato.
func _mk_district(id: String, rect: Rect2) -> Dictionary:
	var ref := MapData.district_by_id(id)
	return {"id": id, "name": String(ref["name"]), "rect": rect, "color": ref["color"]}


# Controlli strutturali DIRETTI (indipendenti da MapData.layout_errors, che
# qui viene invocato a parte): gli invarianti del generatore verificati a
# mano sul layout. Ritorna la lista (vuota se tutto a posto) delle violazioni.
func _direct_invariant_violations(layout: Dictionary) -> Array:
	var out: Array = []
	var roads: Array = layout.get("roads", [])
	var districts: Array = layout.get("districts", [])
	# Sei quartieri, id unici e fissi.
	var expected := ["station", "office", "hospital", "park", "school", "gym"]
	if districts.size() != 6:
		out.append("attesi 6 quartieri, trovati %d" % districts.size())
	var ids := {}
	for d in districts:
		var id := String(d.get("id", ""))
		if not expected.has(id):
			out.append("id inatteso '%s'" % id)
		if ids.has(id):
			out.append("id duplicato '%s'" % id)
		ids[id] = true
	# Strade: dentro la griglia, assiali, larghezza 2.
	for r in roads:
		var rect: Rect2 = r
		if rect.position.x < 0 or rect.position.y < 0 \
				or rect.end.x > MapData.GRID_W or rect.end.y > MapData.GRID_H:
			out.append("strada fuori dalla griglia: %s" % str(rect))
		if int(rect.size.x) != 2 and int(rect.size.y) != 2:
			out.append("strada non larga 2 tile: %s" % str(rect))
	# Quartieri: dentro la griglia, senza sovrapposizioni, adiacenti, pad valido.
	for i in range(districts.size()):
		var lot: Rect2 = districts[i]["rect"]
		if lot.position.x < 0 or lot.position.y < 0 \
				or lot.end.x > MapData.GRID_W or lot.end.y > MapData.GRID_H:
			out.append("quartiere '%s' fuori dalla griglia" % String(districts[i]["id"]))
		for j in range(i + 1, districts.size()):
			if _strict_overlap(lot, districts[j]["rect"]):
				out.append("quartieri '%s' e '%s' sovrapposti" \
						% [String(districts[i]["id"]), String(districts[j]["id"])])
		var nearest := INF
		for r in roads:
			var road: Rect2 = r
			if _strict_overlap(lot, road):
				out.append("quartiere '%s' sovrapposto alla strada" % String(districts[i]["id"]))
			nearest = minf(nearest, _rect_dist(lot, road))
		if nearest > 2.0:
			out.append("quartiere '%s' non adiacente a una strada (%.1f)" \
					% [String(districts[i]["id"]), nearest])
		var pad: Rect2 = MapData.pad_for_in(layout, districts[i])
		if pad.size != Vector2(3, 2):
			out.append("quartiere '%s': pad non 3×2" % String(districts[i]["id"]))
		elif pad.position.x < lot.position.x or pad.position.y < lot.position.y \
				or pad.end.x > lot.end.x or pad.end.y > lot.end.y:
			out.append("quartiere '%s': pad fuori dal lotto" % String(districts[i]["id"]))
	return out


# Sovrapposizione STRETTA (interiori che si intersecano): Rettangoli che si
# toccano solo sul bordo NON risultano sovrapposti.
func _strict_overlap(a: Rect2, b: Rect2) -> bool:
	return a.position.x < b.end.x and b.position.x < a.end.x \
			and a.position.y < b.end.y and b.position.y < a.end.y


func _rect_dist(a: Rect2, b: Rect2) -> float:
	var dx := maxf(maxf(a.position.x - b.end.x, b.position.x - a.end.x), 0.0)
	var dy := maxf(maxf(a.position.y - b.end.y, b.position.y - a.end.y), 0.0)
	return sqrt(dx * dx + dy * dy)


# Controlli strutturali DIRETTI per la città espansa (indipendenti da
# MapData.layout_errors): gli invarianti del piano urbano v2 verificati a mano.
# Ritorna la lista (vuota se tutto a posto) delle violazioni.
func _direct_invariant_violations_v2(layout: Dictionary) -> Array:
	var out: Array = []
	var roads: Array = layout.get("roads", [])
	var districts: Array = layout.get("districts", [])
	var river: Rect2 = layout.get("river", Rect2())
	var blocks: Array = layout.get("blocks", [])
	# 48 quartieri, id unici e pari al catalogo dell'economia.
	if districts.size() != 48:
		out.append("attesi 48 quartieri, trovati %d" % districts.size())
	var ids := {}
	for d in districts:
		var id := String(d.get("id", ""))
		if GameData.location_def(id).is_empty():
			out.append("id inatteso '%s'" % id)
		if ids.has(id):
			out.append("id duplicato '%s'" % id)
		ids[id] = true
	# Strade: dentro la griglia, assiali, larghezza 2; locali mai sul fiume.
	var bridges: Array = layout.get("bridges", [])
	for r in roads:
		var rect: Rect2 = r
		if rect.position.x < 0 or rect.position.y < 0 \
				or rect.end.x > MapData.GRID_W2 or rect.end.y > MapData.GRID_H2:
			out.append("strada fuori dalla griglia: %s" % str(rect))
		if int(rect.size.x) != 2 and int(rect.size.y) != 2:
			out.append("strada non larga 2 tile: %s" % str(rect))
		if int(rect.size.x) == 2 and not bridges.has(rect) \
				and _strict_overlap(rect, river):
			out.append("strada verticale sul fiume: %s" % str(rect))
	# Quartieri: dentro la griglia, senza overlap (fra loro, strade, fiume, blocchi),
	# adiacenti a una strada, pad 3×2 valido e rivolto a un viale.
	for i in range(districts.size()):
		var lot: Rect2 = districts[i]["rect"]
		var id := String(districts[i]["id"])
		if lot.position.x < 0 or lot.position.y < 0 \
				or lot.end.x > MapData.GRID_W2 or lot.end.y > MapData.GRID_H2:
			out.append("quartiere '%s' fuori dalla griglia" % id)
		for j in range(i + 1, districts.size()):
			if _strict_overlap(lot, districts[j]["rect"]):
				out.append("quartieri '%s' e '%s' sovrapposti" % [id, String(districts[j]["id"])])
		for r in roads:
			var road: Rect2 = r
			if _strict_overlap(lot, road):
				out.append("quartiere '%s' sovrapposto alla strada" % id)
		if _strict_overlap(lot, river):
			out.append("quartiere '%s' sovrapposto al fiume" % id)
		for blk in blocks:
			if _strict_overlap(lot, blk):
				out.append("quartiere '%s' sovrapposto a un blocco urbano" % id)
		var nearest := INF
		for r in roads:
			nearest = minf(nearest, _rect_dist(lot, r))
		if nearest > 2.0:
			out.append("quartiere '%s' non adiacente a una strada (%.1f)" % [id, nearest])
		var pad: Rect2 = MapData.pad_for_in(layout, districts[i])
		if pad.size != Vector2(3, 2):
			out.append("quartiere '%s': pad non 3×2" % id)
		elif pad.position.x < lot.position.x or pad.position.y < lot.position.y \
				or pad.end.x > lot.end.x or pad.end.y > lot.end.y:
			out.append("quartiere '%s': pad fuori dal lotto" % id)
		elif pad.position.x < 0 or pad.position.y < 0 \
				or pad.end.x > MapData.GRID_W2 or pad.end.y > MapData.GRID_H2:
			out.append("quartiere '%s': pad fuori dalla griglia" % id)
		else:
			# Il pad deve affacciarsi su uno dei quattro viali assiali.
			var on_artery := false
			for k in range(4):
				if _rect_dist(pad, roads[k]) <= 0.001:
					on_artery = true
			if not on_artery:
				out.append("quartiere '%s': pad non rivolto a un viale" % id)
			for r in roads:
				if _strict_overlap(pad, r):
					out.append("quartiere '%s': pad sovrapposto alla strada" % id)
	# Ponti: esattamente 2, attraversano il fiume e terminano a y 104.
	if bridges.size() != 2:
		out.append("attesi 2 ponti, trovati %d" % bridges.size())
	for b in bridges:
		var bridge: Rect2 = b
		if bridge.position.y != 0.0 or bridge.end.y != 104.0:
			out.append("asse del ponte diverso da y 0..104: %s" % str(bridge))
		if not _strict_overlap(bridge, river):
			out.append("ponte che non attraversa il fiume: %s" % str(bridge))
	# Lotti sede: esattamente 8, id unici del catalogo, rect pari a
	# HQ_SITES_V2, dentro la griglia, senza overlap (quartieri/strade/fiume/
	# blocchi, fra loro) e adiacenti a una strada.
	var hq_sites: Array = layout.get("hq_sites", [])
	if hq_sites.size() != 8:
		out.append("attesi 8 lotti sede, trovati %d" % hq_sites.size())
	var hq_ids := {}
	for i in range(hq_sites.size()):
		var sid := String(hq_sites[i].get("id", ""))
		if MapData._hq_site_ref(sid).is_empty():
			out.append("hq_sites: id inatteso '%s'" % sid)
		if hq_ids.has(sid):
			out.append("hq_sites: id duplicato '%s'" % sid)
		hq_ids[sid] = true
		var lot: Rect2 = hq_sites[i]["rect"]
		if lot.position.x < 0 or lot.position.y < 0 \
				or lot.end.x > MapData.GRID_W2 or lot.end.y > MapData.GRID_H2:
			out.append("hq_sites '%s' fuori dalla griglia" % sid)
		for d in districts:
			if _strict_overlap(lot, d["rect"]):
				out.append("hq_sites '%s' sovrapposto al quartiere '%s'" % [sid, String(d["id"])])
		for r in roads:
			if _strict_overlap(lot, r):
				out.append("hq_sites '%s' sovrapposto alla strada" % sid)
		if _strict_overlap(lot, river):
			out.append("hq_sites '%s' sovrapposto al fiume" % sid)
		for blk in blocks:
			if _strict_overlap(lot, blk):
				out.append("hq_sites '%s' sovrapposto a un blocco urbano" % sid)
		var nearest := INF
		for r in roads:
			nearest = minf(nearest, _rect_dist(lot, r))
		if nearest > 2.0:
			out.append("hq_sites '%s' non adiacente a una strada (%.1f)" % [sid, nearest])
	for i in range(hq_sites.size()):
		for j in range(i + 1, hq_sites.size()):
			if _strict_overlap(hq_sites[i]["rect"], hq_sites[j]["rect"]):
				out.append("hq_sites '%s' e '%s' sovrapposti" \
						% [String(hq_sites[i]["id"]), String(hq_sites[j]["id"])])
	return out
