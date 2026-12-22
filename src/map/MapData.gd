class_name MapData
extends RefCounted

# ---------------------------------------------------------------------------
# Mappa della città — layout predefinito/legacy + generazione deterministica
# dei layout alternativi dal seme di partita (v0.5.0).
# Tutte le coordinate sono in TILE (unità mondo); CityMap le moltiplica per TILE.
#
# Contratto del layout (chiavi del Dictionary restituito da layout_for_seed):
#   "roads":     Array di Rect2 in tile — la rete stradale. L'ordine conta per
#                pad_for_in(): la prima strada vince i pareggi di distanza.
#                roads[0] è sempre la via principale: orizzontale, a tutta
#                larghezza; seguono le avenues verticali, ordinate ovest→est.
#   "districts": Array di {id: String, name: String, rect: Rect2, color: Color}
#                — i sei quartieri, uno per locazione di GameData.LOCATIONS.
#                Gli id restano station/office/hospital/park/school/gym
#                (GameData.LOCATIONS e DISTRICT_SIGN_FRAMES dipendono da essi);
#                nomi e colori sono fissi (costanti DISTRICTS); varia la
#                geometria: posizione della via principale, numero e posizione
#                delle avenues verticali (1–3), dimensioni/-margini dei lotti.
#
# Invarianti garantite per OGNI seme (verificate da validate_layout):
#   - griglia 64×40 immutata; tutte le figure dentro la griglia, coordinate
#     intere, strade allineate agli assi e larghe 2 tile;
#   - quartieri: rettangoli non sovrapposti tra loro né alle strade;
#   - ogni quartiere adiacente a una strada (distanza ≤ 2 tile) e pad_for_in
#     deriva un pad 3×2 valido (dentro il lotto, rivolto alla strada).
#
# Scoping: l'economia (GameData.LOCATIONS: traffico, canoni, preferiti) resta
# FISSA e indipendente dal layout — i salvataggi referenziano id locazione e
# le definizioni non sono serializzate. La varietà è SPAZIALE.
# ---------------------------------------------------------------------------

const TILE := 16                    # lato di una tile in unità mondo
const GRID_W := 64                  # mappa in tile — larghezza
const GRID_H := 40                  # mappa in tile — altezza
const WORLD_W := TILE * GRID_W      # 1024
const WORLD_H := TILE * GRID_H      # 640

# Palette retrò 8-bit (piatta, pochi colori, niente gradienti).
const COL := {
	"bg":        Color8(22, 26, 34),
	"ground":    Color8(56, 72, 64),
	"road":      Color8(46, 48, 54),
	"road_line": Color8(212, 188, 92),
	"machine":   Color8(206, 64, 64),
	"machine_d": Color8(132, 38, 38),
	"machine_g": Color8(226, 230, 232),
	"highlight": Color8(250, 222, 96),
	"locked":    Color8(26, 30, 40, 160),
	"text":      Color8(240, 240, 235),
	"text_dim":  Color8(176, 180, 188),
}

# Strade del layout predefinito/legacy (rettangoli in tile): la griglia che
# serve i 6 quartieri. La via principale è orizzontale e attraversa tutta la
# mappa: i pad dei distributori si affacciano su di essa. Due avenues
# verticali la dividono in tre zone; ogni quartiere confina con la via
# principale e con una o più verticali. L'ordine conta per pad_for(): la
# prima strada vince i pareggi.
const ROADS := [
	Rect2(0, 19, GRID_W, 2),     # via principale (orizzontale)
	Rect2(20, 0, 2, GRID_H),     # verticale ovest
	Rect2(42, 0, 2, GRID_H),     # verticale est
]

# Quartieri del layout predefinito/legacy: uno per locazione di
# GameData.LOCATIONS. rect = lotto (tile) · color = accento/inquilino del
# quartiere. Nomi e colori restano fissi anche nei layout generati: il seme
# varia solo la geometria (vedi layout_for_seed).
const DISTRICTS := [
	{"id": "station",  "name": "Stazione",  "rect": Rect2(1, 1, 19, 18),  "color": Color8(92, 122, 162)},
	{"id": "office",   "name": "Ufficio",   "rect": Rect2(22, 1, 20, 18), "color": Color8(152, 132, 102)},
	{"id": "hospital", "name": "Ospedale",  "rect": Rect2(44, 1, 19, 18), "color": Color8(150, 190, 212)},
	{"id": "park",     "name": "Parco",     "rect": Rect2(1, 21, 19, 18),  "color": Color8(72, 152, 82)},
	{"id": "school",   "name": "Scuola",    "rect": Rect2(22, 21, 20, 18), "color": Color8(202, 122, 72)},
	{"id": "gym",      "name": "Palestra",  "rect": Rect2(44, 21, 19, 18), "color": Color8(162, 112, 182)},
]

