extends SceneTree

# ---------------------------------------------------------------------------
# Test headless della generazione deterministica dei layout di mappa (v0.5.0).
# Eseguire con:
#   godot --headless --path . -s tools/test_layout.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre:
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
# ---------------------------------------------------------------------------

var _failures := 0


func _init() -> void:
	print("=== Test layout ===")
	_test_seme_zero_legacy()
	_test_determinismo()
	_test_validita_50_semi()
	_test_varieta()
	_test_validatore_negativo()
	_test_pad_legacy()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


# --- Scenari ----------------------------------------------------------------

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
func _signature(layout: Dictionary) -> String:
	var parts: PackedStringArray = []
	for r in layout["roads"]:
		parts.append("R%.0f,%.0f,%.0f,%.0f" % [r.position.x, r.position.y, r.size.x, r.size.y])
	for d in layout["districts"]:
		var rect: Rect2 = d["rect"]
		parts.append("D%s:%.0f,%.0f,%.0f,%.0f#%s" % [String(d["id"]),
				rect.position.x, rect.position.y, rect.size.x, rect.size.y,
				String(d["color"].to_html())])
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
