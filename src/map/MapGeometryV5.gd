# ---------------------------------------------------------------------------
# MapGeometryV5 — geometria procedurale di mappa v5.
#
# Pipeline esplicita, in ordine (ogni fase e' una funzione statica separata);
# molti spunti dalle attivita/densita alla SimCity (zone RCI, isolati piu
# piccoli, fronti continui, centro compatto, industria lungo il fiume):
#   1. terreno      _terrain: fiume (acqua non edificabile) e due sponde;
#   2. viario       _road_network: gerarchia assi (avenue, ponti) > viali e
#                   collettori (orizzontali a tutta larghezza) > strade locali
#                   (stub corti); definisce gli isolati (rettangoli liberi);
#   3. vocazioni    _vocations: ogni isolato riceve una vocazione d'uso
#                   (commercial/residential/industrial/green) PRIMA della
#                   lottizzazione — guida forme e densita, NON predetermina
#                   i singoli id concessione;
#   4. parcelle     _parcellate: lotti ANONIMI con fronte stradale, misura e
#                   accesso, senza id;
#   5. tipizzazione _typify: assegna i 12 lotti sede e i 72 id concessione alle
#                   parcelle per capacita/fronte (2-4 distributori), con
#                   casualita vincolata (affinita di zona soft, niente id
#                   predeterminati);
#   6. tessuto      _tessuto: riempie i vuoti degli isolati con tessuto
#                   decorativo coerente per zona (stile unico, nessun
#                   edificio che evolve nel tempo).
#
# Contratto del layout restituito (compatibile col renderer esistente):
#   "roads", "districts", "river", "bridges", "blocks", "hq_sites",
#   "grid_w"/"grid_h"/"world_w"/"world_h", "world_version": 5.
# Chiavi aggiuntive per il tessuto urbano e le vocazioni:
#   "isolati":     Array di {rect: Rect2, zone: String} — gli isolati con la
#                  loro vocazione;
#   "block_zones": Array di String parallelo a "blocks" — zona del tessuto;
#   ogni voce di "districts"/"hq_sites" porta anche "zone" (isolato d'origine).
#
# Il modulo NON ha class_name: MapData lo carica per percorso (load) dentro
# layout_for_seed/layout_errors per evitare riferimenti ciclici; i test lo
# caricano con preload per percorso. Tutti i RNG sono seminati dal seme del
# mondo (determinismo).
# ---------------------------------------------------------------------------
extends RefCounted

# Margini e misure (in tile, griglia 192x232 come v3/v4).
const BAND_MIN := 12                # altezza minima di un isolato (banda)
const BAND_MAX := 30                # altezza massima di un isolato
const BAND_JITTER := 3              # jitter delle altezze di banda
const TALL_BAND := 18               # altezza che permette file frontale + retrostante
const AV_MIN := 4                   # numero minimo di assi verticali (avenue)
const AV_MAX := 6                   # numero massimo di assi verticali
const COL_MIN := 14                 # larghezza minima di una colonna fra gli assi
const COL_MAX := 46                 # larghezza massima di una colonna
const LOCAL_MIN := 4                # lunghezza minima di una strada locale
const LOCAL_MAX := 11               # lunghezza massima (classe "vicolo/locali")
const SEG_MIN := 5                  # ampiezza minima di un segmento di fronte
const STRIP_MIN := 4                # profondita minima di una striscia fronte-asse
const STRIP_MAX := 6                # profondita massima di una striscia fronte-asse
const RIVER_Y_MIN := 76             # posizione del fiume (riga superiore)
const RIVER_Y_MAX := 92
const RIVER_H_MIN := 6              # spessore del fiume
const RIVER_H_MAX := 9

# Parametri per zona (simcity-style RCI + verde): profondita lotti (d0/d1),
# ampiezza tipica dei segmenti di fronte (seg) e dimensione del tessuto
# decorativo (bw/bh = min/max). "green" non ha parcelle.
const ZONE := {
	"commercial": {"d0": 6, "d1": 10, "seg": 11, "bw0": 6, "bw1": 14, "bh0": 5, "bh1": 9},
	"residential": {"d0": 5, "d1": 8, "seg": 9, "bw0": 4, "bw1": 7, "bh0": 4, "bh1": 6},
	"industrial": {"d0": 7, "d1": 10, "seg": 14, "bw0": 8, "bw1": 14, "bh0": 6, "bh1": 9},
	"green": {"d0": 0, "d1": 0, "seg": 0, "bw0": 6, "bw1": 12, "bh0": 5, "bh1": 10},
}

# Affinita di zona SOFT per la tipizzazione: gli id con queste voci preferiscono
# parcelle nella zona omonima se disponibili (la capacita resta il vincolo
# duro; l'affinita e' solo un suggerimento di uso del suolo). Gli altri id
# (civici/residenziali) preferiscono il residenziale.
const INDUSTRIAL_IDS := ["factory", "harbor", "fish_market", "workshop", "brewery",
		"tram_depot", "logistics_hub", "data_center", "solar_farm", "print_shop", "airport"]
const COMMERCIAL_IDS := ["station", "metro", "mall", "supermarket", "market",
		"cinema", "theater", "nightclub", "bowling", "arcade", "live_club",
		"food_hall", "bookstore", "electronics", "office", "coworking",
		"museum", "gallery", "hostel", "hotel", "marina", "water_park",
		"skate_park", "business_park"]


# Generatore publique: stesso seme => stesso layout, sempre. Se la
# tipizzazione non riesce a piazzare tutti gli 84 id (nessuna parcella con
# capacita sufficiente per qualche contratto), si riprova la geometria
# intera con un seme derivato: il risultato resta deterministico.
static func generate(seed: int) -> Dictionary:
	for attempt in range(8):
		var candidate := _build(seed + attempt * 1000003)
		if _feasible(candidate) and layout_errors(candidate).is_empty():
			return candidate
	# Non consegnare mai l'ultimo tentativo incompleto. Il layout di
	# emergenza (seme 0) è coperto dalla suite per ogni modifica al generatore.
	push_warning("Mappa v5: tentativi esauriti per il seme %d; uso il layout di riserva." % seed)
	return _build(0)