# Tinta per prodotto (per le "vetrine" dei distributori in mappa).
const PRODUCT_COL := {
	"water":    Color8(120, 190, 250),
	"soda":     Color8(210, 130, 80),
	"coffee":   Color8(130, 86, 54),
	"snack":    Color8(232, 182, 92),
	"energy":   Color8(140, 230, 120),
	"sandwich": Color8(240, 202, 142),
}

# --- Parametri della generazione deterministica (v0.5.0) ---------------------
# Spazio di variazione per seme (vedi layout_for_seed):
const MAIN_Y_MIN := 15              # via principale: riga più alta consentita
const MAIN_Y_MAX := 23              # via principale: riga più bassa (h = 2)
const AVENUE_MIN := 1               # avenues verticali: minimo
const AVENUE_MAX := 3               # avenues verticali: massimo
const AV_EDGE_MIN := 6              # margine minimo mappa→prima/ultima avenue
const AV_COL_MIN := 10              # larghezza minima di una colonna tra avenues
const LOT_MARGIN_MAX := 2           # margine massimo dei lotti dai bordi liberi
const LOT_MIN := 6                  # dimensione minima di un lotto per lato
const LOT_SPLIT_MIN := 13           # larghezza minima di un blocco frazionabile
const LOT_SPLIT_GAP := 1            # vicolo (terreno) tra i due lotti frazionati
const ADJACENT_MAX := 2.0           # distanza massima quartiere→strada (adiacenza)


static func district_by_id(id: String) -> Dictionary:
	for d in DISTRICTS:
		if d["id"] == id:
			return d
	return {}


# --- Layout per seme ----------------------------------------------------------

