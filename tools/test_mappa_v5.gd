extends SceneTree

# Test della geometria mappa v5 (MapGeometryV5, mondo attivo di default nel
# core: GameData.LATEST_WORLD == 5; i mondi v1-v4 restano invariati).
# Copre: determinismo per seme, API MapData (layout_for_seed/generate_layout/
# layout_errors), validatore su 64 semi, varietà, connettività (grafo di
# rettangoli + BFS indipendente sulle celle del planner), catalogo id/capacità,
# pad validi, casi negativi del validatore, copertura del suolo e integrazione
# dei lotti lungo i fronti, confronto schematico con v4 (semi 1 e 42) scritto
# FUORI dal repo (variabile d'ambiente V5_OUT_DIR).

const Geo := preload("res://src/map/MapGeometryV5.gd")
const RoadDistance := preload("res://src/core/RoadDistance.gd")

var _failures := 0


func _init() -> void:
	var started := Time.get_ticks_msec()
	var sample: Array[int] = [0, 1, 2, 42, 12345, 777, -1, 2147483647, -9223372036854775807, 9223372036854775807]
	var rng := RandomNumberGenerator.new()
	rng.seed = 73
	while sample.size() < 64:
		var seed_value := rng.randi()
		if not sample.has(seed_value):
			sample.append(seed_value)

	var expected_districts := _catalog_districts()
	var expected_sites := _catalog_sites()
	var road_sigs := {}
	var iso_sigs := {}
	var lot_sigs := {}
	var river_positions := {}
	var river_depths := {}
	var road_counts := {}
	var iso_counts := {}
	var zone_seen := {}
	var vertical_total := 0
	var vertical_min := 999
	var vertical_max := -1
	for i in range(sample.size()):
		var s := sample[i]
		var layout := MapData.layout_for_seed(s, 5)
		var errors := MapData.layout_errors(layout)
		_check(errors.is_empty(), "seme %d: %s" % [s, str(errors)])
		if not errors.is_empty():
			continue
		_check(layout["world_version"] == 5 and layout["grid_w"] == 192 and layout["grid_h"] == 232 \
				and layout["world_w"] == 3072 and layout["world_h"] == 3712, "dimensioni v5, seme %d" % s)
		_check(typeof(layout.get("isolati")) == TYPE_ARRAY and layout["isolati"].size() > 0,
				"isolati presenti, seme %d" % s)
		_check(typeof(layout.get("block_zones")) == TYPE_ARRAY \
				and layout["block_zones"].size() == layout["blocks"].size(),
				"block_zones parallelo a blocks, seme %d" % s)
		var roads: Array = layout["roads"]
		var road_sig := _rect_signature(roads)
		var iso_sig := _iso_signature(layout["isolati"])
		var lot_sig := _lot_geometry(layout)
		_check(not road_sigs.has(road_sig) and not iso_sigs.has(iso_sig) and not lot_sigs.has(lot_sig),
				"geometria diversa anche senza id, seme %d" % s)
		road_sigs[road_sig] = true
		iso_sigs[iso_sig] = true
		lot_sigs[lot_sig] = true
		var river: Rect2 = layout["river"]
		river_positions[river.position.y] = true
		river_depths[river.size.y] = true
		road_counts[roads.size()] = true
		iso_counts[layout["isolati"].size()] = true
		for iso: Dictionary in layout["isolati"]:
			zone_seen[String(iso["zone"])] = true

		var districts := _by_id(layout["districts"])
		var sites := _by_id(layout["hq_sites"])
		_check(districts.size() == 72 and layout["districts"].size() == 72, "72 id unici, seme %d" % s)
		_check(sites.size() == 12 and layout["hq_sites"].size() == 12, "12 sedi uniche, seme %d" % s)
		for id in expected_sites:
			var site: Dictionary = sites.get(id, {})
			_check(not site.is_empty() and site["name"] == expected_sites[id]["name"] \
					and site["rect"].size == Vector2(10, 6), "sede %s da catalogo, seme %d" % [id, s])

		var vertical := 0
		var xs := {}
		var ys := {}
		for id in expected_districts:
			var d: Dictionary = districts.get(id, {})
			var key := "%s, seme %d" % [id, s]
			_check(not d.is_empty() and d["name"] == expected_districts[id]["name"] \
					and d["color"] == expected_districts[id]["color"], "quartiere da catalogo: " + key)
			if d.is_empty():
				continue
			var r: Rect2 = d["rect"]
			var pad := MapData.pad_for_in(layout, d)
			var is_vertical := _vertical_front(r, pad, roads)
			vertical += int(is_vertical)
			xs[r.get_center().x] = true
			ys[r.get_center().y] = true
			var capacity := int(GameData.location_def(id)["max_machines"])
			var pads := MapData.pads_for_in(layout, d, capacity)
			_check(MapData.max_slots_for_in(layout, d) >= capacity and pads.size() == capacity \
					and (r.size.y >= 2 * capacity if is_vertical else r.size.x >= 3 * capacity),
					"capacità del fronte: " + key)
			_check(pad.size == Vector2(3, 2) and r.encloses(pad), "pad singolo valido: " + key)
			for slot: Rect2 in pads:
				_check(slot.size == Vector2(3, 2) and r.encloses(slot), "pad multiplo valido: " + key)
			_check(Geo.ZONE.has(String(d.get("zone", ""))), "zona dichiarata valida: " + key)
		for id in expected_sites:
			var site: Dictionary = sites.get(id, {})
			if not site.is_empty():
				_check(Geo.ZONE.has(String(site.get("zone", ""))), "zona sede %s, seme %d" % [id, s])
		vertical_total += vertical
		vertical_min = mini(vertical_min, vertical)
		vertical_max = maxi(vertical_max, vertical)
		_check(vertical >= 8 and vertical <= 64 and xs.size() >= 30 and ys.size() >= 30,
				"lotti misti e distribuiti sui due assi, seme %d (verticali=%d, x=%d, y=%d)"
				% [s, vertical, xs.size(), ys.size()])
		if i < 6:
			_check(layout == MapData.layout_for_seed(s, 5), "determinismo completo, seme %d" % s)
			_check(layout == MapData.generate_layout(s, 5), "API generate_layout coerente, seme %d" % s)
			_check(layout != MapData.layout_for_seed(s, 4), "v5 distinta da v4, seme %d" % s)
		if i < 5:
			_check_pads_access(layout, s)
			var m := _metrics(layout)
			_check(m["built_coverage"] > 0.5 and m["front_coverage"] > 0.45 \
					and m["lot_front_coverage"] > 0.05 and m["front_continuity"] > 0.55,
					"metriche urbane plausibili, seme %d: %s" % [s, str(m)])
			print("v5 seme %d: %d/72 verticali (%.1f%%), %d x e %d y distinte, %d strade, %d isolati, %d blocchi, copertura %.1f%%, fronte costruito %.1f%% (solo lotti %.1f%%), continuità fronte %.1f%%"
					% [s, vertical, 100.0 * vertical / 72.0, xs.size(), ys.size(), roads.size(),
					layout["isolati"].size(), layout["blocks"].size(), 100.0 * m["built_coverage"],
					100.0 * m["front_coverage"], 100.0 * m["lot_front_coverage"],
					100.0 * m["front_continuity"]])

	_check(river_positions.size() >= 5 and river_depths.size() >= 4, "varietà del fiume")
	_check(road_counts.size() >= 4, "varietà della rete stradale")
	_check(iso_counts.size() >= 3, "varietà degli isolati")
	_check(zone_seen.size() == 4, "tutte le vocazioni presenti: %s" % str(zone_seen.keys()))
	_check_coverage(sample)
	_compare_v4()
	_negative_validation()
	print("=== Mappa v5: %d semi in %d ms, %d fallimenti (verticali %d..%d, media %.1f) ===" \
			% [sample.size(), Time.get_ticks_msec() - started, _failures, vertical_min, vertical_max,
			float(vertical_total) / float(sample.size())])
	quit(1 if _failures > 0 else 0)


