extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del badge avviso distributore (issue #6):
# CityMap.machine_alert_rect deve ancorare il badge ("Scorte basse", "Vuoto",
# "Guasto") al PROPRIO lotto, sul lato del pad rivolto alla strada, senza mai
# sconfinare sui lotti vicini.
# Eseguire con:
#   godot --headless --path . --script tools/test_avvisi_mappa.gd
# Esce con codice 1 se qualche asserzione fallisce.
# Nessuna scena/rendering: si carica solo lo script CityMap per chiamare la
# funzione statica pura machine_alert_rect.
# ---------------------------------------------------------------------------

const CityMapScript := preload("res://src/map/CityMap.gd")
const TESTI := ["Scorte basse", "Vuoto", "Guasto"]
const FONT_SIZE := 12.0
const GAP := 2.0
const MARGINE := 2.0
const ALTEZZA_BADGE := 18.0
const PADDING_TEST0 := 17.0  # 12 sinistra + 5 destra

var _failures := 0


func _init() -> void:
	print("=== Test avvisi mappa ===")
	var layout_v2 := MapData.layout_for_seed(0, 2)
	var layout_v1 := MapData.layout_for_seed(0, 1)
	var layout_v3 := MapData.layout_for_seed(0, 3)
	_test_layout("v2", layout_v2)
	_test_layout("legacy", layout_v1)
	_test_layout("v3", layout_v3)
	_test_larghezza_minima()
	_test_lati_sintetici()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


func _test_layout(nome: String, layout: Dictionary) -> void:
	print("-- %s: badge ancorato al proprio lotto --" % nome)
	var font := ThemeDB.fallback_font
	var districts: Array = layout["districts"]
	var wv := int(layout["world_version"])
	var expected_count := 6
	if wv == 2:
		expected_count = 48
	elif wv == 3:
		expected_count = 72
	check(districts.size() == expected_count, "%s: avvisi verificati per tutti i %d lotti" % [nome, expected_count])
	var problemi_totali := 0
	var controlli := 0
	for d in districts:
		var id := String(d["id"])
		var lot := Rect2(d["rect"].position * float(MapData.TILE), d["rect"].size * float(MapData.TILE))
		var pad := MapData.pad_for_in(layout, d)
		pad = Rect2(pad.position * float(MapData.TILE), pad.size * float(MapData.TILE))
		var lato := _lato_pad(pad, lot)
		for testo in TESTI:
			controlli += 1
			var text_size := font.get_string_size(testo, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var badge := CityMapScript.machine_alert_rect(pad, lot, text_size)
			var w := text_size.x + PADDING_TEST0
			var h := ALTEZZA_BADGE
			var err := ""
			# Dimensioni attese.
			if absf(badge.size.x - w) > 0.01 or absf(badge.size.y - h) > 0.01:
				err += " dimensione %s (attesa %.1fx%.1f);" % [str(badge.size), w, h]
			# Nessuna sovrapposizione stretta con quartieri o lotti sede.
			for other in districts + layout.get("hq_sites", []):
				if String(other["id"]) == id:
					continue
				var olot := Rect2(other["rect"].position * float(MapData.TILE), other["rect"].size * float(MapData.TILE))
				if _strict_overlap(badge, olot):
					err += " sovrapposto a '%s';" % String(other["id"])
			# Allineato dentro il proprio lotto (2 px di margine).
			var margine_ok_x := lot.size.x >= w + MARGINE * 2.0
			var margine_ok_y := lot.size.y >= h + MARGINE * 2.0
			if lato == "top" or lato == "bottom":
				if margine_ok_x and (badge.position.x < lot.position.x + MARGINE - 0.01 \
						or badge.end.x > lot.end.x - MARGINE + 0.01):
					err += " fuori dal lotto in x (badge %.1f..%.1f, lotto %.1f..%.1f);" \
							% [badge.position.x, badge.end.x, lot.position.x, lot.end.x]
			else:
				if margine_ok_y and (badge.position.y < lot.position.y + MARGINE - 0.01 \
						or badge.end.y > lot.end.y - MARGINE + 0.01):
					err += " fuori dal lotto in y;"
			# Adiacenza al pad (gap 2 px) sul lato strada + centratura asse pad.
			var center := pad.get_center()
			if lato == "top":
				if absf(badge.end.y - (pad.position.y - GAP)) > 0.01:
					err += " non adiacente sopra il pad (end.y %.2f vs %.2f);" % [badge.end.y, pad.position.y - GAP]
				if _non_clampato(center.x - w / 2.0, lot.position.x + MARGINE, lot.end.x - MARGINE - w) \
						and absf(badge.get_center().x - center.x) > 1.0:
					err += " non centrato sul pad (dx %.2f);" % (badge.get_center().x - center.x)
			elif lato == "bottom":
				if absf(badge.position.y - (pad.end.y + GAP)) > 0.01:
					err += " non adiacente sotto il pad;"
				if _non_clampato(center.x - w / 2.0, lot.position.x + MARGINE, lot.end.x - MARGINE - w) \
						and absf(badge.get_center().x - center.x) > 1.0:
					err += " non centrato sul pad (dx %.2f);" % (badge.get_center().x - center.x)
			elif lato == "left":
				if absf(badge.end.x - (pad.position.x - GAP)) > 0.01:
					err += " non adiacente a sinistra del pad;"
				if _non_clampato(center.y - h / 2.0, lot.position.y + MARGINE, lot.end.y - MARGINE - h) \
						and absf(badge.get_center().y - center.y) > 1.0:
					err += " non centrato sul pad (dy %.2f);" % (badge.get_center().y - center.y)
			elif lato == "right":
				if absf(badge.position.x - (pad.end.x + GAP)) > 0.01:
					err += " non adiacente a destra del pad;"
				if _non_clampato(center.y - h / 2.0, lot.position.y + MARGINE, lot.end.y - MARGINE - h) \
						and absf(badge.get_center().y - center.y) > 1.0:
					err += " non centrato sul pad (dy %.2f);" % (badge.get_center().y - center.y)
			if not err.is_empty():
				problemi_totali += 1
				if problemi_totali <= 8:
					print("  FAIL  %s/%s/%s:%s" % [nome, id, testo, err])
	check(problemi_totali == 0,
			"%s: %d badge controllati (%d quartieri × %d testi), %d problemi" \
			% [nome, controlli, districts.size(), TESTI.size(), problemi_totali])


func _test_larghezza_minima() -> void:
	print("-- Larghezza: 'Scorte basse' sta nel lotto più stretto (6 tile = 96 px) --")
	var font := ThemeDB.fallback_font
	var ts := font.get_string_size("Scorte basse", HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var w := ts.x + PADDING_TEST0
	check(ts.x > 0.0, "fallback font misura 'Scorte basse' (%.1f x %.1f)" % [ts.x, ts.y])
	check(w <= 92.0, "w = %.1f + 17 = %.1f ≤ 92 px (96 - 2*2)" % [ts.x, w])
	# Lotti stretti v2: un esempio storico e uno di ciascuna fascia nuova.
	var layout := MapData.layout_for_seed(0, 2)
	for d in layout["districts"]:
		if String(d["id"]) not in ["park", "theater", "fish_market"]:
			continue
		var lot := Rect2(d["rect"].position * float(MapData.TILE), d["rect"].size * float(MapData.TILE))
		var pad := MapData.pad_for_in(layout, d)
		pad = Rect2(pad.position * float(MapData.TILE), pad.size * float(MapData.TILE))
		var badge := CityMapScript.machine_alert_rect(pad, lot, ts)
		check(badge.size.x <= lot.size.x - MARGINE * 2.0 + 0.01,
				"%s 6 tile: badge %.1f px ≤ %.1f px utili" % [d["id"], badge.size.x, lot.size.x - MARGINE * 2.0])


# Difensivo: pad su bordo sinistro/destro (non presenti nei layout attuali) e
# lotti più stretti del badge (centratura senza clamp).
func _test_lati_sintetici() -> void:
	print("-- Lati sintetici: left/right e lotto troppo stretto --")
	var ts := Vector2(73, 17)
	var lot := Rect2(320, 320, 192, 128)  # 12×8 tile
	var pad := Rect2(320, 380, 48, 32)   # sul bordo sinistro
	var b := CityMapScript.machine_alert_rect(pad, lot, ts)
	check(absf(b.end.x - (pad.position.x - GAP)) <= 0.01,
			"left: adiacente a sinistra del pad (end.x %.1f)" % b.end.x)
	check(absf(b.get_center().y - pad.get_center().y) <= 1.0,
			"left: centrato sull'asse del pad (dy %.2f)" % (b.get_center().y - pad.get_center().y))
	pad = Rect2(464, 380, 48, 32)  # sul bordo destro (lot.end.x = 512)
	b = CityMapScript.machine_alert_rect(pad, lot, ts)
	check(absf(b.position.x - (pad.end.x + GAP)) <= 0.01,
			"right: adiacente a destra del pad (pos.x %.1f)" % b.position.x)
	check(absf(b.get_center().y - pad.get_center().y) <= 1.0,
			"right: centrato sull'asse del pad")
	# Lotto largo 60 px (< w + 4): centra sul pad senza clamp.
	var narrow := Rect2(100, 100, 60, 80)
	var npad := Rect2(120, 100, 48, 32)  # top
	var nb := CityMapScript.machine_alert_rect(npad, narrow, Vector2(40, 17))
	check(absf(nb.get_center().x - npad.get_center().x) <= 1.0,
			"lotto stretto: badge centrato sul pad senza clamp")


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


func _non_clampato(val: float, lo: float, hi: float) -> bool:
	return val >= lo - 0.01 and val <= hi + 0.01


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
