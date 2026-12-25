extends SceneTree

# ---------------------------------------------------------------------------
# Test headless degli slot multipli per lotto e del badge aggregato
# (issue #11).
# Eseguire con:
#   godot --headless --path . --script tools/test_slot_mappa.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Nessuna dipendenza da GameState/Main: usa solo MapData/GameData e le
# funzioni statiche pure di CityMap (machine_alert_text, machine_alert_rect).
# Copre:
#  1. pads_for_in(layout, d, 1) == [pad_for_in(layout, d)] su v2 e legacy,
#     per più semi (0,1,2) — bit-identico.
#  2. v2: per ogni quartiere, count = max_machines della locazione GameData
#     (o 1): pad 3×2 dentro il lotto (tolleranza 1e-4), senza sovrapposizioni
#     strette tra slot dello stesso lotto né con gli altri quartieri.
#  3. GameData: ogni max_machines è fra 2 e max_slots_for_in(layout_v2, d).
#  4. Legacy: count = max_machines (o 1), pad dentro il lotto e non
#     sovrapposti.
#  5. CityMap.machine_alert_text: stato singolo, priorità Guasto > Vuoto >
#     Scorte basse, combinazioni e ordine delle macchine.
#  6. Badge con machine_alert_rect sul primo slot di un lotto v2 multi-slot:
#     dimensione attesa, non invade i lotti vicini (stessa logica di
#     test_avvisi_mappa.gd).
# ---------------------------------------------------------------------------

const CityMapScript := preload("res://src/map/CityMap.gd")
const TOLL := 0.0001
const FONT_SIZE := 12.0
const PADDING_TEST0 := 17.0  # 12 sinistra + 5 destra
const ALTEZZA_BADGE := 18.0
const GAP := 2.0
const MARGINE := 2.0
const TESTI := ["Scorte basse", "Vuoto", "Guasto"]

var _failures := 0


func _init() -> void:
	print("=== Test slot mappa ===")
	_test_pads_count1()
	_test_v2_slots()
	_test_equilibrio_gamedata()
	_test_legacy_slots()
	_test_alert_text()
	_test_badge_slot_multipli()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


# --- 1. count = 1 bit-identico a pad_for_in ----------------------------------

func _test_pads_count1() -> void:
	print("-- pads_for_in(..., 1) == [pad_for_in] (v2 e legacy, semi 0/1/2) --")
	var problemi := 0
	var controlli := 0
	for s in [0, 1, 2]:
		var layout_v2 := MapData.layout_for_seed(s, 2)
		for d in layout_v2["districts"]:
			controlli += 1
			var single := MapData.pad_for_in(layout_v2, d)
			var pads: Array = MapData.pads_for_in(layout_v2, d, 1)
			if pads.size() != 1 or typeof(pads[0]) != TYPE_RECT2 or pads[0] != single:
				problemi += 1
				if problemi <= 8:
					print("  FAIL  v2 seme %d '%s': %s vs [%s]" \
							% [s, String(d["id"]), str(pads), str(single)])
	for s in [0, 1, 2]:
		var layout_v1 := MapData.layout_for_seed(s, 1)
		for d in layout_v1["districts"]:
			controlli += 1
			var single1 := MapData.pad_for_in(layout_v1, d)
			var pads1: Array = MapData.pads_for_in(layout_v1, d, 1)
			if pads1.size() != 1 or typeof(pads1[0]) != TYPE_RECT2 or pads1[0] != single1:
				problemi += 1
				if problemi <= 8:
					print("  FAIL  legacy seme %d '%s': %s vs [%s]" \
							% [s, String(d["id"]), str(pads1), str(single1)])
	check(problemi == 0, "count=1 bit-identico a pad_for_in su %d controlli (%d problemi)" \
			% [controlli, problemi])
	# Difese: distretto vuoto / rete vuota → [] e max slot 0.
	var v2 := MapData.layout_for_seed(0, 2)
	var d0: Dictionary = v2["districts"][0]
	check(MapData.pads_for_in(v2, {}, 2).is_empty(), "distretto vuoto: pads_for_in → []")
	check(MapData.pads_for_in({"roads": [], "districts": []}, d0, 2).is_empty(),
			"rete vuota: pads_for_in → []")
	check(MapData.max_slots_for_in(v2, {}) == 0, "distretto vuoto: max_slots_for_in == 0")
	check(MapData.max_slots_for_in({"roads": [], "districts": []}, d0) == 0,
			"rete vuota: max_slots_for_in == 0")