static func _build(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var river := _terrain(rng)
	var net := _road_network(rng, river)
	var roads: Array = net["roads"]
	var isolati := _isolati(net["columns"], net["banks"])
	_vocations(rng, isolati, river)
	_locals(rng, roads, isolati)
	var extras: Array = []
	var parcels := _parcellate(rng, isolati, roads, extras)
	var districts: Array = []
	var hq_sites: Array = []
	_typify(rng, parcels, districts, hq_sites, extras)
	var placed: Array = []
	for d: Dictionary in districts:
		placed.append(d["rect"])
	for s: Dictionary in hq_sites:
		placed.append(s["rect"])
	var blocks: Array = []
	var block_zones: Array = []
	_tessuto(rng, river, isolati, roads, placed, extras, blocks, block_zones)
	return {
		"roads": roads, "districts": districts, "river": river,
		"bridges": net["bridges"], "blocks": blocks, "hq_sites": hq_sites,
		"grid_w": MapData.GRID_W3, "grid_h": MapData.GRID_H3,
		"world_w": MapData.WORLD_W3, "world_h": MapData.WORLD_H3,
		"world_version": 5,
		"isolati": isolati, "block_zones": block_zones,
	}


# Fattibilita minima del build: i 72 id concessione e i 12 lotti sede devono
# essere tutti piazzati (la validita strutturale la verifica layout_errors).
static func _feasible(layout: Dictionary) -> bool:
	return layout["districts"].size() == 72 and layout["hq_sites"].size() == 12


# --- Fase 1: terreno ----------------------------------------------------------

# Fiume a tutta larghezza con due sponde (come v3/v4): acqua non edificabile,
# attraversato solo dagli assi verticali (i ponti).
static func _terrain(rng: RandomNumberGenerator) -> Rect2:
	var y := rng.randi_range(RIVER_Y_MIN, RIVER_Y_MAX)
	var h := rng.randi_range(RIVER_H_MIN, RIVER_H_MAX)
	return Rect2(0, y, MapData.GRID_W3, h)


# --- Fase 2: viario ------------------------------------------------------------

# Rete stradale gerarchica:
#   - assi verticali (avenue) a piena altezza: sono i ponti sul fiume;
#   - per sponda: un lungofiume + N viali/collettori orizzontali a tutta
#     larghezza che dividono la sponda in bande (isolati piu piccoli di v4,
#     densita alla SimCity);
#   - strade locali: stub verticali corti (4..11 tile) che partono da un
#     orizzontale e terminano dentro l'isolato (nessun altro contatto).
# Ritorna {"roads", "bridges", "columns", "banks"}: columns sono gli intervalli
# x [x0, x1) fra gli assi (e i margini mappa), banks le bande y [y0, y1) per
# sponda (esclusi i lungofiume).
static func _road_network(rng: RandomNumberGenerator, river: Rect2) -> Dictionary:
	var gw := MapData.GRID_W3
	var roads: Array = []
	var bridges: Array = []
	# Assi verticali: colonne con larghezze in [COL_MIN, COL_MAX].
	var n_av := rng.randi_range(AV_MIN, AV_MAX)
	var widths := _column_widths(rng, n_av)
	var columns: Array = []
	var x := 0
	for i in range(n_av + 1):
		if i < n_av:
			columns.append([x, x + widths[i]])
			x += widths[i]
			var avenue := Rect2(x, 0, 2, MapData.GRID_H3)
			roads.append(avenue)
			bridges.append(avenue)
			x += 2
	columns.append([x, gw])
	# Lungofiume: una strada per sponda, adiacente all'acqua.
	var north_lungo := int(river.position.y) - 2
	var south_lungo := int(river.end.y)
	roads.append(Rect2(0, north_lungo, gw, 2))
	roads.append(Rect2(0, south_lungo, gw, 2))
	# Bande per sponda (le strade fra le bande sono i collettori/viali).
	var north_bands := _fill_bank(rng, 0, north_lungo, roads)
	var south_bands := _fill_bank(rng, south_lungo + 2, MapData.GRID_H3, roads)
	var banks := [north_bands, south_bands]
	return {"roads": roads, "bridges": bridges, "columns": columns, "banks": banks}


# Larghezze delle n_av+1 colonne: tutte >= COL_MIN, somma = GRID_W3 - 2*n_av,
# nessuna > COL_MAX. Slacks distribuiti una tile alla volta a colonne scelte
# col seme (deterministico).
static func _column_widths(rng: RandomNumberGenerator, n_av: int) -> Array[int]:
	var count := n_av + 1
	var total := MapData.GRID_W3 - 2 * n_av
	var widths: Array[int] = []
	for i in range(count):
		widths.append(COL_MIN)
	var slack := total - COL_MIN * count
	var guard := 0
	while slack > 0 and guard < 10000:
		guard += 1
		var candidates: Array[int] = []
		for i in range(count):
			if widths[i] < COL_MAX:
				candidates.append(i)
		if candidates.is_empty():
			break
		widths[candidates[rng.randi_range(0, candidates.size() - 1)]] += 1
		slack -= 1
	return widths


# Altezze delle `bands` bande la cui somma e' `total`: base +/- jitter, con
# bounds di fattibilita [BAND_MIN, BAND_MAX] per banda.
static func _band_heights(rng: RandomNumberGenerator, total: int, bands: int) -> Array[int]:
	var heights: Array[int] = []
	var rem := total
	var base := int(floor(float(total) / float(bands)))
	for i in range(bands):
		var left := bands - i - 1
		var lo := maxi(BAND_MIN, rem - BAND_MAX * left)
		var hi := mini(BAND_MAX, rem - BAND_MIN * left)
		var target := clampi(base + rng.randi_range(-BAND_JITTER, BAND_JITTER), lo, hi)
		heights.append(target)
		rem -= target
	return heights


# Riempie una sponda [top, bottom): aggiunge i collettori fra le bande e
# ritorna le bande y [y0, y1) (esclusi i lungofiume).
static func _fill_bank(rng: RandomNumberGenerator, top: int, bottom: int, roads: Array) -> Array:
	var h := bottom - top
	var bands := clampi(roundi(float(h) / 21.0), 3, 6)
	var heights := _band_heights(rng, h - 2 * (bands - 1), bands)
	_ensure_tall_heights(heights)
	var out: Array = []
	var y := top
	for i in range(bands):
		out.append([y, y + heights[i]])
		if i < bands - 1:
			roads.append(Rect2(0, y + heights[i], MapData.GRID_W3, 2))
		y += heights[i] + 2
	return out


# Porta almeno 2 bande della sponda ad altezza >= TALL_BAND spostando 1 tile
# alla volta dalla banda piu' alta a quella piu' bassa sotto soglia. Cosi' in
# tutta la mappa restano sempre bande alte abbastanza per file frontali e
# colonne laterali (densita' alla SimCity).
static func _ensure_tall_heights(heights: Array[int]) -> void:
	var guard := 0
	while guard < 200:
		guard += 1
		var tall := 0
		var hi := 0
		var lo := -1
		for i in range(heights.size()):
			if heights[i] >= TALL_BAND:
				tall += 1
			if heights[i] > heights[hi]:
				hi = i
			if heights[i] < TALL_BAND and (lo < 0 or heights[i] < heights[lo]):
				lo = i
		if tall >= 2 or lo < 0 or lo == hi:
			break
		if heights[hi] <= BAND_MIN:
			break
		heights[hi] -= 1
		heights[lo] += 1


# Gli isolati sono i rettangoli colonna x banda (i lungofiume e i collettori
# corrono lungo i bordi, quindi non li intersecano). Ogni isolato porta con se'
# la vocazione, le strade locali (stub) che lo attraversano e l'interno libero
# per il tessuto decorativo (impostato in fase di parcellazione).
static func _isolati(columns: Array, banks: Array) -> Array:
	var out: Array = []
	for bank: Array in banks:
		for band: Array in bank:
			for col: Array in columns:
				out.append({"rect": Rect2(col[0], band[0], col[1] - col[0],
						band[1] - band[0]), "zone": "", "stubs": [], "interior": Rect2()})
	return out


# Strade locali: stub verticali corti (4..11 tile, larghezza 2) che nascono
# da un collettore/lungofiume e penetrano nell'isolato, toccando UNA sola
# strada orizzontale e restando a >= 1 tile da ogni altra strada. Niente stub
# negli isolati verdi (parchi). Almeno uno per mappa: fallback deterministico.
static func _locals(rng: RandomNumberGenerator, roads: Array, isolati: Array) -> void:
	var count := rng.randi_range(2, 4)
	var cands: Array[int] = []
	for i in range(isolati.size()):
		var iso: Dictionary = isolati[i]
		var r: Rect2 = iso["rect"]
		if String(iso["zone"]) == "green":
			continue
		if int(r.size.x) >= 14 and int(r.size.y) >= BAND_MIN:
			cands.append(i)
	_shuffle(cands, rng)
	var placed := 0
	for idx: int in cands:
		if placed >= count:
			break
		if _place_stub(rng, roads, isolati[idx]):
			placed += 1
	if placed == 0:
		_local_fallback(roads, isolati)


# Prova a piazzare uno stub su un isolato (lato scelto a caso tra quelli con
# strada). Ritorna true se piazzato.
static func _place_stub(rng: RandomNumberGenerator, roads: Array, iso: Dictionary,
		forced_side: String = "") -> bool:
	var r: Rect2 = iso["rect"]
	var w := int(r.size.x)
	var h := int(r.size.y)
	var has_top := _face_road(r, roads, "top") >= 0
	var has_bottom := _face_road(r, roads, "bottom") >= 0
	var side := forced_side
	if side == "":
		if has_top and has_bottom:
			side = "top" if rng.randi_range(0, 1) == 0 else "bottom"
		elif has_top:
			side = "top"
		elif has_bottom:
			side = "bottom"
		else:
			return false
	if side == "top" and not has_top:
		return false
	if side == "bottom" and not has_bottom:
		return false
	# Inset: tiene lo stub lontano dalle colonne laterali (larghe <= 6) e dalle avenue.
	var inset := 8 if w >= 24 else 2
	if w - 2 * inset < 4:
		inset = 2
	if w - 2 * inset < 4:
		return false
	var lx := rng.randi_range(int(r.position.x) + inset, int(r.end.x) - inset - 2)
	var len := rng.randi_range(LOCAL_MIN, mini(LOCAL_MAX, h - 4))
	var y := int(r.position.y) if side == "top" else int(r.end.y) - len
	var rect := Rect2(lx, y, 2, len)
	if not _local_ok(rect, roads):
		return false
	roads.append(rect)
	iso["stubs"].append(rect)
	return true


# Uno stub e' valido se: non interseca nessuna strada, tocca esattamente una
# strada orizzontale (il collettore da cui nasce) e dista >= 1 tile da ogni
# altra strada (inclusi assi/stub verticali paralleli).
static func _local_ok(rect: Rect2, roads: Array) -> bool:
	var touches := 0
	for road: Rect2 in roads:
		if rect.intersects(road):
			return false
		var d := MapData._rect_distance(rect, road)
		if d < 1.0:
			if road.size.x == 2:
				return false  # tocca un asse o un altro stub verticale
			touches += 1
	if touches != 1:
		return false
	return true


# Fallback deterministico: primo isolato edificabile idoneo, stub dal lato
# con strada.
static func _local_fallback(roads: Array, isolati: Array) -> void:
	for iso: Dictionary in isolati:
		var r: Rect2 = iso["rect"]
		if String(iso["zone"]) == "green":
			continue
		if int(r.size.x) < 14 or int(r.size.y) < BAND_MIN:
			continue
		var lx := int(r.get_center().x)
		var len := mini(LOCAL_MAX, int(r.size.y) - 4)
		for side in ["top", "bottom"]:
			if _face_road(r, roads, side) < 0:
				continue
			var y := int(r.position.y) if side == "top" else int(r.end.y) - len
			var rect := Rect2(lx, y, 2, len)
			if _local_ok(rect, roads):
				roads.append(rect)
				iso["stubs"].append(rect)
				return


# Indice della strada cheToFronte l'isolato dal lato indicato ("top",
# "bottom", "left", "right"), -1 se assente. Richiede che la strada copriva
# l'intero lato (assi e collettori sono a tutta lunghezza/larghezza).
static func _face_road(r: Rect2, roads: Array, side: String) -> int:
	for i in range(roads.size()):
		var road: Rect2 = roads[i]
		var horizontal := road.size.x >= road.size.y
		if side == "top" and horizontal \
				and int(road.end.y) == int(r.position.y) \
				and int(road.position.x) <= int(r.position.x) \
				and int(road.end.x) >= int(r.end.x):
			return i
		if side == "bottom" and horizontal \
				and int(road.position.y) == int(r.end.y) \
				and int(road.position.x) <= int(r.position.x) \
				and int(road.end.x) >= int(r.end.x):
			return i
		if side == "left" and not horizontal \
				and int(road.end.x) == int(r.position.x) \
				and int(road.position.y) <= int(r.position.y) \
				and int(road.end.y) >= int(r.end.y):
			return i
		if side == "right" and not horizontal \
				and int(road.position.x) == int(r.end.x) \
				and int(road.position.y) <= int(r.position.y) \
				and int(road.end.y) >= int(r.end.y):
			return i
	return -1


# --- Fase 3: vocazioni ---------------------------------------------------------

# Ogni isolato riceve una vocazione PRIMA della lottizzazione (stile RCI di
# SimCity): industria lungo il fiume, centro commerciale compatto, anello
# residenziale, verde intenzionale (piazze e parchi). Nessun id concessione
# e' deciso qui: la vocazione guida forme e densita, non i singoli contratti.
static func _vocations(rng: RandomNumberGenerator, isolati: Array, river: Rect2) -> void:
	var gw := MapData.GRID_W3
	var cx := float(gw) * 0.5
	var cy := float(MapData.GRID_H3) * 0.5
	var river_c := river.get_center()
	var center_d := 26.0
	for i in range(isolati.size()):
		var iso: Dictionary = isolati[i]
		var r: Rect2 = iso["rect"]
		var c := r.get_center()
		var d := Vector2(absf(c.x - cx), absf(c.y - cy)).length()
		if absf(c.y - river_c.y) < center_d + 12.0:
			iso["zone"] = "industrial"
		elif d < center_d:
			iso["zone"] = "commercial"
		elif d < center_d * 1.6:
			iso["zone"] = "residential"
		else:
			# Periferia: mix con prevalenza residenziale e qualche polo.
			var roll := rng.randf()
			if roll < 0.55:
				iso["zone"] = "residential"
			elif roll < 0.80:
				iso["zone"] = "commercial"
			else:
				iso["zone"] = "industrial"
	_park_pass(rng, isolati)
	_ensure_zone_mins(rng, isolati)


# Verde intenzionale: piazze/giardini (isolati alti e larghi) con al massimo
# un parco per banda (~10-15% degli isolati), cosi' le zone edificabili restano
# prevalenti e i parchi sono riconoscibili.
static func _park_pass(rng: RandomNumberGenerator, isolati: Array) -> void:
	var plaza_budget := {}
	for i in range(isolati.size()):
		var iso: Dictionary = isolati[i]
		var r: Rect2 = iso["rect"]
		if int(r.size.x) < 16 or int(r.size.y) < BAND_MIN:
			continue
		var key := int(r.position.y)
		var used: int = plaza_budget.get(key, 0)
		if used >= 1:
			continue
		if rng.randf() < 0.22:
			iso["zone"] = "green"
			plaza_budget[key] = used + 1


# Minimi per vocazione: garantisce che ogni zona sia riconoscibile in mappa
# (niente citta' tutta residenziale o tutta industria).
static func _ensure_zone_mins(rng: RandomNumberGenerator, isolati: Array) -> void:
	var mins := {"commercial": 5, "residential": 12, "industrial": 8, "green": 4}
	var counts := {"commercial": 0, "residential": 0, "industrial": 0, "green": 0}
	for iso: Dictionary in isolati:
		counts[iso["zone"]] = int(counts.get(iso["zone"], 0)) + 1
	for zone in ["green", "industrial", "commercial", "residential"]:
		var guard := 0
		while int(counts[zone]) < int(mins[zone]) and guard < 200:
			guard += 1
			var idx := rng.randi_range(0, isolati.size() - 1)
			var iso: Dictionary = isolati[idx]
			var old := String(iso["zone"])
			if old == zone or int(counts[old]) <= 1:
				continue
			counts[old] = int(counts[old]) - 1
			counts[zone] = int(counts[zone]) + 1
			iso["zone"] = zone


# --- Fase 4: parcellazione ----------------------------------------------------

# Lotti ANONIMI con fronte stradale, misura e accesso, senza alcun id.
# Ogni isolato edificabile viene diviso in fasce di bordo:
#   - colonne laterali lungo le avenue (se presenti) — fronte verticale;
#   - fila superiore e fila inferiore lungo i collettori — fronte orizzontale;
#   - interno libero (Rect2) destinato al tessuto decorativo (_tessuto).
# Ogni fila e' tagliata dove passa una strada locale (stub), con 1 tile di
# rispetto per non creare fronti ambigui. Gli isolati "green" non producono
# parcelle: tutto l'interno e' parco.
static func _parcellate(rng: RandomNumberGenerator, isolati: Array, roads: Array,
		extras: Array) -> Array:
	var parcels: Array = []
	for iso: Dictionary in isolati:
		var r: Rect2 = iso["rect"]
		var zone := String(iso["zone"])
		var w := int(r.size.x)
		var h := int(r.size.y)
		if zone == "green":
			var park := Rect2(r.position.x + 1, r.position.y + 1, w - 2, h - 2)
			if park.size.x >= 4.0 and park.size.y >= 4.0:
				iso["interior"] = park
			continue
		var zp: Dictionary = ZONE[zone]
		var seg := int(zp["seg"])
		var has_top := _face_road(r, roads, "top") >= 0
		var has_bottom := _face_road(r, roads, "bottom") >= 0
		var has_left := _face_road(r, roads, "left") >= 0
		var has_right := _face_road(r, roads, "right") >= 0
		var stubs: Array = iso.get("stubs", [])
		# Colonne laterali solo su isolati abbastanza larghi e alti.
		var wl := 0
		var wr := 0
		if w >= 24 and h >= BAND_MIN:
			if has_left:
				wl = rng.randi_range(STRIP_MIN, STRIP_MAX)
			if has_right:
				wr = rng.randi_range(STRIP_MIN, STRIP_MAX)
		var row_x0 := int(r.position.x) + (wl if wl > 0 else (1 if has_left else 0))
		var row_x1 := int(r.end.x) - (wr if wr > 0 else (1 if has_right else 0))
		# Spessori delle file orizzontali (coerenti con l'interno).
		var dt := 0
		var db := 0
		if has_top:
			dt = rng.randi_range(STRIP_MIN, STRIP_MAX)
		if has_bottom:
			db = rng.randi_range(STRIP_MIN, STRIP_MAX)
		if has_top and has_bottom and dt + db > h - 4:
			# garantisce almeno 4 tile di interno (tessuto) tra le due file
			var over := dt + db - (h - 4)
			var cut := mini(over, dt - STRIP_MIN)
			dt -= cut
			over -= cut
			cut = mini(over, db - STRIP_MIN)
			db -= cut
		# Colonne laterali (fronte verticale): y tra le due file, con 1 tile
		# di margine dalla strada orizzontale per un fronte univoco.
		var col_y0 := int(r.position.y) + (1 if has_top else 0)
		var col_y1 := int(r.end.y) - (1 if has_bottom else 0)
		var col_h := col_y1 - col_y0
		if wl > 0 and col_h >= SEG_MIN:
			_split_col(rng, Rect2(r.position.x, col_y0, wl, col_h), "left", seg, zone, parcels, extras)
		if wr > 0 and col_h >= SEG_MIN:
			_split_col(rng, Rect2(r.end.x - wr, col_y0, wr, col_h), "right", seg, zone, parcels, extras)
		# File orizzontali, tagliate dalle strade locali che le attraversano.
		if has_top and dt >= 4 and row_x1 - row_x0 >= SEG_MIN:
			var row := Rect2(row_x0, r.position.y, row_x1 - row_x0, dt)
			_split_row_cut(rng, row, "top", seg, zone, stubs, parcels, extras)
		if has_bottom and db >= 4 and row_x1 - row_x0 >= SEG_MIN:
			var row := Rect2(row_x0, r.end.y - db, row_x1 - row_x0, db)
			_split_row_cut(rng, row, "bottom", seg, zone, stubs, parcels, extras)
		# Interno libero per il tessuto decorativo.
		var iy0 := int(r.position.y) + dt
		var iy1 := int(r.end.y) - db
		var interior := Rect2(row_x0, iy0, row_x1 - row_x0, iy1 - iy0)
		if interior.size.x >= 4.0 and interior.size.y >= 4.0:
			iso["interior"] = interior
	return parcels


# Divide una fila orizzontale tagliandola sugli stub che la toccano/attraversano
# (con 1 tile di rispetto per lato: il lotto non deve sfiorare lo stub).
static func _split_row_cut(rng: RandomNumberGenerator, row: Rect2, side: String,
		seg: int, zone: String, stubs: Array, parcels: Array, extras: Array) -> void:
	var cuts: Array = []
	var ry0 := row.position.y
	var ry1 := row.end.y
	for stub: Rect2 in stubs:
		# lo stub tocca/interseca la banda y della fila (o e' a contatto)?
		if stub.end.y >= ry0 and stub.position.y <= ry1:
			cuts.append([int(stub.position.x) - 1, int(stub.end.x) + 1])
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var spans := _free_spans(int(row.position.x), int(row.end.x), cuts)
	for span: Array in spans:
		if span[1] - span[0] < 1:
			continue
		var sub := Rect2(span[0], row.position.y, span[1] - span[0], row.size.y)
		_split_row(rng, sub, side, seg, zone, parcels, extras)


# Divide una colonna verticale in lotti impilati (fronte lungo y).
static func _split_col(rng: RandomNumberGenerator, col: Rect2, side: String, seg: int,
		zone: String, parcels: Array, extras: Array) -> void:
	_split_line(rng, col, side, seg, zone, false, parcels, extras)


# Divide una fila orizzontale in lotti affiancati (fronte lungo x).
static func _split_row(rng: RandomNumberGenerator, row: Rect2, side: String, seg: int,
		zone: String, parcels: Array, extras: Array) -> void:
	_split_line(rng, row, side, seg, zone, true, parcels, extras)


# Divide un rettangolo lungo x (orizzontale=true) o y in lotti consecutivi
# di ampiezza seg±2, con ultima porzione assorbita se < SEG_MIN o messa negli
# extra (tessuto) se >= 4 tile. Fronte continuo: i lotti si toccano sul bordo.
static func _split_line(rng: RandomNumberGenerator, line: Rect2, side: String, seg: int,
		zone: String, horizontal: bool, parcels: Array, extras: Array) -> void:
	var total := int(line.size.x) if horizontal else int(line.size.y)
	var pos := 0
	while pos < total:
		var left := total - pos
		if left < SEG_MIN:
			break
		var width := seg + rng.randi_range(-2, 2)
		width = clampi(width, SEG_MIN, left)
		if left - width < SEG_MIN:
			width = left
		var rect := Rect2(line.position.x + pos, line.position.y, width, line.size.y) if horizontal \
				else Rect2(line.position.x, line.position.y + pos, line.size.x, width)
		parcels.append({"rect": rect, "side": side, "zone": zone})
		pos += width
	if pos < total:
		var rem := Rect2(line.position.x + pos, line.position.y, total - pos, line.size.y) if horizontal \
				else Rect2(line.position.x, line.position.y + pos, line.size.x, total - pos)
		if int(rem.size.x) >= 4 and int(rem.size.y) >= 4:
			extras.append({"rect": rem, "zone": zone})


# Intervalli liberi di [x0, x1) sottraendo `cuts` ([a, b) ordinati per a).
static func _free_spans(x0: int, x1: int, cuts: Array) -> Array:
	var spans: Array = []
	var cur := x0
	for c: Array in cuts:
		if int(c[1]) <= cur:
			continue
		if int(c[0]) >= x1:
			break
		if int(c[0]) > cur:
			spans.append([cur, mini(int(c[0]), x1)])
		cur = maxi(cur, int(c[1]))
	if cur < x1:
		spans.append([cur, x1])
	return spans


# Fisher-Yates con RNG dedicato (deterministico per seme).
static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# --- Fase 5: tipizzazione -----------------------------------------------------

# Capacita' fisica di una parcella anonima: numero di pad 3x2 affiancabili sul
# fronte strada (stessa regola di MapData.max_slots_for_in: strada orizzontale
# -> floor(larghezza/3), verticale -> floor(altezza/2)).
static func _parcel_cap(p: Dictionary) -> int:
	var r: Rect2 = p["rect"]
	var side := String(p["side"])
	if side == "top" or side == "bottom":
		return floori(r.size.x / 3.0)
	return floori(r.size.y / 2.0)


# Vocazione preferita (SOFT) di un id concessione: non vincola nulla, orienta
# solo la scelta tra parcelle idonee della stessa capacita'.
static func _zone_pref(id: String) -> String:
	if INDUSTRIAL_IDS.has(id):
		return "industrial"
	if COMMERCIAL_IDS.has(id):
		return "commercial"
	return "residential"


# Sceglie una parcella anonima tra quelle idonee, con casualita' vincolata:
#   1. filtro duro su fronte/capacita' (_parcel_cap >= cap) o, per le sedi
#      (horizontal_only), su larghezza/altezza minime del lotto 10x6;
#   2. preferenza morbida di vocazione (se esiste almeno una parcella della
#      zona preferita, si sceglie tra quelle);
#   3. per i contratti, preferenza per capacita' esatta (non si spreca un
#      lotto capiente per un contratto piccolo);
#   4. scelta uniforme col seme tra i candidati rimasti. -1 se nessuno.
static func _pick_parcel(rng: RandomNumberGenerator, parcels: Array, used: Array,
		cap: int, need_w: int, need_h: int, horizontal_only: bool, pref_zone: String) -> int:
	var cands: Array[int] = []
	for i in range(parcels.size()):
		if used[i]:
			continue
		var p: Dictionary = parcels[i]
		var r: Rect2 = p["rect"]
		var side := String(p["side"])
		var horiz := side == "top" or side == "bottom"
		if horizontal_only:
			if not horiz or int(r.size.x) < need_w or int(r.size.y) < need_h:
				continue
		else:
			if _parcel_cap(p) < cap:
				continue
		cands.append(i)
	if cands.is_empty():
		return -1
	if pref_zone != "":
		var pref: Array[int] = []
		for i: int in cands:
			if String(parcels[i]["zone"]) == pref_zone:
				pref.append(i)
		if not pref.is_empty():
			cands = pref
	if not horizontal_only:
		var tight: Array[int] = []
		for i: int in cands:
			if _parcel_cap(parcels[i]) == cap:
				tight.append(i)
		if not tight.is_empty():
			cands = tight
	return cands[rng.randi_range(0, cands.size() - 1)]


# Fase 5: assegna alle parcelle anonime prima i 12 lotti sede (10x6, fronte
# orizzontale, preferenza per la zona commerciale) e poi i 72 id concessione in
# ordine di capacita' decrescente (4 -> 3 -> 2) con ordine interno mescolato dal
# seme. Gli avanzi delle parcelle sede e le parcelle rimaste non assegnate
# passano a `extras` come tessuto decorativo. Se un id non trova parcella
# idonea il layout resta incompleto e generate() riprova con seme derivato.
static func _typify(rng: RandomNumberGenerator, parcels: Array, districts_out: Array,
		hq_out: Array, extras: Array) -> void:
	var used: Array = []
	for i in range(parcels.size()):
		used.append(false)
	var hq_by_id := {}
	for site: Dictionary in MapData.HQ_SITES_V2 + MapData.HQ_SITES_V3_NEW:
		var pick := _pick_parcel(rng, parcels, used, 0, 10, 6, true, "commercial")
		if pick < 0:
			break
		used[pick] = true
		var p: Dictionary = parcels[pick]
		var pr: Rect2 = p["rect"]
		var zone := String(p["zone"])
		var hx := int(pr.position.x) + rng.randi_range(0, int(pr.size.x) - 10)
		var hy := int(pr.position.y) if String(p["side"]) == "top" else int(pr.end.y) - 6
		hq_by_id[String(site["id"])] = {"id": String(site["id"]), "name": String(site["name"]),
				"rect": Rect2(hx, hy, 10, 6), "zone": zone}
		if hx - int(pr.position.x) >= 4:
			extras.append({"rect": Rect2(pr.position.x, hy, hx - int(pr.position.x), 6), "zone": zone})
		if int(pr.end.x) - (hx + 10) >= 4:
			extras.append({"rect": Rect2(hx + 10, hy, int(pr.end.x) - (hx + 10), 6), "zone": zone})
	for site: Dictionary in MapData.HQ_SITES_V2 + MapData.HQ_SITES_V3_NEW:
		if hq_by_id.has(String(site["id"])):
			hq_out.append(hq_by_id[String(site["id"])])
	var by_cap := {4: [], 3: [], 2: []}
	for cat in [MapData.DISTRICTS_V2, MapData.DISTRICTS_V3_NEW]:
		for d: Dictionary in cat:
			var cap := int(GameData.location_def(String(d["id"]))["max_machines"])
			by_cap[cap].append(d)
	var district_by_id := {}
	for cap in [4, 3, 2]:
		var ids: Array = by_cap[cap]
		_shuffle(ids, rng)
		for d: Dictionary in ids:
			var id := String(d["id"])
			var pick := _pick_parcel(rng, parcels, used, cap, 0, 0, false, _zone_pref(id))
			if pick < 0:
				continue
			used[pick] = true
			var p: Dictionary = parcels[pick]
			district_by_id[id] = {"id": id, "name": String(d["name"]), "color": d["color"],
					"rect": p["rect"], "zone": String(p["zone"])}
	for cat in [MapData.DISTRICTS_V2, MapData.DISTRICTS_V3_NEW]:
		for d: Dictionary in cat:
			if district_by_id.has(String(d["id"])):
				districts_out.append(district_by_id[String(d["id"])])
	for i in range(parcels.size()):
		if used[i]:
			continue
		var r: Rect2 = parcels[i]["rect"]
		if int(r.size.x) >= 4 and int(r.size.y) >= 4:
			extras.append({"rect": r, "zone": String(parcels[i]["zone"])})


# --- Fase 6: tessuto decorativo -----------------------------------------------

# Riempie lo spazio rimasto con blocchi decorativi coerenti con la vocazione
# dell'isolato (nessuna evoluzione storica: il periodo resta lo stesso).
#   - avanzi di parcella/fronte (inclusi i lotti anonimi non tipizzati):
#     fusi in blocchi continui quando adiacenti nella stessa zona;
#   - interni degli isolati: griglia di blocchi con misure per zona (ZONE),
#     parchi negli isolati verdi, con passaggi di 1 tile fra i blocchi.
# `obstacles` contiene strade, fiume e lotti tipizzati: nessun blocco li
# interseca.
static func _tessuto(rng: RandomNumberGenerator, river: Rect2, isolati: Array, roads: Array,
		lots: Array, extras: Array, blocks: Array, block_zones: Array) -> void:
	var obstacles: Array = roads.duplicate()
	obstacles.append(river)
	obstacles.append_array(lots)
	var sorted_extras := extras.duplicate()
	sorted_extras.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: Rect2 = a["rect"]
		var rb: Rect2 = b["rect"]
		if ra.position.y != rb.position.y:
			return ra.position.y < rb.position.y
		if ra.position.x != rb.position.x:
			return ra.position.x < rb.position.x
		return ra.size.x < rb.size.x)
	for e: Dictionary in sorted_extras:
		var r: Rect2 = e["rect"]
		if int(r.size.x) < 4 or int(r.size.y) < 4:
			continue
		if not _block_free(r, obstacles, blocks, -1):
			continue
		if not _try_merge_block(r, String(e["zone"]), obstacles, blocks, block_zones):
			blocks.append(r)
			block_zones.append(String(e["zone"]))
	for iso: Dictionary in isolati:
		var area: Rect2 = iso.get("interior", Rect2())
		if area.size.x < 4.0 or area.size.y < 4.0:
			continue
		_pack_interior(rng, area, String(iso["zone"]), obstacles, blocks, block_zones)