# Copertura completa della griglia: ogni cella appartiene a un isolato oppure a
# una strada non locale oppure al fiume (niente buchi), e ogni strada locale
# vive dentro un isolato senza toccare altre strade se non il collettore base.
func _check_coverage(sample: Array) -> void:
	var gw := 192
	var gh := 232
	for i in range(mini(8, sample.size())):
		var s := int(sample[i])
		var layout := MapData.layout_for_seed(s, 5)
		var seen := PackedByteArray()
		seen.resize(gw * gh)
		var isolati: Array = layout["isolati"]
		for iso: Dictionary in isolati:
			_mark_rect(seen, iso["rect"], gw)
		var river: Rect2 = layout["river"]
		_mark_rect(seen, river, gw)
		var locals := 0
		for road: Rect2 in layout["roads"]:
			if maxf(road.size.x, road.size.y) <= Geo.LOCAL_MAX:
				locals += 1
				_check(_inside_any_isolato(isolati, road), "strada locale dentro un isolato, seme %d" % s)
			else:
				_mark_rect(seen, road, gw)
		var covered := 0
		for v in seen:
			covered += int(v != 0)
		_check(covered == gw * gh, "copertura piena isolati+strade+fiume, seme %d (%d/%d)" % [s, covered, gw * gh])
		_check(locals >= 1, "almeno una strada locale, seme %d" % s)