# --- 2. Slot multipli v2 -----------------------------------------------------

func _test_v2_slots() -> void:
	print("-- v2: slot multipli di ogni quartiere (count = max_machines) --")
	var layout := MapData.layout_for_seed(0, 2)
	var max_by_id := _gamedata_max_machines()
	var districts: Array = layout["districts"]
	check(districts.size() == 48, "v2: slot verificati per tutte le 48 locazioni")
	check(layout["hq_sites"].size() == 8, "v2: controllo interferenze con tutti gli otto lotti sede")
	var problemi := 0
	var controlli := 0
	for d in districts:
		var id := String(d["id"])
		var lot: Rect2 = d["rect"]
		var count := int(max_by_id.get(id, 1))
		var max_slots := MapData.max_slots_for_in(layout, d)
		var pads: Array = MapData.pads_for_in(layout, d, count)
		controlli += 1
		if pads.size() != count or count > max_slots:
			problemi += 1
			if problemi <= 8:
				print("  FAIL  v2 '%s': %d pad per count %d (max %d)" \
						% [id, pads.size(), count, max_slots])
		for i in range(pads.size()):
			var pad: Rect2 = pads[i]
			if absf(pad.size.x - 3.0) > TOLL or absf(pad.size.y - 2.0) > TOLL:
				problemi += 1
				if problemi <= 8:
					print("  FAIL  v2 '%s' pad %d: size %s != 3×2" % [id, i, str(pad.size)])
			if pad.position.x < lot.position.x - TOLL or pad.position.y < lot.position.y - TOLL \
					or pad.end.x > lot.end.x + TOLL or pad.end.y > lot.end.y + TOLL:
				problemi += 1
				if problemi <= 8:
					print("  FAIL  v2 '%s' pad %d fuori dal lotto: %s vs %s" \
							% [id, i, str(pad), str(lot)])
			# Nessuna sovrapposizione stretta con gli altri slot dello stesso lotto.
			for j in range(i + 1, pads.size()):
				if _strict_overlap(pad, pads[j]):
					problemi += 1
					if problemi <= 8:
						print("  FAIL  v2 '%s': pad %d e %d sovrapposti" % [id, i, j])
			# Nessuna sovrapposizione stretta con altri quartieri o lotti sede.
			for other in districts + layout["hq_sites"]:
				if String(other["id"]) == id:
					continue
				if _strict_overlap(pad, other["rect"]):
					problemi += 1
					if problemi <= 8:
						print("  FAIL  v2 '%s' pad %d invade il lotto '%s'" \
								% [id, i, String(other["id"])])
	check(problemi == 0, "v2: %d quartieri, pad validi dentro lotto e senza overlap (%d problemi)" \
			% [controlli, problemi])


# --- 3. Equilibrio GameData / slot fisici ------------------------------------

func _test_equilibrio_gamedata() -> void:
	print("-- GameData: 2 ≤ max_machines ≤ max_slots_for_in(layout_v2) --")
	var layout := MapData.layout_for_seed(0, 2)
	var districts := {}
	for d in layout["districts"]:
		districts[String(d["id"])] = d
	var problemi := 0
	var controlli := 0
	var tutte_le_loc: Array = []
	for loc in GameData.LOCATIONS:
		tutte_le_loc.append(loc)
	for loc in GameData.EXPANDED_LOCATIONS:
		tutte_le_loc.append(loc)
	for loc in tutte_le_loc:
		controlli += 1
		var id := String(loc["id"])
		var mm := int(loc.get("max_machines", 0))
		var d: Dictionary = districts.get(id, {})
		if d.is_empty():
			problemi += 1
			if problemi <= 8:
				print("  FAIL  '%s': nessun quartiere nel layout v2" % id)
			continue
		var ms := MapData.max_slots_for_in(layout, d)
		if mm < 2 or mm > ms:
			problemi += 1
			if problemi <= 8:
				print("  FAIL  '%s': max_machines %d non in [2, %d]" % [id, mm, ms])
		# Verifica anche la formula fisica del layout v2 (strade orizzontali):
		# floor(larghezza / 3), minimo 1.
		var expected := maxi(1, floori(d["rect"].size.x / 3.0))
		if ms != expected:
			problemi += 1
			if problemi <= 8:
				print("  FAIL  '%s': max_slots %d != atteso %d" % [id, ms, expected])
	check(problemi == 0, "GameData: %d locazioni con max_machines coerente (%d problemi)" \
			% [controlli, problemi])