# Griglia di blocchi decorativi dentro l'interno di un isolato: righe di
# altezza bh0..bh1, blocchi larghi bw0..bw1, 1 tile di passaggio fra blocchi
# e righe; le righe sono tagliate (±1 tile) attorno a strade/stub che le
# attraversano.
static func _pack_interior(rng: RandomNumberGenerator, area: Rect2, zone: String,
		obstacles: Array, blocks: Array, block_zones: Array) -> void:
	var zp: Dictionary = ZONE[zone]
	var x0 := int(area.position.x)
	var x1 := int(area.end.x)
	var y := int(area.position.y)
	var y1 := int(area.end.y)
	while y + 4 <= y1:
		var row_h := rng.randi_range(int(zp["bh0"]), int(zp["bh1"]))
		row_h = mini(row_h, y1 - y)
		if row_h < 4:
			break
		var cuts: Array = []
		for ob: Rect2 in obstacles:
			if ob.end.y > float(y) and ob.position.y < float(y + row_h):
				cuts.append([int(ob.position.x) - 1, int(ob.end.x) + 1])
		cuts.sort_custom(func(a, b): return a[0] < b[0])
		var spans := _free_spans(x0, x1, cuts)
		for span: Array in spans:
			var x := int(span[0])
			var xe := int(span[1])
			while x + 4 <= xe:
				var bw := rng.randi_range(int(zp["bw0"]), int(zp["bw1"]))
				bw = mini(bw, xe - x)
				if bw < 4:
					break
				var rect := Rect2(x, y, bw, row_h)
				if _block_free(rect, obstacles, blocks, -1):
					blocks.append(rect)
					block_zones.append(zone)
				x += bw + 1
		y += row_h + 1