func _mark_rect(seen: PackedByteArray, r: Rect2, gw: int) -> void:
	for y in range(maxi(0, int(r.position.y)), mini(232, int(r.end.y))):
		for x in range(maxi(0, int(r.position.x)), mini(gw, int(r.end.x))):
			seen[y * gw + x] = 1


func _inside_any_isolato(isolati: Array, r: Rect2) -> bool:
	for iso: Dictionary in isolati:
		if (iso["rect"] as Rect2).encloses(r):
			return true
	return false


func _check_pads_access(layout: Dictionary, s: int) -> void:
	var cells := RoutePlanner.road_cells(layout)
	var start := String(cells.keys()[0])
	# Controllo indipendente dal grafo di rettangoli del validatore: BFS
	# sulle celle del planner. Essendo non orientato, basta visitarlo una volta.
	var reachable := RoadDistance._bfs(cells, start)
	_check(reachable.size() == cells.size(), "BFS: tutte le celle connesse, seme %d" % s)
	for site: Dictionary in layout["hq_sites"]:
		var r: Rect2 = site["rect"]
		_check(reachable.has(RoutePlanner.nearest_road_cell(r.get_center(), cells)),
				"BFS: collegamento sede %s, seme %d" % [site["id"], s])
	for d: Dictionary in layout["districts"]:
		var capacity := int(GameData.location_def(d["id"])["max_machines"])
		for pad: Rect2 in [MapData.pad_for_in(layout, d)] + MapData.pads_for_in(layout, d, capacity):
			var point := pad.get_center()
			var key := RoutePlanner.nearest_road_cell(point, cells)
			_check(reachable.has(key) and point.distance_squared_to(Vector2(cells[key]) + Vector2(0.5, 0.5)) <= 4.25,
					"BFS: pad di %s raggiungibile da tutte le sedi, seme %d" % [d["id"], s])