# Layout di mappa per un seme di partita (v0.5.0), DETERMINISTICO: stesso
# seme => stesso layout, su qualsiasi piattaforma (RandomNumberGenerator
# dedicato, niente randi() globale). Seme 0 => layout predefinito/legacy
# (ESATTAMENTE le costanti ROADS/DISTRICTS: compatibilità con i salvataggi
# v0.4.x e continuità visiva). Semi diversi => avenues verticali (1–3) in
# posizione diversa, via principale a y diverso, lotti dei quartieri con
# margini e dimensioni variati, assegnazione dei quartieri ai blocchi
# mescolata. Nomi, colori e id dei quartieri restano fissi.
static func layout_for_seed(s: int) -> Dictionary:
	if s == 0:
		return legacy_layout()
	var rng := RandomNumberGenerator.new()
	rng.seed = s

	# Via principale: orizzontale, a tutta larghezza, y variabile.
	var main_y := rng.randi_range(MAIN_Y_MIN, MAIN_Y_MAX)
	var roads: Array = [Rect2(0, main_y, GRID_W, 2)]

	# Avenues verticali (1–3), piene altezza, ordinate ovest→est con colonne
	# >= AV_COL_MIN e margini mappa >= AV_EDGE_MIN.
	var n_av := rng.randi_range(AVENUE_MIN, AVENUE_MAX)
	var lo := AV_EDGE_MIN
	var hi := GRID_W - AV_EDGE_MIN - 2
	if n_av == 1:
		# Avenue singola: entrambe le colonne devono poter essere frazionate
		# in due lotti (6 quartieri da 4 blocchi), quindi larghi almeno
		# LOT_SPLIT_MIN: x in [LOT_SPLIT_MIN, GRID_W - LOT_SPLIT_MIN - 2].
		lo = LOT_SPLIT_MIN
		hi = GRID_W - LOT_SPLIT_MIN - 2
	for i in range(n_av):
		var remaining := n_av - i - 1
		var x := rng.randi_range(lo, hi - remaining * (AV_COL_MIN + 2))
		roads.append(Rect2(x, 0, 2, GRID_H))
		lo = x + AV_COL_MIN + 2

	# Blocchi = celle della griglia stradale (colonna × fascia sopra/sotto la
	# via principale), ordine: fila superiore ovest→est, poi fila inferiore.
	var columns: Array = _avenue_columns(roads)
	var blocks: Array = []
	for col in columns:
		blocks.append(Rect2(col[0], 0, col[1], main_y))
	for col in columns:
		blocks.append(Rect2(col[0], main_y + 2, col[1], GRID_H - main_y - 2))

	# Assegnazione dei sei id ai blocchi: semi diversi => quartieri in
	# posizione diversa (Fisher-Yates col seme, niente shuffle globale).
	var ids: Array = []
	for d in DISTRICTS:
		ids.append(String(d["id"]))
	_shuffle(ids, rng)

	var districts: Array = []
	var used := 0
	if blocks.size() == DISTRICTS.size():
		# Rete classica (2 avenues): un quartiere per blocco.
		for i in range(DISTRICTS.size()):
			districts.append(_district_entry(ids[i], blocks[i], roads, rng))
	elif blocks.size() > DISTRICTS.size():
		# Troppi blocchi (3 avenues): 6 su 8 ospitano un quartiere, 2 restano
		# terreno libero (piazze). Scelta deterministica dei blocchi vuoti.
		var pool: Array = []
		for i in range(blocks.size()):
			pool.append(i)
		_shuffle(pool, rng)
		var keep: Array = []
		for i in range(DISTRICTS.size()):
			keep.append(pool[i])
		keep.sort()
		for bi in range(blocks.size()):
			if not keep.has(bi):
				continue
			districts.append(_district_entry(ids[used], blocks[bi], roads, rng))
			used += 1
	else:
		# Pochi blocchi (1 avenue): 4 blocchi per 6 quartieri => 2 blocchi
		# vengono frazionati in due lotti (taglio verticale: entrambe le metà
		# restano affacciate sulla via principale). La posizione dell'avenue è
		# vincolata (vedi sopra): entrambe le colonne sono per costruzione
		# frazionabili (larghezza >= LOT_SPLIT_MIN).
		var splittable: Array = []
		for i in range(blocks.size()):
			if blocks[i].size.x >= LOT_SPLIT_MIN:
				splittable.append(i)
		_shuffle(splittable, rng)
		var split_blocks: Array = [splittable[0], splittable[1]]
		for bi in range(blocks.size()):
			var block: Rect2 = blocks[bi]
			if split_blocks.has(bi):
				var lots := _split_block(block, rng)
				districts.append(_district_entry(ids[used], lots[0], roads, rng))
				used += 1
				districts.append(_district_entry(ids[used], lots[1], roads, rng))
				used += 1
			else:
				districts.append(_district_entry(ids[used], block, roads, rng))
				used += 1
	return {"roads": roads, "districts": districts}


# Layout predefinito/legacy: esattamente le costanti ROADS/DISTRICTS
# (salvataggi v0.4.x senza seme, continuità visiva).
static func legacy_layout() -> Dictionary:
	var districts: Array = []
	for d in DISTRICTS:
		districts.append({
			"id": String(d["id"]),
			"name": String(d["name"]),
			"rect": d["rect"],
			"color": d["color"],
		})
	return {"roads": ROADS.duplicate(), "districts": districts}


# Colonne libere tra le strade verticali: [x_iniziale, larghezza]. La via
# principale (orizzontale) è esclusa; contano solo le avenues verticali a
# piena altezza (size.y == GRID_H), ordinate ovest→est.
static func _avenue_columns(roads: Array) -> Array:
	var cols: Array = []
	var x := 0
	for r in roads:
		var rect: Rect2 = r
		if int(rect.size.y) != GRID_H:
			continue  # orizzontale (via principale): non divide le colonne
		if int(rect.position.x) > x:
			cols.append([x, int(rect.position.x) - x])
		x = int(rect.end.x)
	if x < GRID_W:
		cols.append([x, GRID_W - x])
	return cols


# Entry quartiere con id/nome/colore fissi (costanti DISTRICTS) e rettangolo
# del blocco, con margini SOLO sui lati rivolti al bordo mappa: i lati
# rivolti a una strada restano senza margine, così il lotto resta affacciato
# alla strada (come nel layout legacy) e la sua distanza dalla strada è 0.
# I margini sono limitati per non scendere sotto LOT_MIN per lato.
static func _district_entry(id: String, block: Rect2, roads: Array, rng: RandomNumberGenerator) -> Dictionary:
	var ref := district_by_id(id)
	var rect := Rect2(block)
	var ml := _edge_margin(block.position.x == 0.0, int(block.size.x), rng)
	var mt := _edge_margin(block.position.y == 0.0, int(block.size.y), rng)
	var mr := _edge_margin(block.end.x == float(GRID_W), int(block.size.x), rng)
	var mb := _edge_margin(block.end.y == float(GRID_H), int(block.size.y), rng)
	rect.position += Vector2(ml, mt)
	rect.size -= Vector2(ml + mr, mt + mb)
	return {"id": id, "name": String(ref["name"]), "rect": rect, "color": ref["color"]}