# Vero se `r` non interseca ostacoli ne' blocchi (tranne l'eventuale indice
# `skip`, usato quando si verifica un blocco fuso con quello esistente).
static func _block_free(r: Rect2, obstacles: Array, blocks: Array, skip: int) -> bool:
	for ob: Rect2 in obstacles:
		if r.intersects(ob):
			return false
	for j in range(blocks.size()):
		if j == skip:
			continue
		if r.intersects(blocks[j]):
			return false
	return true


# Tenta di fondere `rect` con un blocco adiacente della stessa zona (fusione
# orizzontale o verticale), verificando che il rettangolo fuso resti libero.
static func _try_merge_block(rect: Rect2, zone: String, obstacles: Array, blocks: Array,
		block_zones: Array) -> bool:
	for i in range(blocks.size()):
		if String(block_zones[i]) != zone:
			continue
		var b: Rect2 = blocks[i]
		var merged := Rect2()
		if int(b.position.y) == int(rect.position.y) and int(b.size.y) == int(rect.size.y) \
				and (int(b.end.x) == int(rect.position.x) or int(rect.end.x) == int(b.position.x)):
			merged = b.merge(rect)
		elif int(b.position.x) == int(rect.position.x) and int(b.size.x) == int(rect.size.x) \
				and (int(b.end.y) == int(rect.position.y) or int(rect.end.y) == int(b.position.y)):
			merged = b.merge(rect)
		else:
			continue
		if not _block_free(merged, obstacles, blocks, i):
			continue
		blocks[i] = merged
		return true
	return false