func _negative_validation() -> void:
	var original := MapData.generate_layout(42, 5)
	var altered: Dictionary
	altered = original.duplicate(true)
	altered["roads"].append(Rect2(0, 0, 2, 4))
	_expect_error(altered, "rete non connessa")
	altered = original.duplicate(true)
	altered["bridges"] = [original["bridges"][0], original["bridges"][0]]
	_expect_error(altered, "asse verticale duplicato")
	_expect_error(altered, "nel fiume senza ponte")
	altered = original.duplicate(true)
	altered["hq_sites"][0]["rect"] = original["hq_sites"][1]["rect"]
	_expect_error(altered, "sovrapposto")
	altered = original.duplicate(true)
	altered["blocks"].append(Rect2(190, 0, 4, 4))
	_expect_error(altered, "fuori griglia")
	altered = original.duplicate(true)
	altered["districts"][0]["color"] = Color.TRANSPARENT
	_expect_error(altered, "colore diverso")
	# --- Casi negativi specifici v5 ---
	altered = original.duplicate(true)
	altered.erase("isolati")
	_expect_error(altered, "manca 'isolati'")
	altered = original.duplicate(true)
	altered["block_zones"].pop_back()
	_expect_error(altered, "deve avere una voce per ogni blocco")
	altered = original.duplicate(true)
	altered["isolati"][0]["zone"] = "spazio"
	_expect_error(altered, "vocazione sconosciuta")
	altered = original.duplicate(true)
	altered["isolati"][1]["rect"] = original["isolati"][0]["rect"]
	_expect_error(altered, "si sovrappone a un altro isolato")
	for d: Dictionary in original["districts"]:
		var z := String(d["zone"])
		altered = original.duplicate(true)
		_by_id(altered["districts"])[d["id"]]["zone"] = "residential" if z != "residential" else "commercial"
		_expect_error(altered, "zona incoerente con l'isolato")
		break
	for d: Dictionary in original["districts"]:
		var r: Rect2 = d["rect"]
		if _vertical_front(r, MapData.pad_for_in(original, d), original["roads"]):
			continue
		altered = original.duplicate(true)
		_by_id(altered["districts"])[d["id"]]["rect"] = Rect2(r.position, Vector2(4, r.size.y))
		_expect_error(altered, "slot fisici insufficienti")
		altered = original.duplicate(true)
		altered["roads"].append(Rect2(r.position, Vector2(2, r.size.y)))
		_expect_error(altered, "fronte stradale assente o ambiguo")
		break


func _expect_error(layout: Dictionary, fragment: String) -> void:
	for error: String in MapData.layout_errors(layout):
		if fragment in error:
			return
	_check(false, "validatore negativo: errore atteso «%s»" % fragment)


# --- Metriche urbane ------------------------------------------------------------