# --- 4. Slot legacy ----------------------------------------------------------

func _test_legacy_slots() -> void:
	print("-- legacy: slot multipli dentro i lotti, senza sovrapposizioni --")
	var layout := MapData.layout_for_seed(0, 1)
	var max_by_id := _gamedata_max_machines()
	var districts: Array = layout["districts"]
	var problemi := 0
	var controlli := 0
	for d in districts:
		var id := String(d["id"])
		var lot: Rect2 = d["rect"]
		var count := int(max_by_id.get(id, 1))
		var pads: Array = MapData.pads_for_in(layout, d, count)
		controlli += 1
		if pads.is_empty() or pads.size() > count:
			problemi += 1
			if problemi <= 8:
				print("  FAIL  legacy '%s': %d pad per count %d" % [id, pads.size(), count])
		for i in range(pads.size()):
			var pad: Rect2 = pads[i]
			if absf(pad.size.x - 3.0) > TOLL or absf(pad.size.y - 2.0) > TOLL:
				problemi += 1
				if problemi <= 8:
					print("  FAIL  legacy '%s' pad %d: size %s != 3×2" % [id, i, str(pad.size)])
			if pad.position.x < lot.position.x - TOLL or pad.position.y < lot.position.y - TOLL \
					or pad.end.x > lot.end.x + TOLL or pad.end.y > lot.end.y + TOLL:
				problemi += 1
				if problemi <= 8:
					print("  FAIL  legacy '%s' pad %d fuori dal lotto: %s vs %s" \
							% [id, i, str(pad), str(lot)])
			for j in range(i + 1, pads.size()):
				if _strict_overlap(pad, pads[j]):
					problemi += 1
					if problemi <= 8:
						print("  FAIL  legacy '%s': pad %d e %d sovrapposti" % [id, i, j])
			for other in districts:
				if String(other["id"]) == id:
					continue
				if _strict_overlap(pad, other["rect"]):
					problemi += 1
					if problemi <= 8:
						print("  FAIL  legacy '%s' pad %d invade il quartiere '%s'" \
								% [id, i, String(other["id"])])
	check(problemi == 0, "legacy: %d quartieri, pad validi dentro lotto e senza overlap (%d problemi)" \
			% [controlli, problemi])


# --- 5. machine_alert_text ---------------------------------------------------

func _test_alert_text() -> void:
	print("-- CityMap.machine_alert_text: stati e priorità --")
	var piena := GameData.MACHINE_CAPACITY
	var ok := _m(piena)
	var guasto := _m(piena, true)
	var vuota := _m(0)
	var bassa1 := _m(1)
	var bassa10 := _m(10)
	_check_alert("[]", [], "")
	_check_alert("[ok]", [ok], "")
	_check_alert("[guasto]", [guasto], "Guasto")
	_check_alert("[vuoto]", [vuota], "Vuoto")
	_check_alert("[scorte basse 1]", [bassa1], "Scorte basse")
	_check_alert("[scorte basse 10]", [bassa10], "Scorte basse")
	_check_alert("rotta+vuota", [_m(0, true), vuota], "Guasto")
	_check_alert("vuota+rotta (ordine invertito)", [vuota, _m(0, true)], "Guasto")
	_check_alert("rotta+scorte basse", [_m(5, true), _m(5)], "Guasto")
	_check_alert("scorte basse+rotta (ordine invertito)", [_m(5), _m(5, true)], "Guasto")
	_check_alert("vuota+scorte basse", [vuota, _m(5)], "Vuoto")
	_check_alert("scorte basse+vuota (ordine invertito)", [_m(5), vuota], "Vuoto")
	_check_alert("scorte basse+piena", [_m(10), _m(piena)], "Scorte basse")
	_check_alert("piena+scorte basse (ordine invertito)", [_m(piena), _m(10)], "Scorte basse")
	_check_alert("[piena, piena]", [_m(piena), _m(piena)], "")


func _check_alert(nome: String, machines: Array, atteso: String) -> void:
	var got := CityMapScript.machine_alert_text(machines)
	check(got == atteso, "%s → '%s' (atteso '%s')" % [nome, got, atteso])