# Margine di un lato rivolto al bordo mappa: [0, LOT_MARGIN_MAX], ridotto per
# lasciare al lotto almeno LOT_MIN tile su quell'asse. I lati rivolti a una
# strada (condizione falsa) non hanno margine.
static func _edge_margin(faces_map_edge: bool, axis_size: int, rng: RandomNumberGenerator) -> int:
	if not faces_map_edge:
		return 0
	var room: int = axis_size - LOT_MIN
	if room <= 0:
		return 0
	return rng.randi_range(0, mini(LOT_MARGIN_MAX, room))


# Fraziona un blocco in due lotti verticali (vicolo di LOT_SPLIT_GAP tile tra
# i due). Entrambe le metà conservano l'altezza piena: restano affacciate
# sulla via principale del blocco.
static func _split_block(block: Rect2, rng: RandomNumberGenerator) -> Array:
	var w := int(block.size.x)
	var left_min := LOT_MIN
	var left_max := w - LOT_MIN - LOT_SPLIT_GAP
	var lw := rng.randi_range(left_min, left_max)
	var lots: Array = [
		Rect2(block.position.x, block.position.y, lw, block.size.y),
		Rect2(block.position.x + lw + LOT_SPLIT_GAP, block.position.y, w - lw - LOT_SPLIT_GAP, block.size.y),
	]
	return lots


# Fisher-Yates con RNG dedicato (deterministico per seme).
static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# --- Pad dei distributori ------------------------------------------------------

# Posto della macchina dentro un quartiere di un layout ARBITRARIO: il pad si
# affaccia sulla strada più vicina al lotto, sul bordo del lotto rivolto alla
# strada. Nessuna coordinata hardcoded: la posizione deriva dalla rete
# stradale del layout e dal rect del quartiere, quindi regge su qualsiasi
# layout generato (vedi layout_for_seed) e sul layout legacy.
static func pad_for_in(layout: Dictionary, district: Dictionary) -> Rect2:
	if district.is_empty():
		return Rect2()
	var roads: Array = layout.get("roads", [])
	return _pad_for_rect(district["rect"], roads)


# Legacy: posto della macchina sul layout predefinito (ROADS). Equivale a
# pad_for_in(legacy_layout(), district).
static func pad_for(district: Dictionary) -> Rect2:
	return _pad_for_rect(district["rect"], ROADS)


static func _pad_for_rect(r: Rect2, roads: Array) -> Rect2:
	if roads.is_empty():
		return Rect2()
	var road: Rect2 = roads[0]
	var best := _rect_distance(r, road)
	for candidate in roads:
		var d := _rect_distance(r, candidate)
		if d < best:
			best = d
			road = candidate
	if road.size.x >= road.size.y:
		# Strada orizzontale: pad sul bordo del lotto rivolto alla strada
		# (in basso se il lotto sta sopra, in alto se sta sotto).
		var cx := r.position.x + r.size.x / 2.0
		var py := r.end.y - 2.0 if r.position.y < road.position.y else r.position.y
		return Rect2(cx - 1.5, py, 3.0, 2.0)
	# Strada verticale: pad sul bordo laterale rivolto alla strada.
	var cy := r.position.y + r.size.y / 2.0
	var px := r.end.x - 3.0 if r.position.x < road.position.x else r.position.x
	return Rect2(px, cy - 1.0, 3.0, 2.0)


# Distanza minima fra due rettangoli in tile (0 se si toccano o si sovrappongono).
static func _rect_distance(a: Rect2, b: Rect2) -> float:
	var dx := maxf(maxf(a.position.x - b.end.x, b.position.x - a.end.x), 0.0)
	var dy := maxf(maxf(a.position.y - b.end.y, b.position.y - a.end.y), 0.0)
	return sqrt(dx * dx + dy * dy)


# Sovrapposizione STRETTA (interiori che si intersecano): due rettangoli che
# si toccano solo sul bordo NON risultano sovrapposti.
static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	return a.position.x < b.end.x and b.position.x < a.end.x \
			and a.position.y < b.end.y and b.position.y < a.end.y