# Copertura del suolo edificabile e integrazione dei lotti lungo i fronti.
# Funziona su v4 e v5: per v4 le metriche di fronte (isolati) restano a 0.
func _metrics(layout: Dictionary) -> Dictionary:
	var gw := int(layout["grid_w"])
	var gh := int(layout["grid_h"])
	var river: Rect2 = layout["river"]
	var road_cells := {}
	for road: Rect2 in layout["roads"]:
		for y in range(int(road.position.y), int(road.end.y)):
			for x in range(int(road.position.x), int(road.end.x)):
				road_cells[y * gw + x] = true
	var water_cells := {}
	for y in range(int(river.position.y), int(river.end.y)):
		for x in range(int(river.position.x), int(river.end.x)):
			water_cells[y * gw + x] = true
	var road_dry := 0
	for c in road_cells:
		if not water_cells.has(c):
			road_dry += 1
	var buildable := float(gw * gh - road_dry - water_cells.size())
	var district_area := 0.0
	var lots: Array = []
	for d: Dictionary in layout["districts"]:
		district_area += d["rect"].size.x * d["rect"].size.y
		lots.append(d["rect"])
	var hq_area := 0.0
	for h: Dictionary in layout["hq_sites"]:
		hq_area += h["rect"].size.x * h["rect"].size.y
		lots.append(h["rect"])
	var block_area := 0.0
	for b: Rect2 in layout["blocks"]:
		block_area += b.size.x * b.size.y
	var road_front := 0
	var touching := 0
	for i in range(lots.size()):
		var r: Rect2 = lots[i]
		if _touches_road(r, layout["roads"]):
			road_front += 1
		for j in range(lots.size()):
			if i != j and _edges_touch(r, lots[j]):
				touching += 1
				break
	var m := {
		"buildable": buildable,
		"built_coverage": (district_area + hq_area + block_area) / buildable,
		"lot_coverage": (district_area + hq_area) / buildable,
		"fabric_coverage": block_area / buildable,
		"road_front_share": float(road_front) / maxf(1.0, float(lots.size())),
		"lot_touch_share": float(touching) / maxf(1.0, float(lots.size())),
		"front_coverage": 0.0,
		"lot_front_coverage": 0.0,
		"front_continuity": 0.0,
		"isolati": 0,
		"avg_isolato_area": 0.0,
		"avg_block_area": block_area / maxf(1.0, float(layout["blocks"].size())),
		"blocks": layout["blocks"].size(),
		"roads": layout["roads"].size(),
	}
	if layout.has("isolati"):
		var isolati: Array = layout["isolati"]
		var iso_area := 0.0
		var total_front := 0.0
		for iso: Dictionary in isolati:
			var r: Rect2 = iso["rect"]
			iso_area += r.size.x * r.size.y
			total_front += _frontage(r, layout["roads"])
		var lot_front := 0.0
		var lot_infos: Array = []
		for r: Rect2 in lots:
			var info := _front_info(r, layout["roads"])
			lot_infos.append(info)
			if not info.is_empty():
				lot_front += info["len"]
		# Tessuto costruito = lotti tipizzati + blocchi decorativi: un fronte e'
		# "coperto" se qualcosa (lotto o tessuto) lo occupa.
		var built_front := lot_front
		var built_infos: Array = lot_infos.duplicate()
		for b: Rect2 in layout["blocks"]:
			var info := _front_info(b, layout["roads"])
			if not info.is_empty():
				built_front += info["len"]
				built_infos.append(info)
		# Integrazione: quanti lotti tipizzati hanno il fronte affiancato (sullo
		# stesso lato strada, senza buchi) da un altro elemento costruito
		# (lotto tipizzato, sede o blocco di tessuto).
		var integrated := 0
		for i in range(lot_infos.size()):
			var a: Dictionary = lot_infos[i]
			if a.is_empty():
				continue
			for j in range(built_infos.size()):
				if j == i:
					continue
				var b: Dictionary = built_infos[j]
				if b.is_empty() or a["side"] != b["side"] or a["line"] != b["line"]:
					continue
				if a["end"] == b["start"] or b["end"] == a["start"]:
					integrated += 1
					break
		m["isolati"] = isolati.size()
		m["avg_isolato_area"] = iso_area / maxf(1.0, float(isolati.size()))
		m["front_coverage"] = minf(1.0, built_front / maxf(1.0, total_front))
		m["lot_front_coverage"] = minf(1.0, lot_front / maxf(1.0, total_front))
		m["front_continuity"] = float(integrated) / maxf(1.0, float(lots.size()))
	return m


func _touches_road(r: Rect2, roads: Array) -> bool:
	for road: Rect2 in roads:
		if MapData._rect_distance(r, road) == 0.0:
			return true
	return false


# Due rettangoli condividono un tratto di lato (allineati e adiacenti).
func _edges_touch(a: Rect2, b: Rect2) -> bool:
	var ox := minf(a.end.x, b.end.x) - maxf(a.position.x, b.position.x)
	var oy := minf(a.end.y, b.end.y) - maxf(a.position.y, b.position.y)
	return (ox > 0.0 and (a.end.y == b.position.y or b.end.y == a.position.y)) \
			or (oy > 0.0 and (a.end.x == b.position.x or b.end.x == a.position.x))


# Lunghezza del perimetro dell'isolato che affaccia su una strada non locale
# (assi, collettori, lungofiume): e' il fronte urbano disponibile.
func _frontage(r: Rect2, roads: Array) -> float:
	var total := 0.0
	for road: Rect2 in roads:
		if maxf(road.size.x, road.size.y) <= Geo.LOCAL_MAX:
			continue
		var horiz := road.size.x > road.size.y
		if horiz:
			if int(road.end.y) == int(r.position.y) and road.position.x <= r.position.x \
					and road.end.x >= r.end.x:
				total += r.size.x
			if int(road.position.y) == int(r.end.y) and road.position.x <= r.position.x \
					and road.end.x >= r.end.x:
				total += r.size.x
		else:
			if int(road.end.x) == int(r.position.x) and road.position.y <= r.position.y \
					and road.end.y >= r.end.y:
				total += r.size.y
			if int(road.position.x) == int(r.end.x) and road.position.y <= r.position.y \
					and road.end.y >= r.end.y:
				total += r.size.y
	return total