# --- Validazione layout v5 ----------------------------------------------------

# Validatore v5: regole strutturali v4 (dimensioni, fiume, rete connessa,
# ponti, 72 quartieri + 12 sedi da catalogo, fronti univoci, capacita'/pad,
# nessuna sovrapposizione) piu' gli invarianti propri di v5:
#   - almeno una strada locale (lunga <= LOCAL_MAX);
#   - "isolati" presenti, dentro la griglia, senza sovrapposizioni ne' con
#     strade/fiume, con vocazione valida;
#   - "block_zones" parallelo a "blocks", con zone valide;
#   - blocchi e lotti tipizzati dentro un isolato; la zona dichiarata su
#     quartieri/sedi coincide con quella dell'isolato che li contiene.
static func layout_errors(layout: Dictionary) -> Array:
	var errors: Array = []
	var dimensions := {"grid_w": MapData.GRID_W3, "grid_h": MapData.GRID_H3,
			"world_w": MapData.WORLD_W3, "world_h": MapData.WORLD_H3, "world_version": 5}
	for key in dimensions:
		if layout.get(key) != dimensions[key]:
			errors.append("layout: '%s' deve valere %d" % [key, dimensions[key]])
	for key in ["roads", "bridges", "districts", "hq_sites", "blocks", "isolati", "block_zones"]:
		if typeof(layout.get(key)) != TYPE_ARRAY:
			errors.append("layout: manca '%s' (Array)" % key)
	if not errors.is_empty():
		return errors
	var rv: Variant = layout.get("river")
	if not MapData._v4_grid_rect(rv):
		return ["fiume: rettangolo intero atteso dentro la griglia"]
	var river: Rect2 = rv
	if river.position.x != 0 or river.size.x != MapData.GRID_W3 \
			or river.position.y <= 0 or river.end.y >= MapData.GRID_H3:
		errors.append("fiume: atteso a tutta larghezza con due sponde")
	var roads: Array = layout["roads"]
	if roads.is_empty():
		return errors + ["strade: rete vuota"]
	var has_local := false
	for i in range(roads.size()):
		var raw: Variant = roads[i]
		if typeof(raw) != TYPE_RECT2:
			return errors + ["strade: rettangoli assiali interi, larghi 2 e lunghi almeno 4 tile"]
		var r: Rect2 = raw
		if not MapData._v4_grid_rect(r) or minf(r.size.x, r.size.y) != 2 \
				or maxf(r.size.x, r.size.y) < 4:
			return errors + ["strade: rettangoli assiali interi, larghi 2 e lunghi almeno 4 tile"]
		has_local = has_local or maxf(r.size.x, r.size.y) <= LOCAL_MAX
	if not has_local:
		errors.append("strade: manca una strada locale")
	var bridges: Array = layout["bridges"]
	var bridge_seen := {}
	if bridges.size() < 2:
		errors.append("ponti: attesi almeno due assi verticali")
	for b in bridges:
		if typeof(b) != TYPE_RECT2 or not roads.has(b) or b.size.x != 2 \
				or b.position.y >= river.position.y or b.end.y <= river.end.y or bridge_seen.has(b):
			errors.append("ponti: asse verticale duplicato o non attraversa entrambe le sponde")
		else:
			bridge_seen[b] = true
	for i in range(roads.size()):
		var r: Rect2 = roads[i]
		if r.intersects(river) and not bridge_seen.has(r):
			errors.append("strada %d: nel fiume senza ponte" % i)
		for j in range(i):
			var other: Rect2 = roads[j]
			if (r.size.x == 2) == (other.size.x == 2) and r.intersects(other):
				errors.append("strade %d e %d: assi paralleli sovrapposti" % [i, j])
	if not MapData._v4_roads_connected(roads):
		errors.append("strade: rete non connessa")

	var occupied := roads.duplicate()
	occupied.append(river)

	# Isolati: rettangoli liberi con vocazione, dentro griglia, senza
	# sovrapposizioni fra loro ne' con strade/fiume.
	var isolati: Array = layout["isolati"]
	if isolati.is_empty():
		errors.append("isolati: lista vuota")
	var iso_rects: Array = []
	for i in range(isolati.size()):
		var raw_iso: Variant = isolati[i]
		if typeof(raw_iso) != TYPE_DICTIONARY:
			errors.append("isolato %d: voce non valida" % i)
			continue
		var iso: Dictionary = raw_iso
		var iz: Variant = iso.get("zone", null)
		if typeof(iz) != TYPE_STRING or not ZONE.has(String(iz)):
			errors.append("isolato %d: vocazione sconosciuta" % i)
		var irv: Variant = iso.get("rect", null)
		if not MapData._v4_grid_rect(irv):
			errors.append("isolato %d: rettangolo non intero o fuori griglia" % i)
			continue
		var ir: Rect2 = irv
		for ob: Rect2 in occupied:
			# Le strade locali (stub) vivono dentro gli isolati per definizione:
			# l'isolato non deve intersecare assi, collettori e fiume.
			if maxf(ob.size.x, ob.size.y) <= LOCAL_MAX and minf(ob.size.x, ob.size.y) == 2:
				continue
			if ir.intersects(ob):
				errors.append("isolato %d: interseca strada o fiume" % i)
				break
		for j in range(iso_rects.size()):
			if ir.intersects(iso_rects[j]):
				errors.append("isolato %d: si sovrappone a un altro isolato" % i)
				break
		iso_rects.append(ir)

	var orientations := {}
	for key in ["districts", "hq_sites"]:
		var districts: bool = key == "districts"
		var entries: Array = layout[key]
		var expected := MapData.DISTRICTS_V2.size() + MapData.DISTRICTS_V3_NEW.size() if districts \
				else MapData.HQ_SITES_V2.size() + MapData.HQ_SITES_V3_NEW.size()
		if entries.size() != expected:
			errors.append("%s: attesi %d lotti" % [key, expected])
		var seen := {}
		for entry in entries:
			if typeof(entry) != TYPE_DICTIONARY or typeof(entry.get("id")) != TYPE_STRING:
				errors.append("%s: voce senza id" % key)
				continue
			var id: String = entry["id"]
			var ref := MapData._district_v3_ref(id) if districts else MapData._hq_site_v3_ref(id)
			if ref.is_empty() or seen.has(id):
				errors.append("%s: id sconosciuto o duplicato '%s'" % [key, id])
			else:
				if entry.get("name") != ref["name"] or (districts and entry.get("color") != ref["color"]):
					errors.append("%s '%s': nome o colore diverso dal catalogo" % [key, id])
				seen[id] = true
			var raw: Variant = entry.get("rect")
			if not MapData._v4_grid_rect(raw):
				errors.append("%s '%s': rettangolo non intero o fuori griglia" % [key, id])
				continue
			var r: Rect2 = raw
			var label := "%s '%s'" % [key, id]
			MapData._v4_register_rect(r, occupied, label, errors)
			if (districts and minf(r.size.x, r.size.y) < 4) \
					or (not districts and r.size != Vector2(10, 6)):
				errors.append("%s: dimensioni lotto non valide" % label)
				continue
			var iso_zone := _isolato_zone_at(isolati, r)
			if iso_zone == "":
				errors.append("%s: fuori da ogni isolato" % label)
			elif String(entry.get("zone", "")) != iso_zone:
				errors.append("%s: zona incoerente con l'isolato" % label)
			var front := MapData._v4_access_road(r, roads)
			if not front.has_area():
				errors.append("%s: fronte stradale assente o ambiguo" % label)
				continue
			if districts:
				orientations[front.size.x == 2] = true
				var capacity := int(GameData.location_def(id).get("max_machines", 0))
				var slots := MapData.max_slots_for_in(layout, entry)
				if capacity < 1 or slots < capacity:
					errors.append("%s: slot fisici insufficienti per il contratto" % label)
				if not MapData._v4_valid_pads(layout, entry, r, front, slots):
					errors.append("%s: pad non validi" % label)
	if orientations.size() != 2:
		errors.append("quartieri: servono fronti sia orizzontali sia verticali")

	var blocks: Array = layout["blocks"]
	if blocks.is_empty():
		errors.append("blocchi: lista vuota")
	for i in range(blocks.size()):
		var raw_b: Variant = blocks[i]
		if not MapData._v4_grid_rect(raw_b):
			errors.append("blocco %d: rettangolo non intero o fuori griglia" % i)
			continue
		var br: Rect2 = raw_b
		if _isolato_zone_at(isolati, br) == "":
			errors.append("blocco %d: fuori da ogni isolato" % i)
		MapData._v4_register_rect(br, occupied, "blocco %d" % i, errors)
	var block_zones: Array = layout["block_zones"]
	if block_zones.size() != blocks.size():
		errors.append("block_zones: deve avere una voce per ogni blocco")
	else:
		for i in range(block_zones.size()):
			var bz: Variant = block_zones[i]
			if typeof(bz) != TYPE_STRING or not ZONE.has(String(bz)):
				errors.append("block_zones[%d]: zona sconosciuta" % i)
				break
	return errors


# Vocazione dell'isolato che contiene interamente `r`, "" se nessuno.
# Gli isolati non si sovrappongono, quindi al massimo uno contiene `r`.
static func _isolato_zone_at(isolati: Array, r: Rect2) -> String:
	for raw_iso in isolati:
		if typeof(raw_iso) != TYPE_DICTIONARY:
			continue
		var iso: Dictionary = raw_iso
		var rect_v: Variant = iso.get("rect", null)
		if typeof(rect_v) != TYPE_RECT2:
			continue
		var ir: Rect2 = rect_v
		if ir.encloses(r):
			return String(iso.get("zone", ""))
	return ""
