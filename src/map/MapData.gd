class_name MapData
extends RefCounted

# ---------------------------------------------------------------------------
# Mappa della città — Fase 1: layout fisso defined a mano.
# La generazione procedurale (sempre diversa) arriverà più tardi.
# Tutte le coordinate sono in TILE (unità mondo);CityMap le moltiplica per TILE.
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

# Strade (rettangoli in tile): la griglia che serve i 6 quartieri.
# La via principale è orizzontale e attraversa tutta la mappa: i pad dei
# distributori si affacciano su di essa. Due avenues verticali la dividono
# in tre zone; ogni quartiere confina con la via principale e con una o più
# verticali. L'ordine conta per pad_for(): la prima strada vince i pareggi.
const ROADS := [
	Rect2(0, 19, GRID_W, 2),     # via principale (orizzontale)
	Rect2(20, 0, 2, GRID_H),     # verticale ovest
	Rect2(42, 0, 2, GRID_H),     # verticale est
]

# Quartieri: uno per locazione di GameData.LOCATIONS.
# rect = lotto (tile) · color = accento/inquilino del quartiere.
const DISTRICTS := [
	{"id": "station",  "name": "Stazione",  "rect": Rect2(1, 1, 19, 18),  "color": Color8(92, 122, 162)},
	{"id": "office",   "name": "Ufficio",   "rect": Rect2(22, 1, 20, 18), "color": Color8(152, 132, 102)},
	{"id": "hospital", "name": "Ospedale",  "rect": Rect2(44, 1, 19, 18), "color": Color8(150, 190, 212)},
	{"id": "park",     "name": "Parco",     "rect": Rect2(1, 21, 19, 18), "color": Color8(72, 152, 82)},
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


static func district_by_id(id: String) -> Dictionary:
	for d in DISTRICTS:
		if d["id"] == id:
			return d
	return {}


# Posto della macchina dentro un quartiere: il pad si affaccia sulla strada
# più vicina al lotto, sul bordo del lotto rivolto alla strada. Nessuna
# coordinata hardcoded: la posizione deriva da ROADS e dal rect del quartiere,
# quindi regge anche se la rete stradale viene spostata o allargata.
static func pad_for(district: Dictionary) -> Rect2:
	var r: Rect2 = district["rect"]
	var road: Rect2 = ROADS[0]
	var best := _rect_distance(r, road)
	for candidate in ROADS:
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