# Informazioni sul fronte strada di un lotto (distanza 0, lato collineare):
# {"side": top|bottom|left|right, "line": coordinata fissa del fronte,
#  "start"/"end": estremi lungo il fronte, "len": lunghezza}. {} se assente.
func _front_info(r: Rect2, roads: Array) -> Dictionary:
	for road: Rect2 in roads:
		if MapData._rect_distance(r, road) > 0.0:
			continue
		var horiz := road.size.x > road.size.y
		if horiz:
			if int(r.position.y) == int(road.end.y) and road.position.x <= r.end.x \
					and road.end.x >= r.position.x:
				return {"side": "top", "line": int(r.position.y), "start": r.position.x,
						"end": r.end.x, "len": r.size.x}
			if int(r.end.y) == int(road.position.y) and road.position.x <= r.end.x \
					and road.end.x >= r.position.x:
				return {"side": "bottom", "line": int(r.end.y), "start": r.position.x,
						"end": r.end.x, "len": r.size.x}
		else:
			if int(r.position.x) == int(road.end.x) and road.position.y <= r.end.y \
					and road.end.y >= r.position.y:
				return {"side": "left", "line": int(r.position.x), "start": r.position.y,
						"end": r.end.y, "len": r.size.y}
			if int(r.end.x) == int(road.position.x) and road.position.y <= r.end.y \
					and road.end.y >= r.position.y:
				return {"side": "right", "line": int(r.end.x), "start": r.position.y,
						"end": r.end.y, "len": r.size.y}
	return {}


func _vertical_front(r: Rect2, pad: Rect2, roads: Array) -> bool:
	for road: Rect2 in roads:
		if road.size.x == 2 and (r.position.x == road.end.x or r.end.x == road.position.x) \
				and pad.position.y >= road.position.y and pad.end.y <= road.end.y:
			return true
	return false


# --- Confronto con v4 + schema ASCII ---------------------------------------------

func _compare_v4() -> void:
	for s in [1, 42]:
		var v5 := MapData.layout_for_seed(s, 5)
		var v4 := MapData.layout_for_seed(s, 4)
		var m5 := _metrics(v5)
		var m4 := _metrics(v4)
		print("confronto seme %d:" % s)
		print("  v4: strade=%d blocchi=%d copertura edificato=%.1f%% (concessioni+sedi %.1f%%, tessuto %.1f%%) lotti su strada=%.1f%% lotti a contatto=%.1f%%"
				% [m4["roads"], m4["blocks"], 100.0 * m4["built_coverage"], 100.0 * m4["lot_coverage"],
				100.0 * m4["fabric_coverage"], 100.0 * m4["road_front_share"], 100.0 * m4["lot_touch_share"]])
		print("  v5: strade=%d isolati=%d (area media %.0f tile²) blocchi=%d (area media %.0f tile²) copertura edificato=%.1f%% (concessioni+sedi %.1f%%, tessuto %.1f%%) lotti su strada=%.1f%% lotti a contatto=%.1f%% fronte costruito=%.1f%% (solo lotti %.1f%%) continuità fronte=%.1f%%"
				% [m5["roads"], m5["isolati"], m5["avg_isolato_area"], m5["blocks"], m5["avg_block_area"],
				100.0 * m5["built_coverage"], 100.0 * m5["lot_coverage"], 100.0 * m5["fabric_coverage"],
				100.0 * m5["road_front_share"], 100.0 * m5["lot_touch_share"],
				100.0 * m5["front_coverage"], 100.0 * m5["lot_front_coverage"], 100.0 * m5["front_continuity"]])
		var dir := OS.get_environment("V5_OUT_DIR")
		if dir != "":
			_write_schematic(dir, s, v4, v5)


