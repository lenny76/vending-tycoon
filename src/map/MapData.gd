class_name MapData
extends RefCounted

# ---------------------------------------------------------------------------
# Mappa della città — Fase 1: layout fisso defined a mano.
# La generazione procedurale (sempre diversa) arriverà più tardi.
# Tutte le coordinate sono in TILE (unità mondo);CityMap le moltiplica per TILE.
# ---------------------------------------------------------------------------

const TILE := 16                    # lato di una tile in unità mondo
const GRID_W := 48                  # mappa in tile — larghezza
const GRID_H := 30                  # mappa in tile — altezza
const WORLD_W := TILE * GRID_W      # 768
const WORLD_H := TILE * GRID_H      # 480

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

# Strade (rettangoli in tile): griglia a croce che separa i quartieri.
const ROADS := [
	Rect2(0, 14, GRID_W, 2),     # strada orizzontale principale
	Rect2(15, 0, 2, GRID_H),     # verticale sinistra
	Rect2(31, 0, 2, GRID_H),     # verticale destra
]

# Quartieri: uno per locazione di GameData.LOCATIONS.
# rect = lotto (tile) · color = accento/inquilino del quartiere.
const DISTRICTS := [
	{"id": "station",  "name": "Stazione",  "rect": Rect2(1, 1, 14, 13),  "color": Color8(92, 122, 162)},
	{"id": "office",   "name": "Ufficio",   "rect": Rect2(17, 1, 14, 13), "color": Color8(152, 132, 102)},
	{"id": "hospital", "name": "Ospedale",  "rect": Rect2(33, 1, 14, 13), "color": Color8(150, 190, 212)},
	{"id": "park",     "name": "Parco",     "rect": Rect2(1, 16, 14, 13), "color": Color8(72, 152, 82)},
	{"id": "school",   "name": "Scuola",    "rect": Rect2(17, 16, 14, 13), "color": Color8(202, 122, 72)},
	{"id": "gym",      "name": "Palestra",  "rect": Rect2(33, 16, 14, 13), "color": Color8(162, 112, 182)},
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


# Posto della macchina dentro un quartiere: affaccia sulla strada principale.
# I quartieri sopra la strada orizzontale hanno il pad in basso, quelli
# sotto l'hanno in alto — così i distributori Affacciano tutti la "via".
static func pad_for(district: Dictionary) -> Rect2:
	var r: Rect2 = district["rect"]
	var cx := r.position.x + r.size.x / 2.0
	var above_road := r.position.y < 14.0
	var py := 12.0 if above_road else 16.0
	return Rect2(cx - 1.5, py, 3.0, 2.0)