func _m(stock: int, broken: bool = false) -> Dictionary:
	return {
		"product_id": "water",
		"stock": stock,
		"price": 1.0,
		"condition": 100.0,
		"broken": broken,
	}


# --- 6. Badge sul primo slot per lotti v2 multi-slot -------------------------

func _test_badge_slot_multipli() -> void:
	print("-- v2 multi-slot: badge sul primo pad non invade i lotti vicini --")
	var layout := MapData.layout_for_seed(0, 2)
	var font := ThemeDB.fallback_font
	var max_by_id := _gamedata_max_machines()
	var districts: Array = layout["districts"]
	var problemi := 0
	var controlli := 0
	for d in districts:
		var id := String(d["id"])
		var lot := Rect2(d["rect"].position * float(MapData.TILE), d["rect"].size * float(MapData.TILE))
		var count := int(max_by_id.get(id, 1))
		var pads := MapData.pads_for_in(layout, d, count)
		if pads.is_empty():
			problemi += 1
			continue
		var pad: Rect2 = pads[0]
		pad = Rect2(pad.position * float(MapData.TILE), pad.size * float(MapData.TILE))
		var lato := _lato_pad(pad, lot)
		for testo in TESTI:
			controlli += 1
			var text_size := font.get_string_size(testo, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var badge := CityMapScript.machine_alert_rect(pad, lot, text_size)
			var w := text_size.x + PADDING_TEST0
			var h := ALTEZZA_BADGE
			var err := ""
			if absf(badge.size.x - w) > 0.01 or absf(badge.size.y - h) > 0.01:
				err += " dimensione %s (attesa %.1fx%.1f);" % [str(badge.size), w, h]
			# Nessuna sovrapposizione STRETTA con un altro quartiere.
			for other in districts:
				if String(other["id"]) == id:
					continue
				var olot := Rect2(other["rect"].position * float(MapData.TILE),
						other["rect"].size * float(MapData.TILE))
				if _strict_overlap(badge, olot):
					err += " sovrapposto a '%s';" % String(other["id"])
			# Allineato dentro il proprio lotto (2 px di margine) quando il
			# testo ci sta, come in test_avvisi_mappa.gd.
			var margine_ok_x := lot.size.x >= w + MARGINE * 2.0
			if (lato == "top" or lato == "bottom") and margine_ok_x \
					and (badge.position.x < lot.position.x + MARGINE - 0.01 \
					or badge.end.x > lot.end.x - MARGINE + 0.01):
				err += " fuori dal lotto in x;"
			# Adiacenza al pad sul lato strada.
			if lato == "top" and absf(badge.end.y - (pad.position.y - GAP)) > 0.01:
				err += " non adiacente sopra il pad;"
			if lato == "bottom" and absf(badge.position.y - (pad.end.y + GAP)) > 0.01:
				err += " non adiacente sotto il pad;"
			if not err.is_empty():
				problemi += 1
				if problemi <= 8:
					print("  FAIL  v2/%s/%s:%s" % [id, testo, err])
	check(problemi == 0,
			"v2 multi-slot: %d badge controllati (%d quartieri × %d testi), %d problemi" \
			% [controlli, districts.size(), TESTI.size(), problemi])


# --- Helper ------------------------------------------------------------------

func _gamedata_max_machines() -> Dictionary:
	var out := {}
	for loc in GameData.LOCATIONS:
		out[String(loc["id"])] = int(loc.get("max_machines", 1))
	for loc in GameData.EXPANDED_LOCATIONS:
		out[String(loc["id"])] = int(loc.get("max_machines", 1))
	return out


func _lato_pad(pad: Rect2, lot: Rect2) -> String:
	if pad.position.y <= lot.position.y + 0.5:
		return "top"
	if pad.end.y >= lot.end.y - 0.5:
		return "bottom"
	if pad.position.x <= lot.position.x + 0.5:
		return "left"
	if pad.end.x >= lot.end.x - 0.5:
		return "right"
	return ""


# Sovrapposizione STRETTA: il solo contatto sul bordo non conta.
func _strict_overlap(a: Rect2, b: Rect2) -> bool:
	return a.position.x < b.end.x and b.position.x < a.end.x \
			and a.position.y < b.end.y and b.position.y < a.end.y


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  " + msg)
	else:
		_failures += 1
		print("  FAIL " + msg)