func _write_schematic(dir: String, s: int, v4: Dictionary, v5: Dictionary) -> void:
	var a := _schematic(v4)
	var b := _schematic(v5)
	var lines := PackedStringArray()
	lines.append("Confronto schematico v4 (sinistra) vs v5 (destra) — seme %d" % s)
	lines.append("Legenda: # strada  ~ fiume  D concessione  H sede  . tessuto decorativo  g isolato verde  (spazio) suolo libero")
	lines.append("v4%s | v5" % " ".repeat(a[0].length()))
	for i in range(a.size()):
		lines.append(a[i] + " | " + b[i])
	var path := "%s/confronto_v5_v4_seme%d.txt" % [dir, s]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines) + "\n")
		f.close()
		print("schema ASCII salvato: ", path)


func _schematic(layout: Dictionary) -> Array:
	var cols := 96
	var rows := 58
	var px := 2
	var py := 4
	var grid: Array = []
	for y in range(rows):
		var line: Array = []
		for x in range(cols):
			line.append(" ")
		grid.append(line)
	if layout.has("isolati"):
		for iso: Dictionary in layout["isolati"]:
			if String(iso["zone"]) == "green":
				_mark(grid, iso["rect"], px, py, "g")
	for b: Rect2 in layout["blocks"]:
		_mark(grid, b, px, py, ".")
	_mark(grid, layout["river"], px, py, "~")
	for road: Rect2 in layout["roads"]:
		_mark(grid, road, px, py, "#")
	for d: Dictionary in layout["districts"]:
		_mark(grid, d["rect"], px, py, "D")
	for h: Dictionary in layout["hq_sites"]:
		_mark(grid, h["rect"], px, py, "H")
	var out: Array = []
	for y in range(rows):
		var row := PackedStringArray()
		for x in range(cols):
			row.append(String(grid[y][x]))
		out.append("".join(row))
	return out


# Marca le celle dello schema ASCII coperte dal rettangolo (basta 1 cella
# toccata, cosi' strade larghe 2 tile e lotti piccoli restano visibili).
func _mark(grid: Array, rect: Rect2, px: int, py: int, ch: String) -> void:
	var cols: int = (grid[0] as Array).size()
	var rows: int = grid.size()
	var x0 := clampi(int(floor(rect.position.x / float(px))), 0, cols - 1)
	var x1 := clampi(int(ceil(rect.end.x / float(px))) - 1, 0, cols - 1)
	var y0 := clampi(int(floor(rect.position.y / float(py))), 0, rows - 1)
	var y1 := clampi(int(ceil(rect.end.y / float(py))) - 1, 0, rows - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			grid[y][x] = ch


# --- Utility ----------------------------------------------------------------------

func _catalog_districts() -> Dictionary:
	var out := {}
	for d: Dictionary in MapData.DISTRICTS_V2 + MapData.DISTRICTS_V3_NEW:
		out[String(d["id"])] = {"name": String(d["name"]), "color": d["color"]}
	return out


func _catalog_sites() -> Dictionary:
	var out := {}
	for s: Dictionary in MapData.HQ_SITES_V2 + MapData.HQ_SITES_V3_NEW:
		out[String(s["id"])] = {"name": String(s["name"])}
	return out


func _by_id(entries: Array) -> Dictionary:
	var out := {}
	for entry: Dictionary in entries:
		out[entry["id"]] = entry
	return out


func _lot_geometry(layout: Dictionary) -> String:
	var rects: Array = []
	for d: Dictionary in layout["districts"]:
		rects.append(d["rect"])
	for h: Dictionary in layout["hq_sites"]:
		rects.append(h["rect"])
	return _rect_signature(rects)


func _iso_signature(isolati: Array) -> String:
	var parts := PackedStringArray()
	for iso: Dictionary in isolati:
		parts.append("%s|%s" % [str(iso["rect"]), String(iso["zone"])])
	parts.sort()
	return "|".join(parts)


func _rect_signature(rects: Array) -> String:
	var parts := PackedStringArray()
	for r: Rect2 in rects:
		parts.append(str(r))
	parts.sort()
	return "|".join(parts)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: ", message)