# --- Validazione layout ---------------------------------------------------------

# Un layout generato (o legacy) è valido se non ha errori. Riusabile dai
# test: per i dettagli usare layout_errors().
static func validate_layout(layout: Dictionary) -> bool:
	return layout_errors(layout).is_empty()


# Validazione completa di un layout: ritorna la lista (vuota se valida) degli
# errori trovati, in italiano. Copre gli invarianti del generatore:
#   - chiavi "roads"/"districts" presenti e con il tipo giusto;
#   - strade: Rect2 a coordinate intere, dentro la griglia, allineate agli
#     assi, larghezza 2 tile (lunghezza >= 4); roads[0] orizzontale a tutta
#     larghezza; le altre verticali a tutta altezza;
#   - quartieri: esattamente sei, id unici e pari a GameData.LOCATIONS
#     (station/office/hospital/park/school/gym), nome/colore fissi, Rect2 a
#     coordinate intere dentro la griglia, lato >= 4;
#   - nessun quartiere sovrapposto a un altro quartiere o a una strada;
#   - ogni quartiere adiacente a una strada (distanza <= ADJACENT_MAX);
#   - pad_for_in valido: pad 3×2 dentro il lotto, dentro la griglia e senza
#     sovrapposizioni con strade o altri quartieri.
static func layout_errors(layout: Dictionary) -> Array:
	var errors: Array = []
	if typeof(layout) != TYPE_DICTIONARY:
		errors.append("layout: non è un Dictionary")
		return errors
	var roads_v: Variant = layout.get("roads", null)
	var districts_v: Variant = layout.get("districts", null)
	if typeof(roads_v) != TYPE_ARRAY:
		errors.append("layout: manca la chiave 'roads' (Array)")
		return errors
	if typeof(districts_v) != TYPE_ARRAY:
		errors.append("layout: manca la chiave 'districts' (Array)")
		return errors
	var roads: Array = roads_v
	var districts: Array = districts_v

	# --- Strade ---
	if roads.is_empty():
		errors.append("strade: rete vuota")
	for i in range(roads.size()):
		var rv: Variant = roads[i]
		if typeof(rv) != TYPE_RECT2:
			errors.append("strada %d: non è un Rect2" % i)
			continue
		var road: Rect2 = rv
		if not _is_tile_int(road.position) or not _is_tile_int(road.size):
			errors.append("strada %d: coordinate non intere" % i)
			continue
		if road.position.x < 0 or road.position.y < 0 or road.end.x > GRID_W or road.end.y > GRID_H:
			errors.append("strada %d: fuori dalla griglia %dx%d" % [i, GRID_W, GRID_H])
			continue
		var wide_x := int(road.size.x) == 2
		var wide_y := int(road.size.y) == 2
		if wide_x == wide_y:
			errors.append("strada %d: larghezza != 2 tile (o ambigua)" % i)
			continue
		var long_dim := int(maxf(road.size.x, road.size.y))
		if long_dim < 4:
			errors.append("strada %d: lunghezza minima 4 tile" % i)
			continue
		if i == 0:
			# Via principale: orizzontale, a tutta larghezza.
			if not wide_y or int(road.size.x) != GRID_W:
				errors.append("strada 0: la via principale deve essere orizzontale e a tutta larghezza")
		else:
			# Avenues: verticali, piene altezza.
			if not wide_x or int(road.size.y) != GRID_H:
				errors.append("strada %d: le avenues verticali devono essere piene altezza" % i)

	# --- Quartieri: numero, id unici e noti ---
	if districts.size() != DISTRICTS.size():
		errors.append("quartieri: attesi %d, trovati %d" % [DISTRICTS.size(), districts.size()])
	var seen: Dictionary = {}
	for i in range(districts.size()):
		var dv: Variant = districts[i]
		if typeof(dv) != TYPE_DICTIONARY:
			errors.append("quartiere %d: non è un Dictionary" % i)
			continue
		var d: Dictionary = dv
		var id := String(d.get("id", ""))
		if not _is_known_district(id):
			errors.append("quartiere %d: id sconosciuto '%s'" % [i, id])
			continue
		if seen.has(id):
			errors.append("quartiere %d: id duplicato '%s'" % [i, id])
			continue
		seen[id] = true
		var ref := district_by_id(id)
		if String(d.get("name", "")) != String(ref["name"]):
			errors.append("quartiere '%s': nome non fisso ('%s')" % [id, String(d.get("name", ""))])
		var col: Variant = d.get("color", null)
		if typeof(col) != TYPE_COLOR or col != ref["color"]:
			errors.append("quartiere '%s': colore non fisso" % id)
		var rectv: Variant = d.get("rect", null)
		if typeof(rectv) != TYPE_RECT2:
			errors.append("quartiere '%s': manca il rect (Rect2)" % id)
			continue
		var rect: Rect2 = rectv
		if not _is_tile_int(rect.position) or not _is_tile_int(rect.size):
			errors.append("quartiere '%s': coordinate non intere" % id)
			continue
		if rect.position.x < 0 or rect.position.y < 0 or rect.end.x > GRID_W or rect.end.y > GRID_H:
			errors.append("quartiere '%s': fuori dalla griglia %dx%d" % [id, GRID_W, GRID_H])
			continue
		if rect.size.x < 4 or rect.size.y < 4:
			errors.append("quartiere '%s': lotto troppo piccolo (%s)" % [id, str(rect.size)])
			continue
		# Non sovrapposizione con le strade.
		for j in range(roads.size()):
			if typeof(roads[j]) != TYPE_RECT2:
				continue
			if _rects_overlap(rect, roads[j]):
				errors.append("quartiere '%s': sovrapposto alla strada %d" % [id, j])
		# Adiacenza a una strada.
		var nearest := INF
		for j in range(roads.size()):
			if typeof(roads[j]) != TYPE_RECT2:
				continue
			nearest = minf(nearest, _rect_distance(rect, roads[j]))
		if nearest > ADJACENT_MAX:
			errors.append("quartiere '%s': non adiacente a una strada (distanza %.1f)" % [id, nearest])
		# Pad valido: dentro il lotto, dentro la griglia, senza sovrapposizioni.
		var pad := pad_for_in(layout, d)
		if pad.size.x != 3.0 or pad.size.y != 2.0:
			errors.append("quartiere '%s': pad non 3×2" % id)
		elif pad.position.x < rect.position.x - 0.001 or pad.position.y < rect.position.y - 0.001 \
				or pad.end.x > rect.end.x + 0.001 or pad.end.y > rect.end.y + 0.001:
			errors.append("quartiere '%s': pad fuori dal lotto" % id)
		elif pad.position.x < 0 or pad.position.y < 0 or pad.end.x > GRID_W or pad.end.y > GRID_H:
			errors.append("quartiere '%s': pad fuori dalla griglia" % id)
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(pad, roads[j]):
				errors.append("quartiere '%s': pad sovrapposto alla strada %d" % [id, j])

	# --- Sovrapposizioni quartiere-quartiere ---
	for i in range(districts.size()):
		var di: Variant = districts[i]
		if typeof(di) != TYPE_DICTIONARY or typeof(di.get("rect", null)) != TYPE_RECT2:
			continue
		for j in range(i + 1, districts.size()):
			var dj: Variant = districts[j]
			if typeof(dj) != TYPE_DICTIONARY or typeof(dj.get("rect", null)) != TYPE_RECT2:
				continue
			if _rects_overlap(di["rect"], dj["rect"]):
				errors.append("quartieri '%s' e '%s': sovrapposti" % [String(di["id"]), String(dj["id"])])
	# --- Pad contro gli altri quartieri ---
	for i in range(districts.size()):
		var di: Variant = districts[i]
		if typeof(di) != TYPE_DICTIONARY or typeof(di.get("rect", null)) != TYPE_RECT2:
			continue
		var pad := pad_for_in(layout, di)
		for j in range(districts.size()):
			if i == j:
				continue
			var dj: Variant = districts[j]
			if typeof(dj) != TYPE_DICTIONARY or typeof(dj.get("rect", null)) != TYPE_RECT2:
				continue
			if _rects_overlap(pad, dj["rect"]):
				errors.append("quartiere '%s': pad sovrapposto al quartiere '%s'" % [String(di["id"]), String(dj["id"])])
	return errors


static func _is_known_district(id: String) -> bool:
	for d in DISTRICTS:
		if String(d["id"]) == id:
			return true
	return false


# Coordinate/dimensioni "interi" (i float con parte frazionaria zero vanno bene:
# il JSON può restituire entrambi, come in SaveSystem._is_int).
static func _is_tile_int(v: Vector2) -> bool:
	return is_equal_approx(v.x, floorf(v.x)) and is_equal_approx(v.y, floorf(v.y))
