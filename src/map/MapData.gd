class_name MapData
extends RefCounted

# ---------------------------------------------------------------------------
# Mappa della città — layout predefinito/legacy + generazione deterministica
# dei layout alternativi dal seme di partita (v0.5.0) + città espansa 128×152
# (world_version 2).
# Tutte le coordinate sono in TILE (unità mondo); CityMap le moltiplica per TILE.
#
# Contratto del layout (chiavi del Dictionary restituito da layout_for_seed /
# generate_layout):
#   "roads":     Array di Rect2 in tile — la rete stradale. L'ordine conta per
#                pad_for_in(): la prima strada vince i pareggi di distanza.
#                v1: roads[0] è la via principale orizzontale a tutta larghezza,
#                seguono le avenues verticali a piena altezza, ovest→est.
#                v2: i quattro viali assiali sono i primi; seguono le strade
#                locali sulle sponde e i due ponti (fino a y 104).
#   "districts": Array di {id: String, name: String, rect: Rect2, color: Color}
#                — v1: i sei quartieri di GameData.LOCATIONS, id fissi
#                station/office/hospital/park/school/gym (DISTRICT_SIGN_FRAMES
#                e DISTRICTS dipendono da essi); v2: i 48 di DISTRICTS_V2 (i
#                sei legacy più GameData.EXPANDED_LOCATIONS).
#                Nomi e colori sono fissi (costanti DISTRICTS / DISTRICTS_V2).
#                v2: lotti COMPATTI — strisce di 8 tile che toccano un viale
#                assiale, isolati da tessuto urbano decorativo e dai lotti
#                sede; ogni lotto v0.8.0 è stato ridotto alla sua metà ovest
#                (vicolo di 1 tile) e la metà est è un nuovo lotto.
#   "grid_w"/"grid_h"/"world_w"/"world_h": dimensioni della griglia (tile) e
#                del mondo (px). v1: 64×40 / 1024×640; v2: 128×152 / 2048×2432;
#                v3: 192×232 / 3072×3712.
#   "world_version": 1 (legacy), 2 (città espansa), 3 (world v3, issue #62),
#                4 (isolati con fronti indipendenti, issue #73) o 5 (tessuto
#                compatto con "block_zones"/"isolati", mondo di default).
#   Solo v2: "river" (Rect2 fiume), "bridges" (Array di 2 Rect2), "blocks"
#                (Array di Rect2 — blocchi urbani interni decorativi, zona
#                posizionale via block_zone_v2/BLOCK_ZONES_V2 dalla v0.8.5),
#                "hq_sites" (Array di {id: String, name: String, rect: Rect2}
#                — i tre lotti sede edificabili, id/nomi fissi come
#                GameData.HQ_SITES; v1 NON ha questa chiave).
#
# Invarianti garantite per OGNI layout (verificate da layout_errors/
# validate_layout, version-aware):
#   - griglia fissa (64×40 in v1, 128×152 in v2); tutte le figure dentro la
#     griglia, coordinate intere, strade allineate agli assi e larghe 2 tile;
#   - quartieri: rettangoli non sovrapposti tra loro, alle strade, (v2) al
#     fiume e ai blocchi urbani; (v2: ogni lotto è una striscia di 8 tile che
#     tocca un viale assiale — distretto compatto, non lastra di pieno blocco);
#   - ogni quartiere adiacente a una strada (distanza ≤ ADJACENT_MAX) e
#     pad_for_in deriva un pad 3×2 valido (dentro il lotto, rivolto alla strada);
#   - (v2) lotti sede: esattamente tre, id/nomi fissi, rect interi dentro la
#     griglia, senza sovrapposizioni (quartieri, strade, fiume, tessuto, fra
#     loro) e adiacenti a una strada (distanza ≤ ADJACENT_MAX).
#
# Determinismo: layout_for_seed(seed) e layout_for_seed(seed, 1) sono il
# generatore storico v0.5.0 invariato (seme 0 = costanti legacy); la città
# espansa v2 ha geometria FISSA (indipendente dal seme): il seme varia solo i
# cosmetici disegnati da CityMap (luci finestre, tessuto urbano, passanti).
#
# Scoping: l'economia (GameData.LOCATIONS / EXPANDED_LOCATIONS: traffico,
# canoni, preferiti) resta FISSA e indipendente dal layout — i salvataggi
# referenziano id locazione e le definizioni non sono serializzate. La varietà
# è SPAZIALE.
# ---------------------------------------------------------------------------

const TILE := 16                    # lato di una tile in unità mondo
const GRID_W := 64                  # mappa in tile — larghezza
const GRID_H := 40                  # mappa in tile — altezza
const WORLD_W := TILE * GRID_W      # 1024
const WORLD_H := TILE * GRID_H      # 640

# Palette flat moderno (guida assets/style/style_guide_flat_moderno.md §1):
# 2-3 toni per superficie, ombre morbide blu-notte #0A0E16 verso sud-est,
# nessun outline nero. Gli idi restano quelli della palette precedente.
const COL := {
	"bg":            Color8(22, 26, 34),      # #161A22
	"ground":        Color8(111, 145, 89),    # #6F9159 erba base
	"ground_light":  Color8(133, 167, 110),   # #85A76E erba chiara (luce nord)
	"road":          Color8(71, 76, 86),      # #474C56 asfalto (sud/base)
	"road_light":    Color8(86, 91, 102),     # #565B66 asfalto (nord/luce)
	"sidewalk":      Color8(186, 181, 167),   # #BAB5A7 marciapiede (sud)
	"sidewalk_light": Color8(201, 196, 182),  # #C9C4B6 marciapiede (nord)
	"curb":          Color8(169, 164, 150),   # #A9A496 cordolo / bordo sud
	"road_line":     Color8(228, 197, 96),    # #E4C560 triglia centrale
	"water":         Color8(62, 124, 160),    # #3E7CA0 fiume base
	"water_deep":    Color8(46, 99, 134),     # #2E6386 fiume profondo
	"water_shine":   Color8(127, 183, 207),   # #7FB7CF riflesso / shine
	"shadow":        Color8(10, 14, 22),      # #0A0E16 ombra morbida (mai nero puro)
	"machine":       Color8(222, 78, 72),     # #DE4E48 corpo distributore (nord/luce)
	"machine_d":     Color8(168, 49, 49),     # #A83131 facciata sud
	"machine_g":     Color8(237, 239, 242),   # #EDEFF2 trim / dettagli chiari
	"highlight":     Color8(250, 221, 96),    # #FADD60
	"locked":        Color8(26, 30, 40, 160),
	"text":          Color8(240, 240, 235),
	"text_dim":      Color8(176, 180, 188),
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

# --- Città espansa (world_version = 2) ---------------------------------------
# Issue #55: la città originale (y 0..104) è immutata; a sud aggiungiamo
# due viali, due fasce di quartieri e altro tessuto urbano. Solo le strade
# locali della sponda sud proseguono oltre y 104, non gli assi dei ponti.
# I quattro viali precedono le verticali: così, a parità di distanza,
# pad_for_in orienta i pad di tutti i lotti verso il loro viale.
const GRID_W2 := 128                 # mappa v2 in tile — larghezza
const GRID_H2 := 152                 # mappa v2 in tile — altezza
const WORLD_W2 := TILE * GRID_W2     # 2048
const WORLD_H2 := TILE * GRID_H2     # 2432

const RIVER_V2 := Rect2(0, 48, GRID_W2, 8)        # fiume: righe 48..55
const BRIDGE_W_V2 := Rect2(30, 0, 2, 104)         # ponte ovest
const BRIDGE_E_V2 := Rect2(86, 0, 2, 104)         # ponte est
const ARTERY_N_V2 := Rect2(0, 30, GRID_W2, 2)     # viale nord
const ARTERY_S_V2 := Rect2(0, 72, GRID_W2, 2)     # viale sud
const ARTERY_C_V2 := Rect2(0, 104, GRID_W2, 2)    # viale fascia C
const ARTERY_D_V2 := Rect2(0, 122, GRID_W2, 2)    # viale fascia D

const ROADS_V2 := [
	ARTERY_N_V2, ARTERY_S_V2, ARTERY_C_V2, ARTERY_D_V2,
	Rect2(14, 0, 2, 48), Rect2(58, 0, 2, 48), Rect2(106, 0, 2, 48),   # locali nord (0..48)
	Rect2(14, 56, 2, GRID_H2 - 56), Rect2(58, 56, 2, GRID_H2 - 56), Rect2(106, 56, 2, GRID_H2 - 56),
	BRIDGE_W_V2, BRIDGE_E_V2,
]

# Blocchi urbani interni (decorativi, nessun quartiere): le fasce tra i bordi
# mappa e i viali, più le due fasce centrali (tra i quartieri compatti e il
# fiume), ripartite dalle strade locali e dai ponti. La densificazione v0.8.4
# riempie i ritagli lasciati dai lotti sede compattati con tre tessuti (est di
# hq_centro, est di hq_periferia, ovest di hq_quartiere): 24 blocchi originali,
# a cui si aggiungono 12 blocchi tra e sotto le fasce C e D.
# CityMap li riempie di tessuto urbano deterministico (edifici, alberi, piazze).
# Dalla v0.8.5 ogni blocco ha una zona posizionale (block_zone_v2, chiavi di
# BLOCK_ZONES_V2): residenziale ovest/nord-ovest, commerciale centrale,
# industriale sud-est/Fabbrica, verde cuscinetto tra i gruppi.
# I rettangoli attorno ai lotti sede conservano la zona del blocco originario.
# Issue #26: le due fasce di bordo (nord y 0..30, sud y 74..104) sono alte 30
# tile; le fasce attorno al fiume restano di 8 tile (y 40..48 e 56..64).
const BLOCKS_V2 := [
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
	# Due vicoli spezzano i segmenti centrali più larghi nelle nuove fasce.
	Rect2(0, 114, 14, 8), Rect2(16, 114, 21, 8),
	Rect2(38, 114, 20, 2), Rect2(38, 116, 10, 6),
	Rect2(60, 114, 23, 8), Rect2(84, 114, 22, 2),
	Rect2(84, 116, 4, 6), Rect2(98, 116, 8, 6), Rect2(108, 114, 20, 8),
	Rect2(0, 132, 14, 20), Rect2(16, 132, 21, 20), Rect2(38, 132, 20, 20),
	Rect2(60, 132, 23, 4), Rect2(70, 136, 13, 6), Rect2(60, 142, 23, 10),
	Rect2(84, 132, 22, 20), Rect2(108, 132, 20, 20),
]

# Zone dei blocchi urbani della città espansa (v0.8.5): ogni blocco di
# BLOCKS_V2 appartiene a un gruppo posizionale — GRUPPI CONTIGUI E FISSI,
# nessuna assegnazione casuale. La geometria v2 non dipende dal seme, quindi
# le zone sono identiche per ogni seme. Le chiavi ammesse sono solo queste
# (vedi block_zone_v2):
#   "residential" — ovest e nord-ovest: colonna ovest (centro x < 30) e
#                   angolo nord-ovest;
#   "commercial"  — fascia centrale intorno ai viali assiali: fascia nord
#                   (est della colonna residenziale), fascia media sopra il
#                   fiume e striscia ovest della sponda sud (x 32..58);
#   "industrial"  — sud-est e attorno alla Fabbrica: sponda sud e fascia sud
#                   da x = 58 in poi (il blocco 60,44 tocca la Fabbrica);
#   "green"       — cuscinetti tra i gruppi residenziale/commerciale e
#                   residenziale/industriale.
const BLOCK_ZONES_V2 := ["residential", "commercial", "industrial", "green"]

# I 48 quartieri della città espansa: i sei legacy per primi
# (id/nome identici a DISTRICTS, geometria v2; i colori sono la versione
# evoluta della palette flat moderno, guida §6 — la palette legacy v1 resta
# invariata in DISTRICTS), seguíti dai sei di
# GameData.EXPANDED_LOCATIONS (v0.8.0) e dai dodici lotti "quartiere" v0.8.4
# (id e nomi combaciano con l'economia). Densità v0.8.4: ogni lotto v0.8.0 è
# stato diviso a metà — la metà OVEST tiene il vecchio id, un vicolo di 1 tile
# separa le metà e la metà EST diventa un nuovo lotto (gruppo nord poi sud, da
# ovest a est). Geometria compatta: strisce di 8 tile che toccano un viale
# assiale (issue #26: nord y 32..39, sud y 64..71) — entrambe le metà tengono
# l'altezza della striscia, così restano affacciate al viale (pad 3×2 valido).
# Niente più lastre di pieno blocco: la città si legge da lontano e i lotti
# cliccabili si restringono. I 24 lotti originali restano immutati; nelle
# fasce C e D ogni fronte è largo almeno 3 tile per distributore previsto.
const DISTRICTS_V2 := [
	{"id": "station",       "name": "Stazione",           "rect": Rect2(16, 32, 6, 8),  "color": Color8(109, 146, 192)}, # #6D92C0
	{"id": "office",        "name": "Ufficio",            "rect": Rect2(32, 32, 12, 8), "color": Color8(180, 151, 103)}, # #B49767
	{"id": "hospital",      "name": "Ospedale",           "rect": Rect2(60, 32, 12, 8), "color": Color8(143, 196, 226)}, # #8FC4E2
	{"id": "park",          "name": "Parco",              "rect": Rect2(0, 32, 6, 8),   "color": Color8(85, 168, 99)},   # #55A863
	{"id": "school",        "name": "Scuola",             "rect": Rect2(88, 32, 8, 8),  "color": Color8(208, 130, 78)},  # #D0824E
	{"id": "gym",           "name": "Palestra",           "rect": Rect2(108, 32, 9, 8), "color": Color8(168, 124, 196)}, # #A87CC4
	{"id": "supermarket",   "name": "Supermercato",       "rect": Rect2(0, 64, 6, 8),   "color": Color8(232, 188, 85)},  # #E8BC55
	{"id": "stadium",       "name": "Stadio",             "rect": Rect2(16, 64, 6, 8),  "color": Color8(95, 196, 146)},  # #5FC492
	{"id": "university",    "name": "Università",         "rect": Rect2(32, 64, 12, 8), "color": Color8(106, 106, 192)}, # #6A6AC0
	{"id": "factory",       "name": "Fabbrica",           "rect": Rect2(60, 64, 12, 8), "color": Color8(155, 160, 170)}, # #9BA0AA
	{"id": "mall",          "name": "Centro commerciale", "rect": Rect2(88, 64, 8, 8),  "color": Color8(88, 188, 200)},  # #58BCC8
	{"id": "bus_terminal",  "name": "Autostazione",       "rect": Rect2(108, 64, 9, 8), "color": Color8(217, 126, 98)},  # #D97E62
	# Lotti "quartiere" — metà est della divisione (nord, ovest→est).
	{"id": "market",        "name": "Mercato",            "rect": Rect2(7, 32, 7, 8),   "color": Color8(224, 154, 94)},  # #E09A5E
	{"id": "clinic",        "name": "Clinica",            "rect": Rect2(23, 32, 7, 8),  "color": Color8(191, 221, 234)}, # #BFDDEA
	{"id": "library",       "name": "Biblioteca",         "rect": Rect2(45, 32, 13, 8), "color": Color8(126, 111, 190)}, # #7E6FBE
	{"id": "museum",        "name": "Museo",              "rect": Rect2(73, 32, 13, 8), "color": Color8(201, 174, 110)}, # #C9AE6E
	{"id": "sports_center", "name": "Palazzetto",         "rect": Rect2(97, 32, 9, 8),  "color": Color8(98, 180, 228)},  # #62B4E4
	{"id": "bakery",        "name": "Panificio",          "rect": Rect2(118, 32, 10, 8), "color": Color8(239, 208, 154)}, # #EFD09A
	# Lotti "quartiere" — metà est della divisione (sud, ovest→est).
	{"id": "cinema",        "name": "Cinema",             "rect": Rect2(7, 64, 7, 8),   "color": Color8(146, 98, 184)},  # #9262B8
	{"id": "workshop",      "name": "Officina",           "rect": Rect2(23, 64, 7, 8),  "color": Color8(120, 130, 143)}, # #78828F
	{"id": "swimming_pool", "name": "Piscina",            "rect": Rect2(45, 64, 13, 8), "color": Color8(98, 220, 236)},  # #62DCEC
	{"id": "post_office",   "name": "Posta",              "rect": Rect2(73, 64, 13, 8), "color": Color8(212, 96, 106)},  # #D4606A
	{"id": "hotel",         "name": "Albergo",            "rect": Rect2(97, 64, 9, 8),  "color": Color8(224, 156, 189)}, # #E09CBD
	{"id": "coworking",     "name": "Coworking",          "rect": Rect2(118, 64, 10, 8), "color": Color8(156, 196, 112)}, # #9CC470
	# Fascia C (ovest→est).
	{"id": "theater",       "name": "Teatro",            "rect": Rect2(0, 106, 6, 8),    "color": Color8(168, 124, 196)},
	{"id": "pharmacy",      "name": "Farmacia",          "rect": Rect2(7, 106, 7, 8),    "color": Color8(143, 196, 226)},
	{"id": "pizzeria",      "name": "Pizzeria",          "rect": Rect2(16, 106, 9, 8),   "color": Color8(208, 130, 78)},
	{"id": "metro",         "name": "Metro",             "rect": Rect2(26, 106, 9, 8),   "color": Color8(109, 146, 192)},
	{"id": "council",       "name": "Municipio",         "rect": Rect2(36, 106, 9, 8),   "color": Color8(180, 151, 103)},
	{"id": "gallery",       "name": "Galleria d'arte",   "rect": Rect2(46, 106, 12, 8),  "color": Color8(168, 124, 196)},
	{"id": "planetarium",   "name": "Planetario",        "rect": Rect2(60, 106, 9, 8),   "color": Color8(109, 146, 192)},
	{"id": "academy",       "name": "Accademia",         "rect": Rect2(70, 106, 9, 8),   "color": Color8(208, 130, 78)},
	{"id": "research",      "name": "Centro ricerche",   "rect": Rect2(80, 106, 12, 8),  "color": Color8(143, 196, 226)},
	{"id": "nightclub",     "name": "Discoteca",         "rect": Rect2(93, 106, 13, 8),  "color": Color8(168, 124, 196)},
	{"id": "courthouse",    "name": "Tribunale",         "rect": Rect2(108, 106, 9, 8),  "color": Color8(180, 151, 103)},
	{"id": "florist",       "name": "Fioraio",           "rect": Rect2(118, 106, 10, 8), "color": Color8(85, 168, 99)},
	# Fascia D (ovest→est).
	{"id": "fish_market",   "name": "Pescheria",         "rect": Rect2(0, 124, 6, 8),    "color": Color8(143, 196, 226)},
	{"id": "lido",          "name": "Lido",              "rect": Rect2(7, 124, 7, 8),    "color": Color8(180, 151, 103)},
	{"id": "harbor",        "name": "Porto",             "rect": Rect2(16, 124, 9, 8),   "color": Color8(109, 146, 192)},
	{"id": "bike_shop",     "name": "Negozio bici",       "rect": Rect2(26, 124, 9, 8),   "color": Color8(208, 130, 78)},
	{"id": "botanical",     "name": "Orto botanico",     "rect": Rect2(36, 124, 9, 8),   "color": Color8(85, 168, 99)},
	{"id": "convention",    "name": "Centro congressi",  "rect": Rect2(46, 124, 12, 8),  "color": Color8(180, 151, 103)},
	{"id": "brewery",       "name": "Birrificio",        "rect": Rect2(60, 124, 9, 8),   "color": Color8(208, 130, 78)},
	{"id": "observatory",   "name": "Osservatorio",      "rect": Rect2(70, 124, 9, 8),   "color": Color8(168, 124, 196)},
	{"id": "ice_rink",      "name": "Pattinaggio",       "rect": Rect2(80, 124, 12, 8),  "color": Color8(143, 196, 226)},
	{"id": "tech_hub",      "name": "Polo tecnologico",  "rect": Rect2(93, 124, 13, 8),  "color": Color8(85, 168, 99)},
	{"id": "tram_depot",    "name": "Deposito tram",     "rect": Rect2(108, 124, 9, 8),  "color": Color8(109, 146, 192)},
	{"id": "spa",           "name": "Terme",            "rect": Rect2(118, 124, 10, 8), "color": Color8(168, 124, 196)},
]

# I tre lotti sede della città espansa: lotti edificabili cliccabili, in
# posizione fissa — il giocatore ne compra UNO per la propria sede (la bilancia
# economica sta in GameData.HQ_SITES: id e nomi combaciano, verificato dai
# test). I lotti NON sono quartieri economici: nessun pad, nessuna concessione
# — il click apre il modal sede di Main (segnale CityMap hq_site_clicked).
# Dimensione compatta (10×6 tile); i ritagli attorno sono
# riempiti di tessuto urbano (BLOCKS_V2). Geometria fissa come il resto di v2;
# ogni lotto tocca una strada locale (distanza 0 ≤ ADJACENT_MAX) e non si
# sovrappone a quartieri, strade, fiume o tessuto. Issue #26: y aggiornate
# alla mappa 128×104 (una fascia centrale attorno al fiume: y 41..47 e 57..63).
const HQ_SITES_V2 := [
	{"id": "hq_centro",    "name": "Garage centrale",       "rect": Rect2(60, 41, 10, 6)},
	{"id": "hq_quartiere", "name": "Deposito di quartiere", "rect": Rect2(48, 57, 10, 6)},
	{"id": "hq_periferia", "name": "Capannone periferico",  "rect": Rect2(108, 41, 10, 6)},
	{"id": "hq_sud_a", "name": "Lotto sud A", "rect": Rect2(48, 116, 10, 6)},
	{"id": "hq_sud_b", "name": "Lotto sud B", "rect": Rect2(88, 116, 10, 6)},
	{"id": "hq_sud_c", "name": "Lotto sud C", "rect": Rect2(60, 136, 10, 6)},
	{"id": "hq_ovest", "name": "Lotto ovest", "rect": Rect2(32, 12, 10, 6)},
	{"id": "hq_est", "name": "Lotto est", "rect": Rect2(108, 84, 10, 6)},
]

# --- Città ancora più grande (world_version = 3) -------------------------------
# Issue #62 (world v3): la regione v2 (y 0..152) è traslata di V3_OX=32 verso
# est e a sud si aggiungono tre fasce di lotti (E y 152, F y 184, G y 212) con
# le proprie arterie orizzontali a tutta larghezza. Griglia 192×232 tile
# (mondo 3072×3712 px, ~2,3× l'area di v2). Geometria FISSA come in v2: il
# seme non ne varia nulla. Le costanti v1/v2 restano intatte: i dati v3 sono
# derivati da DISTRICTS_V2/HQ_SITES_V2/BLOCKS_V2/ROADS_V2 con offset
# (vedi expanded_v3_layout) più le costanti nuove qui sotto.
const V3_OX := 32                     # offset OVEST della regione v2 in v3
const GRID_W3 := 192                  # mappa v3 in tile — larghezza
const GRID_H3 := 232                  # mappa v3 in tile — altezza
const WORLD_W3 := TILE * GRID_W3      # 3072
const WORLD_H3 := TILE * GRID_H3      # 3712

const RIVER_V3 := Rect2(0, 48, GRID_W3, 8)   # fiume esteso a tutta larghezza
const BRIDGE_W_V3 := Rect2(62, 0, 2, 104)    # ponte ovest (v2 30 + V3_OX)
const BRIDGE_E_V3 := Rect2(118, 0, 2, 104)   # ponte est (v2 86 + V3_OX)
const BRIDGE_E2_V3 := Rect2(172, 0, 2, 104)  # nuovo ponte est
const ARTERY_N_V3 := Rect2(0, 30, GRID_W3, 2)   # viale nord (esteso)
const ARTERY_S_V3 := Rect2(0, 72, GRID_W3, 2)   # viale sud (esteso)
const ARTERY_C_V3 := Rect2(0, 104, GRID_W3, 2)  # viale fascia C (esteso)
const ARTERY_D_V3 := Rect2(0, 122, GRID_W3, 2)  # viale fascia D (esteso)
const ARTERY_E_V3 := Rect2(0, 150, GRID_W3, 2)  # nuova arteria fascia E
const ARTERY_F_V3 := Rect2(0, 182, GRID_W3, 2)  # nuova arteria fascia F
const ARTERY_G_V3 := Rect2(0, 210, GRID_W3, 2)  # nuova arteria fascia G

# Strade v3: le sette arterie orizzontali precedono le locali e i ponti —
# a parità di distanza il pad si orienta sull'arteria della propria fascia.
const ROADS_V3 := [
	ARTERY_N_V3, ARTERY_S_V3, ARTERY_C_V3, ARTERY_D_V3,
	ARTERY_E_V3, ARTERY_F_V3, ARTERY_G_V3,
	Rect2(46, 0, 2, 48), Rect2(90, 0, 2, 48), Rect2(138, 0, 2, 48),   # locali nord (0..48)
	Rect2(46, 56, 2, GRID_H3 - 56), Rect2(90, 56, 2, GRID_H3 - 56), Rect2(138, 56, 2, GRID_H3 - 56),
	BRIDGE_W_V3, BRIDGE_E_V3, BRIDGE_E2_V3,
]

# Le 24 nuove locazioni di world v3 (issue #62): tre fasce sud (E y 152,
# F y 184, G y 212), otto lotti per fascia — due per colonna fra le verticali
# x=46,90,138 (col0 x 0..46: 22+vicolo 1+23; col1 x 48..90: 20+1+21;
# col2 x 92..138: 22+1+23; col3 x 140..192: 25+1+26). Strisce di 8 tile che
# toccano l'arteria della propria fascia (distanza 0). Nomi in italiano,
# colori per famiglia riusati dalla palette di DISTRICTS_V2. I max_machines
# attesi (tabella docs/analisi_mappa_v3.md: airport/business_park 4;
# community_center/aquarium/science_museum/food_hall/hostel/water_park/
# marina/logistics_hub 3; gli altri 2) sono verificati dai test: ogni lotto
# ha larghezza >= 3×max (7+ slot fisici). L'allineamento a GameData arriverà
# in fase core (GameData.V3_LOCATIONS): il validatore v3 lo controlla solo
# quando location_def(id) è non vuoto.
const DISTRICTS_V3_NEW := [
	# Fascia E (y 152..160), ovest→est.
	{"id": "airport",          "name": "Aeroporto",           "rect": Rect2(0, 152, 22, 8),   "color": Color8(109, 146, 192)}, # pubblico #6D92C0
	{"id": "high_school",      "name": "Liceo",               "rect": Rect2(23, 152, 23, 8),  "color": Color8(208, 130, 78)},  # scuola #D0824E
	{"id": "dental_clinic",    "name": "Studio dentistico",   "rect": Rect2(48, 152, 20, 8),  "color": Color8(143, 196, 226)}, # sanità #8FC4E2
	{"id": "media_library",    "name": "Mediateca",           "rect": Rect2(69, 152, 21, 8),  "color": Color8(180, 151, 103)}, # cultura #B49767
	{"id": "electronics",      "name": "Negozio elettronica", "rect": Rect2(92, 152, 22, 8),  "color": Color8(88, 188, 200)},  # elettronica #58BCC8
	{"id": "bookstore",        "name": "Libreria",            "rect": Rect2(115, 152, 23, 8), "color": Color8(208, 130, 78)},  # commercio #D0824E
	{"id": "community_center", "name": "Centro civico",       "rect": Rect2(140, 152, 25, 8), "color": Color8(109, 146, 192)}, # pubblico #6D92C0
	{"id": "veterinary",       "name": "Clinica veterinaria", "rect": Rect2(166, 152, 26, 8), "color": Color8(143, 196, 226)}, # sanità #8FC4E2
	# Fascia F (y 184..192), ovest→est.
	{"id": "aquarium",         "name": "Acquario",            "rect": Rect2(0, 184, 22, 8),   "color": Color8(88, 188, 200)},  # acque #58BCC8
	{"id": "science_museum",   "name": "Museo della scienza", "rect": Rect2(23, 184, 23, 8),  "color": Color8(180, 151, 103)}, # cultura #B49767
	{"id": "food_hall",        "name": "Mercato coperto",     "rect": Rect2(48, 184, 20, 8),  "color": Color8(208, 130, 78)},  # commercio #D0824E
	{"id": "bowling",          "name": "Bowling",             "rect": Rect2(69, 184, 21, 8),  "color": Color8(168, 124, 196)}, # tempo libero #A87CC4
	{"id": "arcade",           "name": "Sala giochi",         "rect": Rect2(92, 184, 22, 8),  "color": Color8(88, 188, 200)},  # arcade #58BCC8
	{"id": "live_club",        "name": "Live club",           "rect": Rect2(115, 184, 23, 8), "color": Color8(168, 124, 196)}, # tempo libero #A87CC4
	{"id": "skate_park",       "name": "Skate park",          "rect": Rect2(140, 184, 25, 8), "color": Color8(85, 168, 99)},   # sport/parchi #55A863
	{"id": "hostel",           "name": "Ostello",             "rect": Rect2(166, 184, 26, 8), "color": Color8(208, 130, 78)},  # commercio #D0824E
	# Fascia G (y 212..220), ovest→est.
	{"id": "business_park",    "name": "Parco aziendale",     "rect": Rect2(0, 212, 22, 8),   "color": Color8(180, 151, 103)}, # uffici #B49767
	{"id": "logistics_hub",    "name": "Centro logistico",    "rect": Rect2(23, 212, 23, 8),  "color": Color8(155, 160, 170)}, # logistica #9BA0AA
	{"id": "data_center",      "name": "Data center",         "rect": Rect2(48, 212, 20, 8),  "color": Color8(106, 106, 192)}, # data center #6A6AC0
	{"id": "solar_farm",       "name": "Parco solare",        "rect": Rect2(69, 212, 21, 8),  "color": Color8(232, 188, 85)},  # solare #E8BC55
	{"id": "print_shop",       "name": "Tipografia",          "rect": Rect2(92, 212, 22, 8),  "color": Color8(120, 130, 143)}, # stampa #78828F
	{"id": "kindergarten",     "name": "Asilo",               "rect": Rect2(115, 212, 23, 8), "color": Color8(208, 130, 78)},  # scuola #D0824E
	{"id": "water_park",       "name": "Parco acquatico",     "rect": Rect2(140, 212, 25, 8), "color": Color8(88, 188, 200)},  # acque #58BCC8
	{"id": "marina",           "name": "Marina",              "rect": Rect2(166, 212, 26, 8), "color": Color8(88, 188, 200)},  # acque #58BCC8
]

# I quattro nuovi lotti sede di world v3 (gli otto v2 sono traslati di +V3_OX):
# hq_nord tocca il viale nord, hq_lungofiume il nuovo ponte est, hq_sud_d e
# hq_sud_e l'arteria E. Stessa dimensione compatta 10×6 degli hq v2.
const HQ_SITES_V3_NEW := [
	{"id": "hq_nord",        "name": "Lotto nord",        "rect": Rect2(8, 24, 10, 6)},
	{"id": "hq_lungofiume",  "name": "Lotto lungofiume",  "rect": Rect2(162, 40, 10, 6)},
	{"id": "hq_sud_d",       "name": "Lotto sud D",       "rect": Rect2(20, 144, 10, 6)},
	{"id": "hq_sud_e",       "name": "Lotto sud E",       "rect": Rect2(164, 144, 10, 6)},
]

# Blocchi urbani decorativi nuovi di world v3 (i 45 v2 traslati sono in
# _blocks_v3): margine ovest x 0..32 attorno a hq_nord/hq_sud_d, margine est
# x 160..192 attorno a hq_lungofiume/hq_sud_e, e le fasce centrali tra le
# strisce E/F/G (y 160..182, 192..210, 220..232) spezzate dalle verticali
# x=46,90,138. Nessun blocco nelle strisce dei lotti (152..160, 184..192,
# 212..220) né oltre l'arteria E (y 150..152): i blocchi v2 che vi arrivavano
# sono ritagliati da _blocks_v3.
const BLOCKS_V3_NEW := [
	# Margine ovest (x 0..32).
	Rect2(0, 0, 32, 24),
	Rect2(0, 24, 8, 6), Rect2(18, 24, 14, 6),   # attorno a hq_nord (8,24,10,6)
	Rect2(0, 32, 32, 16),
	Rect2(0, 56, 32, 16),
	Rect2(0, 74, 32, 30),
	Rect2(0, 106, 32, 16),
	Rect2(0, 124, 32, 20),
	Rect2(0, 144, 20, 6),                        # a ovest di hq_sud_d (20,144,10,6)
	# Margine est (x 160..192).
	Rect2(160, 0, 12, 30), Rect2(174, 0, 18, 30),
	Rect2(174, 32, 18, 16),
	Rect2(160, 56, 12, 16), Rect2(174, 56, 18, 16),
	Rect2(160, 74, 12, 30), Rect2(174, 74, 18, 30),
	Rect2(160, 106, 12, 16), Rect2(174, 106, 18, 16),
	Rect2(160, 124, 4, 26), Rect2(164, 124, 10, 20), Rect2(174, 124, 18, 26), # attorno a hq_sud_e (164,144,10,6)
	# Fasce centrali tra le strisce (spezzate dalle verticali x=46,90,138).
	Rect2(0, 160, 46, 22), Rect2(48, 160, 42, 22), Rect2(92, 160, 46, 22), Rect2(140, 160, 52, 22),
	Rect2(0, 192, 46, 18), Rect2(48, 192, 42, 18), Rect2(92, 192, 46, 18), Rect2(140, 192, 52, 18),
	Rect2(0, 220, 46, 12), Rect2(48, 220, 42, 12), Rect2(92, 220, 46, 12), Rect2(140, 220, 52, 12),
]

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
# Catalogo esteso: prima i sei quartieri legacy (DISTRICTS), poi
# la città espansa (DISTRICTS_V2). Gli id legacy rispondono con
	# le voci DISTRICTS (nomi/colori fissi storici): i percorsi v1 non cambiano.
	for d in DISTRICTS:
		if d["id"] == id:
			return d
	for d in DISTRICTS_V2:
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
#
# world_version (v0.8.0, OPZIONALE — default 1 per i chiamanti esistenti):
#  - 1 => generatore storico 64×40 (corpo invariato);
#  - 2 => città espansa 128×152 a geometria fissa (vedi expanded_layout): il
#         seme non ne varia la geometria, solo i cosmetici gestiti da CityMap;
#  - 3 => world v3 192×232 a geometria fissa (vedi expanded_v3_layout, issue
#         #62): come v2 il seme non ne varia la geometria;
#  - 4 => stessa griglia e cataloghi di v3, geometria procedurale (issue #73).
static func layout_for_seed(s: int, world_version: int = 1) -> Dictionary:
	if int(world_version) == 2:
		return expanded_layout()
	if int(world_version) == 3:
		return expanded_v3_layout()
	if int(world_version) == 4:
		return expanded_v4_layout(s)
	if int(world_version) == 5:
		# Mondo v5 (MapGeometryV5): attivato nel core come LATEST_WORLD per
		# le nuove partite. Stesso contratto di layout di v4 più le chiavi
		# extra "block_zones"/"isolati" consumate dal renderer CityMap.
		return load("res://src/map/MapGeometryV5.gd").generate(s)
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
	return {"roads": roads, "districts": districts,
			"grid_w": GRID_W, "grid_h": GRID_H,
			"world_w": WORLD_W, "world_h": WORLD_H,
			"world_version": 1}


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
	return {"roads": ROADS.duplicate(), "districts": districts,
			"grid_w": GRID_W, "grid_h": GRID_H,
			"world_w": WORLD_W, "world_h": WORLD_H,
			"world_version": 1}


# --- API unificata (v0.8.0) ----------------------------------------------------

# Generatore di layout per (seme, versione del mondo): l'unico punto d'ingresso
# raccomandato per codice nuovo. world_version 1 => generatore storico 64×40;
# 2 => città espansa 128×152 (geometria fissa, il seme non la tocca).
static func generate_layout(seed: int, world_version: int = 1) -> Dictionary:
	return layout_for_seed(seed, world_version)


# Città espansa (world_version 2): piano urbano fisso 128×152 — fiume, due
# ponti, quattro viali, sei strade locali, 48 quartieri compatti,
# tessuto urbano interno e tre lotti sede edificabili. Deterministico e
# indipendente dal seme (la geometria è un piano progettato una volta; il seme
# varia solo i cosmetici in CityMap).
static func expanded_layout() -> Dictionary:
	var districts: Array = []
	for d in DISTRICTS_V2:
		districts.append({
			"id": String(d["id"]),
			"name": String(d["name"]),
			"rect": d["rect"],
			"color": d["color"],
		})
	return {
		"roads": ROADS_V2.duplicate(),
		"districts": districts,
		"river": RIVER_V2,
		"bridges": [BRIDGE_W_V2, BRIDGE_E_V2],
		"blocks": BLOCKS_V2.duplicate(),
		"hq_sites": HQ_SITES_V2.duplicate(true),
		"grid_w": GRID_W2,
		"grid_h": GRID_H2,
		"world_w": WORLD_W2,
		"world_h": WORLD_H2,
		"world_version": 2,
	}


# Città ancora più grande (world_version 3, issue #62): piano urbano fisso
# 192×232 — la regione v2 traslata di V3_OX=32 verso est (strade, 48 quartieri,
# 8 lotti sede, blocchi, fiume), fiume e arterie N/S/C/D estesi a tutta
# larghezza, nuovo ponte est, tre nuove arterie sud (E y 150, F y 182, G y
# 210) e tre nuove fasce di lotti (E/F/G, 24 quartieri nuovi), 12 lotti sede e
# tessuto urbano decorativo nei margini e nelle fasce centrali. Geometria FISSA
# come in v2: deterministico e indipendente dal seme.
static func expanded_v3_layout() -> Dictionary:
	var districts: Array = []
	for d in DISTRICTS_V2:
		districts.append({
			"id": String(d["id"]),
			"name": String(d["name"]),
			"rect": _shift_v3_rect(d["rect"]),
			"color": d["color"],
		})
	for d in DISTRICTS_V3_NEW:
		districts.append({
			"id": String(d["id"]),
			"name": String(d["name"]),
			"rect": d["rect"],
			"color": d["color"],
		})
	var hq_sites: Array = []
	for s in HQ_SITES_V2:
		hq_sites.append({
			"id": String(s["id"]),
			"name": String(s["name"]),
			"rect": _shift_v3_rect(s["rect"]),
		})
	for s in HQ_SITES_V3_NEW:
		hq_sites.append({
			"id": String(s["id"]),
			"name": String(s["name"]),
			"rect": s["rect"],
		})
	return {
		"roads": ROADS_V3.duplicate(),
		"districts": districts,
		"river": RIVER_V3,
		"bridges": [BRIDGE_W_V3, BRIDGE_E_V3, BRIDGE_E2_V3],
		"blocks": _blocks_v3(),
		"hq_sites": hq_sites,
		"grid_w": GRID_W3,
		"grid_h": GRID_H3,
		"world_w": WORLD_W3,
		"world_h": WORLD_H3,
		"world_version": 3,
	}


# --- World v4: isolati con fronti indipendenti (issue #73) -----------------------

const V4_BAND_MIN := 25
const V4_SIDE_DEPTH := 10
const V4_FRONT_DEPTH := 9
enum V4Front { TOP, BOTTOM, LEFT, RIGHT }


static func expanded_v4_layout(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var river := Rect2(0, rng.randi_range(81, 89), GRID_W3, rng.randi_range(5, 10))
	var roads: Array = []
	var bridges: Array = []
	var fronts: Array[Vector4i] = []
	var blocks: Array = []
	var bridge_count := rng.randi_range(2, 3)
	var left := 0
	for i in range(bridge_count):
		var x := floori(float((i + 1) * GRID_W3) / (bridge_count + 1)) - 1 + rng.randi_range(-2, 2)
		bridges.append(Rect2(x, 0, 2, GRID_H3))
	roads.append_array(bridges)
	for i in range(bridge_count + 1):
		var right := GRID_W3
		if i < bridge_count:
			right = int(bridges[i].position.x)
		# Tagli indipendenti per colonna e sponda: niente arterie orizzontali
		# obbligatorie a tutta larghezza e niente fasce comuni alle colonne.
		_v4_bank(left, right, 0, int(river.position.y), rng.randi_range(2, 3), rng, roads, fronts, blocks)
		var south_bands := 5 if bridge_count == 2 else rng.randi_range(4, 5)
		_v4_bank(left, right, int(river.end.y), GRID_H3, south_bands, rng, roads, fronts, blocks)
		left = right + 2

	# Due fronti per orientamento per isolato, almeno 84 fronti, ognuno
	# indipendente e capace di ospitare qualunque contratto v3 o una sede.
	_shuffle(fronts, rng)
	var districts: Array = []
	for d: Dictionary in DISTRICTS_V2 + DISTRICTS_V3_NEW:
		var id := String(d["id"])
		var ref := _district_v3_ref(id)
		var front: Vector4i = fronts.pop_back()
		var horizontal := front.w <= V4Front.BOTTOM
		var capacity := int(GameData.location_def(id)["max_machines"])
		var min_length := maxi(5, (3 if horizontal else 2) * capacity)
		var length := rng.randi_range(min_length, mini(front.z - front.y, min_length + 4))
		var depth := rng.randi_range(5, V4_FRONT_DEPTH if horizontal else V4_SIDE_DEPTH)
		var rect := _v4_front_rect(front, length, depth, rng)
		districts.append({"id": id, "name": ref["name"], "color": ref["color"], "rect": rect})
	var hq_sites: Array = []
	for site: Dictionary in HQ_SITES_V2 + HQ_SITES_V3_NEW:
		var front: Vector4i = fronts.pop_back()
		# Cambia la misura lungo/contro strada, non il lotto sede 10×6.
		var rect := _v4_front_rect(front, 10, 6, rng) if front.w <= V4Front.BOTTOM \
				else _v4_front_rect(front, 6, 10, rng)
		hq_sites.append({"id": site["id"], "name": site["name"], "rect": rect})
	return {
		"roads": roads, "districts": districts, "river": river, "bridges": bridges,
		"blocks": blocks, "hq_sites": hq_sites,
		"grid_w": GRID_W3, "grid_h": GRID_H3, "world_w": WORLD_W3, "world_h": WORLD_H3,
		"world_version": 4,
	}


static func _v4_bank(left: int, right: int, top: int, bottom: int, bands: int,
		rng: RandomNumberGenerator, roads: Array, fronts: Array[Vector4i], blocks: Array) -> void:
	# Distribuisce lo spazio sopravanzo in modo irregolare tra gli isolati,
	# mantenendo sempre 25 tile libere per isolato più 2 per ogni strada.
	var slack := bottom - top - bands * V4_BAND_MIN - (bands - 1) * 2
	var cuts: Array[int] = [0, slack]
	for i in range(bands - 1):
		cuts.append(rng.randi_range(0, slack))
	cuts.sort()
	var y := top
	for i in range(bands):
		var end := y + V4_BAND_MIN + cuts[i + 1] - cuts[i]
		if i < bands - 1:
			# Penetra di 1 tile negli assi verticali per formare gli incroci.
			var start_x := maxi(0, left - 1)
			var end_x := mini(GRID_W3, right + 1)
			roads.append(Rect2(start_x, end, end_x - start_x, 2))
		var left_side := right == GRID_W3 or (left > 0 and rng.randi_range(0, 1) == 0)
		var middle := (y + end) >> 1
		var side := left if left_side else right
		var direction := V4Front.LEFT if left_side else V4Front.RIGHT
		# Fronti: (coordinata fissa, inizio, fine esclusa, lato).
		fronts.append(Vector4i(side, y + 1, middle - 2, direction))
		fronts.append(Vector4i(side, middle + 2, end - 1, direction))
		if i == 0 or rng.randi_range(0, 2) != 0:
			var length := rng.randi_range(4, V4_SIDE_DEPTH)
			var alley_x := side - 1 if left_side else side - length
			roads.append(Rect2(alley_x, middle - 1, length + 1, 2))
		# I due fronti orizzontali hanno ciascuno il proprio intervallo x,
		# distante dal settore verticale e dall'altro asse della colonna.
		var x0 := left + (V4_SIDE_DEPTH + 1 if left_side else 1)
		var x1 := right - (1 if left_side else V4_SIDE_DEPTH + 1)
		var mid_x := (x0 + x1) >> 1
		for span: Vector2i in [Vector2i(x0, mid_x), Vector2i(mid_x + 1, x1)]:
			var from_top := i > 0 and (i == bands - 1 or rng.randi_range(0, 1) == 0)
			var edge := V4Front.TOP if from_top else V4Front.BOTTOM
			fronts.append(Vector4i(y if from_top else end, span.x, span.y, edge))
			# Tessuto decorativo dietro ogni possibile lotto: non può
			# occupare né vicoli né altri fronti.
			if span.x == x0 or rng.randi_range(0, 3) != 0:
				var bw := rng.randi_range(4, mini(11, span.y - span.x))
				var bh := rng.randi_range(4, 9)
				var bx := rng.randi_range(span.x, span.y - bw)
				var by := rng.randi_range(y + (V4_FRONT_DEPTH + 1 if from_top else 1),
						end - bh - (1 if from_top else V4_FRONT_DEPTH + 1))
				blocks.append(Rect2(bx, by, bw, bh))
		y = end + 2


static func _v4_front_rect(front: Vector4i, length: int, depth: int, rng: RandomNumberGenerator) -> Rect2:
	var start := rng.randi_range(front.y, front.z - length)
	match front.w:
		V4Front.TOP: return Rect2(start, front.x, length, depth)
		V4Front.BOTTOM: return Rect2(start, front.x - depth, length, depth)
		V4Front.LEFT: return Rect2(front.x, start, depth, length)
		_: return Rect2(front.x - depth, start, depth, length)


# Rettangolo di una voce v2 traslato nella regione v3 (offset OVEST V3_OX).
static func _shift_v3_rect(r: Rect2) -> Rect2:
	var out: Rect2 = r
	out.position.x += V3_OX
	return out


# Blocchi urbani del layout v3: i 45 blocchi v2 traslati di +V3_OX in x —
# quelli che arrivano all'arteria E (y + size > 150) sono ritagliati a y 150
# (nessun blocco si sovrappone a nessuna strada) — più i blocchi decorativi
# nuovi BLOCKS_V3_NEW. Deterministico: stessa lista per ogni seme.
static func _blocks_v3() -> Array:
	var blocks: Array = []
	for blk in BLOCKS_V2:
		var r: Rect2 = _shift_v3_rect(blk)
		if r.end.y > ARTERY_E_V3.position.y:
			r.size.y = ARTERY_E_V3.position.y - r.position.y
		blocks.append(r)
	blocks.append_array(BLOCKS_V3_NEW)
	return blocks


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


# Nei mondi storici il deposito si aggancia dal centro del lotto. In v4
# usa invece il centro del bordo rivolto al pad, come l'ingresso di CityMap.
static func hq_access_point_in(layout: Dictionary, site: Dictionary) -> Vector2:
	var lot: Rect2 = site["rect"]
	var center := lot.get_center()
	if int(layout.get("world_version", 1)) < 4:
		return center
	var pad := pad_for_in(layout, site)
	if not pad.has_area():
		return center
	var delta := pad.get_center() - center
	var face: Vector2
	if absf(delta.x) > absf(delta.y):
		face = Vector2.RIGHT if delta.x > 0.0 else Vector2.LEFT
	else:
		face = Vector2.DOWN if delta.y > 0.0 else Vector2.UP
	return center + lot.size * face * 0.5


# Posto della macchina sul layout predefinito (ROADS). Equivale a
# pad_for_in(legacy_layout(), district).
static func pad_for(district: Dictionary) -> Rect2:
	return _pad_for_rect(district["rect"], ROADS)


# Rettangolo della strada più vicina al lotto `r` (stessa regola di
# _pad_for_rect: ordine di iterazione, la prima vince i pareggi) e
# orientamento: {"road": Rect2, "horizontal": bool}, {} se non ci sono strade.
static func _nearest_road_for(r: Rect2, roads: Array) -> Dictionary:
	if roads.is_empty():
		return {}
	var road: Rect2 = roads[0]
	var best := _rect_distance(r, road)
	for candidate in roads:
		var d := _rect_distance(r, candidate)
		if d < best:
			best = d
			road = candidate
	return {"road": road, "horizontal": road.size.x >= road.size.y}


# Slot fisici del lotto lungo il fronte strada: quanti pad 3×2 affiancati
# stanno sul bordo rivolto alla strada senza sovrapporsi. Strada orizzontale
# → floor(larghezza / 3) slot lungo x; strada verticale → floor(altezza / 2)
# lungo y. Minimo 1; 0 se il distretto o la rete stradale mancano.
static func max_slots_for_in(layout: Dictionary, district: Dictionary) -> int:
	if district.is_empty():
		return 0
	var roads: Array = layout.get("roads", [])
	if roads.is_empty():
		return 0
	var rect_v: Variant = district.get("rect", null)
	if typeof(rect_v) != TYPE_RECT2:
		return 0
	var r: Rect2 = rect_v
	var near := _nearest_road_for(r, roads)
	if near.is_empty():
		return 0
	if bool(near["horizontal"]):
		return maxi(1, floori(r.size.x / 3.0))
	return maxi(1, floori(r.size.y / 2.0))


# Pad degli slot multipli di un quartiere: Array di Rect2 in tile. Per
# count <= 1 restituisce ESATTAMENTE [pad_for_in(layout, district)] (stesso
# Rect2 bit per bit). Per count > 1 gli slot sono affiancati sul lato strada,
# ciascuno 3×2, senza sovrapposizione e centrati sull'asse del lotto:
#   - strada orizzontale: passo 3 tile in x, start_x = center.x - count*1.5;
#   - strada verticale:   passo 2 tile in y, start_y = center.y - count*1.0.
# count viene limitato a max_slots_for_in. Distretto vuoto o rete vuota → [].
static func pads_for_in(layout: Dictionary, district: Dictionary, count: int) -> Array:
	if district.is_empty():
		return []
	var roads: Array = layout.get("roads", [])
	if roads.is_empty():
		return []
	var rect_v: Variant = district.get("rect", null)
	if typeof(rect_v) != TYPE_RECT2:
		return []
	if count <= 1:
		return [pad_for_in(layout, district)]
	var max_slots := max_slots_for_in(layout, district)
	var n := mini(count, max_slots)
	if n <= 1:
		return [pad_for_in(layout, district)]
	var r: Rect2 = rect_v
	var near := _nearest_road_for(r, roads)
	var road: Rect2 = near["road"]
	var pads: Array = []
	if bool(near["horizontal"]):
		var py := r.end.y - 2.0 if r.position.y < road.position.y else r.position.y
		var total_w := n * 3.0
		var start_x := r.position.x + r.size.x / 2.0 - total_w / 2.0
		if total_w <= r.size.x:
			start_x = clampf(start_x, r.position.x, r.end.x - total_w)
		for i in range(n):
			pads.append(Rect2(start_x + i * 3.0, py, 3.0, 2.0))
	else:
		var px := r.end.x - 3.0 if r.position.x < road.position.x else r.position.x
		var total_h := n * 2.0
		var start_y := r.position.y + r.size.y / 2.0 - total_h / 2.0
		if total_h <= r.size.y:
			start_y = clampf(start_y, r.position.y, r.end.y - total_h)
		for i in range(n):
			pads.append(Rect2(px, start_y + i * 2.0, 3.0, 2.0))
	return pads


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
# errori trovati, in italiano. Il validatore è VERSIONE-AWARE (v0.8.0): legge
# "world_version" dal layout (default 1) e applica le regole della griglia
# corrispondente (64×40 storico oppure 128×152 con fiume/ponti/viali).
# Copre gli invarianti del generatore v1:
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
	if typeof(layout) == TYPE_DICTIONARY and int(layout.get("world_version", 1)) == 2:
		return _layout_errors_v2(layout)
	if typeof(layout) == TYPE_DICTIONARY and int(layout.get("world_version", 1)) == 3:
		return _layout_errors_v3(layout)
	if typeof(layout) == TYPE_DICTIONARY and int(layout.get("world_version", 1)) == 4:
		return _layout_errors_v4(layout)
	if typeof(layout) == TYPE_DICTIONARY and int(layout.get("world_version", 1)) == 5:
		return load("res://src/map/MapGeometryV5.gd").layout_errors(layout)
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


# Riferimento quartiere nel catalogo espansa (DISTRICTS_V2), vuoto se assente.
static func _district_v2_ref(id: String) -> Dictionary:
	for d in DISTRICTS_V2:
		if String(d["id"]) == id:
			return d
	return {}


# Riferimento lotto sede nel catalogo (HQ_SITES_V2), vuoto se assente.
static func _hq_site_ref(id: String) -> Dictionary:
	for s in HQ_SITES_V2:
		if String(s["id"]) == id:
			return s
	return {}


# Riferimento quartiere nel catalogo v3: i 48 quartieri v2 con rect traslato
# di +V3_OX, poi i 24 nuovi di DISTRICTS_V3_NEW. Vuoto se assente.
static func _district_v3_ref(id: String) -> Dictionary:
	for d in DISTRICTS_V2:
		if String(d["id"]) == id:
			return {"id": String(d["id"]), "name": String(d["name"]),
					"rect": _shift_v3_rect(d["rect"]), "color": d["color"]}
	for d in DISTRICTS_V3_NEW:
		if String(d["id"]) == id:
			return d
	return {}


# Riferimento lotto sede nel catalogo v3: gli 8 hq v2 traslati di +V3_OX, poi
# i 4 nuovi di HQ_SITES_V3_NEW. Vuoto se assente.
static func _hq_site_v3_ref(id: String) -> Dictionary:
	for s in HQ_SITES_V2:
		if String(s["id"]) == id:
			return {"id": String(s["id"]), "name": String(s["name"]),
					"rect": _shift_v3_rect(s["rect"])}
	for s in HQ_SITES_V3_NEW:
		if String(s["id"]) == id:
			return s
	return {}


# --- Zone dei blocchi urbani (v0.8.5) ------------------------------------------

# Zona del blocco urbano `block` (Rect2 in tile, come BLOCKS_V2) per la città
# espansa v2. Classificazione PURAMENTE POSIZIONALE (centro del rettangolo),
# deterministica e senza casualità: la geometria v2 è fissa, quindi il
# risultato è lo stesso per ogni seme — stessi gruppi contigui e fissi.
# Ritorna una delle chiavi di BLOCK_ZONES_V2 ("residential", "commercial",
# "industrial", "green"); un rect qualsiasi (anche fuori dalla griglia o
# degenere) riceve comunque una chiave valida. Regole per fascia verticale
# (centro y) e colonna (centro x), con le quote della mappa 128×104 (issue
# #26: soglie da 30/52/74 tile; prima 23/40/56):
#   - fascia nord (y 0..30):    cx < 30 residenziale, altrimenti commerciale;
#   - fascia media (y 40..48):  cx < 15 residenziale, cx < 30 verde
#                               (cuscinetto), altrimenti commerciale;
#   - sponda sud (y 56..64):    cx < 15 residenziale, cx < 30 verde
#                               (cuscinetto), cx < 58 commerciale,
#                               altrimenti industriale (Fabbrica + sud-est);
#   - fascia sud (y 74..104):   cx < 30 residenziale, cx < 58 verde
#                               (cuscinetto), altrimenti industriale;
#   - estensione (y 114..122 e 132..152): come la fascia sud, ma con un
#     corridoio commerciale centrale (cx 60..83), anche sui ritagli delle
#     sedi. Nessun ritaglio attraversa un confine di zona.
static func block_zone_v2(block: Rect2) -> String:
	var c := block.get_center()
	if c.y < 30.0:
		return "residential" if c.x < 30.0 else "commercial"
	if c.y < 52.0:
		if c.x < 15.0:
			return "residential"
		if c.x < 30.0:
			return "green"
		return "commercial"
	if c.y < 74.0:
		if c.x < 15.0:
			return "residential"
		if c.x < 30.0:
			return "green"
		return "commercial" if c.x < 58.0 else "industrial"
	if c.x < 30.0:
		return "residential"
	if c.x < 58.0:
		return "green"
	if c.y >= ARTERY_C_V2.position.y and c.x < 83.0:
		return "commercial"
	return "industrial"


# Zone dei blocchi urbani di world v3 (issue #62). I 45 blocchi v2 traslati
# di V3_OX (ritagliati all'arteria E) riusano block_zone_v2 con le
# coordinate locali; i blocchi decorativi nuovi sono classificati per
# posizione sulla griglia 192-wide, con le stesse soglie «tarate 128» di v2:
# margine ovest residenziale a nord / verde a sud, margine est commerciale
# (lungofiume), fascia E commerciale al centro con residenziale ovest e
# industriale est, fasce F/G (basse) verde ovest / commerciale centrale /
# industriale est. Stessi esiti per ogni seme (geometria fissa).
static func block_zone_v3(block: Rect2) -> String:
	var c := block.get_center()
	if float(block.end.y) > float(ARTERY_E_V3.position.y):
		# Fasce centrali sud (y >= 160), spezzate dalle verticali x=46,90,138.
		if c.y < 190.0:
			if c.x < 46.0:
				return "residential"
			if c.x >= 140.0:
				return "industrial"
			return "commercial"
		if c.y < 214.0:
			if c.x < 46.0:
				return "green"
			if c.x >= 140.0:
				return "industrial"
			return "commercial"
		# Fasce basse (y >= 220): verde a ovest/centro, industriale a est.
		if c.x < 90.0:
			return "green"
		return "industrial"
	if c.x < float(V3_OX):
		# Margine ovest (x 0..32): residenziale a nord, verde cuscinetto a sud.
		return "residential" if c.y < 100.0 else "green"
	if c.x >= float(V3_OX) + float(GRID_W2):
		# Margine est (x 160..192): commerciale (lungofiume / sud-est).
		return "commercial"
	# Blocco v2 traslato: classificazione in coordinate locali.
	return block_zone_v2(Rect2(block.position.x - V3_OX, block.position.y,
			block.size.x, block.size.y))


# Validazione della città espansa: dimensioni, rete stradale ordinata,
# fiume, ponti e catalogo fissi; verifica anche fronti, capacità fisica,
# coordinate e sovrapposizioni per quartieri, sedi e blocchi urbani.
static func _layout_errors_v2(layout: Dictionary) -> Array:
	var errors: Array = []
	if int(layout.get("grid_w", 0)) != GRID_W2 or int(layout.get("grid_h", 0)) != GRID_H2:
		errors.append("layout: griglia attesa %dx%d" % [GRID_W2, GRID_H2])
	if int(layout.get("world_w", 0)) != WORLD_W2 or int(layout.get("world_h", 0)) != WORLD_H2:
		errors.append("layout: mondo attesa %dx%d px" % [WORLD_W2, WORLD_H2])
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

	# --- Fiume ---
	var river: Rect2 = Rect2()
	if typeof(layout.get("river", null)) != TYPE_RECT2:
		errors.append("layout: manca la chiave 'river' (Rect2)")
	else:
		river = layout["river"]
		if river != RIVER_V2:
			errors.append("fiume: atteso a tutta larghezza tra y 48 e y 56")

	# --- Strade ---
	if roads.size() != ROADS_V2.size():
		errors.append("strade: attese %d, trovate %d" % [ROADS_V2.size(), roads.size()])
	var roads_typed := true
	for i in range(roads.size()):
		var rv: Variant = roads[i]
		if typeof(rv) != TYPE_RECT2:
			errors.append("strada %d: non è un Rect2" % i)
			roads_typed = false
			continue
		var road: Rect2 = rv
		if i >= ROADS_V2.size() or road == ROADS_V2[i]:
			continue
		if i < 4:
			errors.append("strada %d: viale assiale atteso a tutta larghezza, rect %s" % [i, ROADS_V2[i]])
		elif i < ROADS_V2.size() - 2:
			errors.append("strada %d: strada locale attesa su una sponda, rect %s" % [i, ROADS_V2[i]])
		else:
			errors.append("strada %d: asse del ponte atteso fino a y 104, rect %s" % [i, ROADS_V2[i]])

	# --- Ponti ---
	var bridges_v: Variant = layout.get("bridges", null)
	if typeof(bridges_v) != TYPE_ARRAY or (bridges_v as Array).size() != 2:
		errors.append("layout: 'bridges' deve essere un Array di 2 ponti")
	elif not bridges_v.has(BRIDGE_W_V2) or not bridges_v.has(BRIDGE_E_V2):
		errors.append("ponti: attesi due assi verticali larghi 2 tile fino a y 104")

	# --- Quartieri: numero, id unici, nomi/colori fissi del catalogo espanso ---
	if districts.size() != DISTRICTS_V2.size():
		errors.append("quartieri: attesi %d, trovati %d" % [DISTRICTS_V2.size(), districts.size()])
	var seen: Dictionary = {}
	for i in range(districts.size()):
		var dv: Variant = districts[i]
		if typeof(dv) != TYPE_DICTIONARY:
			errors.append("quartiere %d: non è un Dictionary" % i)
			continue
		var d: Dictionary = dv
		var id := String(d.get("id", ""))
		var ref := _district_v2_ref(id)
		if ref.is_empty():
			errors.append("quartiere %d: id sconosciuto per la città espansa '%s'" % [i, id])
			continue
		if seen.has(id):
			errors.append("quartiere %d: id duplicato '%s'" % [i, id])
			continue
		seen[id] = true
		var definition := GameData.location_def(id)
		if String(d.get("name", "")) != String(ref["name"]):
			errors.append("quartiere '%s': nome non fisso ('%s')" % [id, String(d.get("name", ""))])
		if definition.is_empty() or String(d.get("name", "")) != String(definition["name"]):
			errors.append("quartiere '%s': id/nome non allineati a GameData" % id)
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
		if rect.position.x < 0 or rect.position.y < 0 or rect.end.x > GRID_W2 or rect.end.y > GRID_H2:
			errors.append("quartiere '%s': fuori dalla griglia %dx%d" % [id, GRID_W2, GRID_H2])
			continue
		if rect.size.x < 4 or rect.size.y < 4:
			errors.append("quartiere '%s': lotto troppo piccolo (%s)" % [id, str(rect.size)])
			continue
		if rect != ref["rect"]:
			errors.append("quartiere '%s': geometria diversa dal catalogo" % id)
		# Nessuna sovrapposizione con strade, fiume e blocchi urbani.
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(rect, roads[j]):
				errors.append("quartiere '%s': sovrapposto alla strada %d" % [id, j])
		if typeof(layout.get("river", null)) == TYPE_RECT2 and _rects_overlap(rect, river):
			errors.append("quartiere '%s': sovrapposto al fiume" % id)
		var blocks_v: Variant = layout.get("blocks", null)
		if typeof(blocks_v) == TYPE_ARRAY:
			for blk in blocks_v:
				if typeof(blk) == TYPE_RECT2 and _rects_overlap(rect, blk):
					errors.append("quartiere '%s': sovrapposto a un blocco urbano" % id)
		# Adiacenza a una strada.
		var nearest := INF
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2:
				nearest = minf(nearest, _rect_distance(rect, roads[j]))
		if nearest > ADJACENT_MAX:
			errors.append("quartiere '%s': non adiacente a una strada (distanza %.1f)" % [id, nearest])
		# Pad valido: 3×2 dentro il lotto, davanti al viale e capacità da contratto.
		if not roads_typed:
			continue
		if not definition.is_empty() and max_slots_for_in(layout, d) < int(definition["max_machines"]):
			errors.append("quartiere '%s': slot fisici insufficienti per il contratto" % id)
		var pad := pad_for_in(layout, d)
		if pad.size.x != 3.0 or pad.size.y != 2.0:
			errors.append("quartiere '%s': pad non 3×2" % id)
		elif pad.position.x < rect.position.x - 0.001 or pad.position.y < rect.position.y - 0.001 \
				or pad.end.x > rect.end.x + 0.001 or pad.end.y > rect.end.y + 0.001:
			errors.append("quartiere '%s': pad fuori dal lotto" % id)
		elif pad.position.x < 0 or pad.position.y < 0 or pad.end.x > GRID_W2 or pad.end.y > GRID_H2:
			errors.append("quartiere '%s': pad fuori dalla griglia" % id)
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(pad, roads[j]):
				errors.append("quartiere '%s': pad sovrapposto alla strada %d" % [id, j])

	# --- Sovrapposizioni quartiere-quartiere e pad contro altri quartieri ---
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
		if not roads_typed:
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

	# --- Blocchi urbani interni ---
	if typeof(layout.get("blocks", null)) != TYPE_ARRAY:
		errors.append("layout: manca la chiave 'blocks' (Array)")
	else:
		var blocks: Array = layout.get("blocks", [])
		if blocks.size() != BLOCKS_V2.size():
			errors.append("blocchi: attesi %d, trovati %d" % [BLOCKS_V2.size(), blocks.size()])
		for i in range(blocks.size()):
			var bv: Variant = blocks[i]
			if typeof(bv) != TYPE_RECT2:
				errors.append("blocco %d: non è un Rect2" % i)
				continue
			var blk: Rect2 = bv
			if not _is_tile_int(blk.position) or not _is_tile_int(blk.size):
				errors.append("blocco %d: coordinate non intere" % i)
				continue
			if not blk.has_area():
				errors.append("blocco %d: privo di area" % i)
				continue
			if blk.position.x < 0 or blk.position.y < 0 or blk.end.x > GRID_W2 or blk.end.y > GRID_H2:
				errors.append("blocco %d: fuori dalla griglia %dx%d" % [i, GRID_W2, GRID_H2])
				continue
			for j in range(roads.size()):
				if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(blk, roads[j]):
					errors.append("blocco %d: sovrapposto alla strada %d" % [i, j])
			if typeof(layout.get("river", null)) == TYPE_RECT2 and _rects_overlap(blk, river):
				errors.append("blocco %d: sovrapposto al fiume" % i)
			for k in range(i + 1, blocks.size()):
				var bv2: Variant = blocks[k]
				if typeof(bv2) == TYPE_RECT2 and _rects_overlap(blk, bv2):
					errors.append("blocchi %d e %d: sovrapposti" % [i, k])
			for d in districts:
				if typeof(d) == TYPE_DICTIONARY and typeof(d.get("rect", null)) == TYPE_RECT2 \
						and _rects_overlap(blk, d["rect"]):
					errors.append("blocco %d: sovrapposto al quartiere '%s'" % [i, String(d["id"])])

	# --- Lotti sede (hq_sites): lotti edificabili uniformi, id/nomi fissi ---
	if typeof(layout.get("hq_sites", null)) != TYPE_ARRAY:
		errors.append("layout: manca la chiave 'hq_sites' (Array)")
	else:
		var hq_sites: Array = layout.get("hq_sites", [])
		if hq_sites.size() != HQ_SITES_V2.size():
			errors.append("hq_sites: attesi %d, trovati %d" % [HQ_SITES_V2.size(), hq_sites.size()])
		var hq_seen: Dictionary = {}
		for i in range(hq_sites.size()):
			var sv: Variant = hq_sites[i]
			if typeof(sv) != TYPE_DICTIONARY:
				errors.append("hq_sites %d: non è un Dictionary" % i)
				continue
			var site: Dictionary = sv
			var sid := String(site.get("id", ""))
			var sref := _hq_site_ref(sid)
			if sref.is_empty():
				errors.append("hq_sites %d: id sconosciuto per la città espansa '%s'" % [i, sid])
				continue
			if hq_seen.has(sid):
				errors.append("hq_sites %d: id duplicato '%s'" % [i, sid])
				continue
			hq_seen[sid] = true
			if String(site.get("name", "")) != String(sref["name"]):
				errors.append("hq_sites '%s': nome non fisso ('%s')" % [sid, String(site.get("name", ""))])
			var srectv: Variant = site.get("rect", null)
			if typeof(srectv) != TYPE_RECT2:
				errors.append("hq_sites '%s': manca il rect (Rect2)" % sid)
				continue
			var srect: Rect2 = srectv
			if not _is_tile_int(srect.position) or not _is_tile_int(srect.size):
				errors.append("hq_sites '%s': coordinate non intere" % sid)
				continue
			if srect.position.x < 0 or srect.position.y < 0 or srect.end.x > GRID_W2 or srect.end.y > GRID_H2:
				errors.append("hq_sites '%s': fuori dalla griglia %dx%d" % [sid, GRID_W2, GRID_H2])
				continue
			if srect.size != Vector2(10, 6):
				errors.append("hq_sites '%s': atteso lotto 10×6 (%s)" % [sid, str(srect.size)])
			if srect != sref["rect"]:
				errors.append("hq_sites '%s': geometria diversa dal catalogo" % sid)
			# Nessuna sovrapposizione con quartieri, strade, fiume e blocchi.
			for d in districts:
				if typeof(d) == TYPE_DICTIONARY and typeof(d.get("rect", null)) == TYPE_RECT2 \
						and _rects_overlap(srect, d["rect"]):
					errors.append("hq_sites '%s': sovrapposto al quartiere '%s'" % [sid, String(d["id"])])
			for j in range(roads.size()):
				if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(srect, roads[j]):
					errors.append("hq_sites '%s': sovrapposto alla strada %d" % [sid, j])
			if typeof(layout.get("river", null)) == TYPE_RECT2 and _rects_overlap(srect, river):
				errors.append("hq_sites '%s': sovrapposto al fiume" % sid)
			if typeof(layout.get("blocks", null)) == TYPE_ARRAY:
				for blk in layout.get("blocks", []):
					if typeof(blk) == TYPE_RECT2 and _rects_overlap(srect, blk):
						errors.append("hq_sites '%s': sovrapposto a un blocco urbano" % sid)
			# Adiacenza a una strada.
			var s_nearest := INF
			for j in range(roads.size()):
				if typeof(roads[j]) == TYPE_RECT2:
					s_nearest = minf(s_nearest, _rect_distance(srect, roads[j]))
			if s_nearest > ADJACENT_MAX:
				errors.append("hq_sites '%s': non adiacente a una strada (distanza %.1f)" % [sid, s_nearest])
		# Sovrapposizioni lotto-sede tra loro.
		for i in range(hq_sites.size()):
			var si: Variant = hq_sites[i]
			if typeof(si) != TYPE_DICTIONARY or typeof(si.get("rect", null)) != TYPE_RECT2:
				continue
			for j in range(i + 1, hq_sites.size()):
				var sj: Variant = hq_sites[j]
				if typeof(sj) != TYPE_DICTIONARY or typeof(sj.get("rect", null)) != TYPE_RECT2:
					continue
				if _rects_overlap(si["rect"], sj["rect"]):
					errors.append("hq_sites '%s' e '%s': sovrapposti" % [String(si["id"]), String(sj["id"])])
	return errors


# Validazione del world v3 (issue #62): dimensioni 192×232, rete stradale
# ordinata (7 arterie + 6 locali + 3 ponti), fiume, catalogo fisso di 72
# quartieri (48 v2 traslati + 24 nuovi) e 12 lotti sede; fronti, capacità
# fisica, coordinate e sovrapposizioni come per v2. L'allineamento a
# GameData è controllato solo per gli id già presenti in location_def (le 24
# nuove locazioni arrivano in fase core con GameData.V3_LOCATIONS).
static func _layout_errors_v3(layout: Dictionary) -> Array:
	var errors: Array = []
	if int(layout.get("grid_w", 0)) != GRID_W3 or int(layout.get("grid_h", 0)) != GRID_H3:
		errors.append("layout: griglia attesa %dx%d" % [GRID_W3, GRID_H3])
	if int(layout.get("world_w", 0)) != WORLD_W3 or int(layout.get("world_h", 0)) != WORLD_H3:
		errors.append("layout: mondo attesa %dx%d px" % [WORLD_W3, WORLD_H3])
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

	# --- Fiume ---
	var river: Rect2 = Rect2()
	if typeof(layout.get("river", null)) != TYPE_RECT2:
		errors.append("layout: manca la chiave 'river' (Rect2)")
	else:
		river = layout["river"]
		if river != RIVER_V3:
			errors.append("fiume: atteso a tutta larghezza tra y 48 e y 56")

	# --- Strade ---
	if roads.size() != ROADS_V3.size():
		errors.append("strade: attese %d, trovate %d" % [ROADS_V3.size(), roads.size()])
	var roads_typed := true
	for i in range(roads.size()):
		var rv: Variant = roads[i]
		if typeof(rv) != TYPE_RECT2:
			errors.append("strada %d: non è un Rect2" % i)
			roads_typed = false
			continue
		var road: Rect2 = rv
		if i >= ROADS_V3.size() or road == ROADS_V3[i]:
			continue
		if i < 7:
			errors.append("strada %d: arteria assiale attesa a tutta larghezza, rect %s" % [i, ROADS_V3[i]])
		elif i < 13:
			errors.append("strada %d: strada locale attesa, rect %s" % [i, ROADS_V3[i]])
		else:
			errors.append("strada %d: asse del ponte atteso fino a y 104, rect %s" % [i, ROADS_V3[i]])

	# --- Ponti ---
	var bridges_v: Variant = layout.get("bridges", null)
	if typeof(bridges_v) != TYPE_ARRAY or (bridges_v as Array).size() != 3:
		errors.append("layout: 'bridges' deve essere un Array di 3 ponti")
	elif not bridges_v.has(BRIDGE_W_V3) or not bridges_v.has(BRIDGE_E_V3) or not bridges_v.has(BRIDGE_E2_V3):
		errors.append("ponti: attesi tre assi verticali larghi 2 tile fino a y 104")

	# --- Quartieri: numero, id unici, nomi/colori fissi del catalogo v3 ---
	var expected_districts := DISTRICTS_V2.size() + DISTRICTS_V3_NEW.size()
	if districts.size() != expected_districts:
		errors.append("quartieri: attesi %d, trovati %d" % [expected_districts, districts.size()])
	var seen: Dictionary = {}
	for i in range(districts.size()):
		var dv: Variant = districts[i]
		if typeof(dv) != TYPE_DICTIONARY:
			errors.append("quartiere %d: non è un Dictionary" % i)
			continue
		var d: Dictionary = dv
		var id := String(d.get("id", ""))
		var ref := _district_v3_ref(id)
		if ref.is_empty():
			errors.append("quartiere %d: id sconosciuto per il world v3 '%s'" % [i, id])
			continue
		if seen.has(id):
			errors.append("quartiere %d: id duplicato '%s'" % [i, id])
			continue
		seen[id] = true
		var definition := GameData.location_def(id)
		if String(d.get("name", "")) != String(ref["name"]):
			errors.append("quartiere '%s': nome non fisso ('%s')" % [id, String(d.get("name", ""))])
		# Allineamento economico solo per gli id già in GameData (fase 1: le 24
		# nuove locazioni non esistono ancora in GameData.location_def).
		if not definition.is_empty() and String(d.get("name", "")) != String(definition["name"]):
			errors.append("quartiere '%s': id/nome non allineati a GameData" % id)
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
		if rect.position.x < 0 or rect.position.y < 0 or rect.end.x > GRID_W3 or rect.end.y > GRID_H3:
			errors.append("quartiere '%s': fuori dalla griglia %dx%d" % [id, GRID_W3, GRID_H3])
			continue
		if rect.size.x < 4 or rect.size.y < 4:
			errors.append("quartiere '%s': lotto troppo piccolo (%s)" % [id, str(rect.size)])
			continue
		if rect != ref["rect"]:
			errors.append("quartiere '%s': geometria diversa dal catalogo" % id)
		# Nessuna sovrapposizione con strade, fiume e blocchi urbani.
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(rect, roads[j]):
				errors.append("quartiere '%s': sovrapposto alla strada %d" % [id, j])
		if typeof(layout.get("river", null)) == TYPE_RECT2 and _rects_overlap(rect, river):
			errors.append("quartiere '%s': sovrapposto al fiume" % id)
		var blocks_v: Variant = layout.get("blocks", null)
		if typeof(blocks_v) == TYPE_ARRAY:
			for blk in blocks_v:
				if typeof(blk) == TYPE_RECT2 and _rects_overlap(rect, blk):
					errors.append("quartiere '%s': sovrapposto a un blocco urbano" % id)
		# Adiacenza a una strada.
		var nearest := INF
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2:
				nearest = minf(nearest, _rect_distance(rect, roads[j]))
		if nearest > ADJACENT_MAX:
			errors.append("quartiere '%s': non adiacente a una strada (distanza %.1f)" % [id, nearest])
		# Pad valido: 3×2 dentro il lotto, davanti all'arteria e capacità da
		# contratto (solo per gli id già in GameData).
		if not roads_typed:
			continue
		if not definition.is_empty() and max_slots_for_in(layout, d) < int(definition["max_machines"]):
			errors.append("quartiere '%s': slot fisici insufficienti per il contratto" % id)
		var pad := pad_for_in(layout, d)
		if pad.size.x != 3.0 or pad.size.y != 2.0:
			errors.append("quartiere '%s': pad non 3×2" % id)
		elif pad.position.x < rect.position.x - 0.001 or pad.position.y < rect.position.y - 0.001 \
				or pad.end.x > rect.end.x + 0.001 or pad.end.y > rect.end.y + 0.001:
			errors.append("quartiere '%s': pad fuori dal lotto" % id)
		elif pad.position.x < 0 or pad.position.y < 0 or pad.end.x > GRID_W3 or pad.end.y > GRID_H3:
			errors.append("quartiere '%s': pad fuori dalla griglia" % id)
		for j in range(roads.size()):
			if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(pad, roads[j]):
				errors.append("quartiere '%s': pad sovrapposto alla strada %d" % [id, j])

	# --- Sovrapposizioni quartiere-quartiere e pad contro altri quartieri ---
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
		if not roads_typed:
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

	# --- Blocchi urbani interni ---
	var expected_blocks: Array = _blocks_v3()
	if typeof(layout.get("blocks", null)) != TYPE_ARRAY:
		errors.append("layout: manca la chiave 'blocks' (Array)")
	else:
		var blocks: Array = layout.get("blocks", [])
		if blocks.size() != expected_blocks.size():
			errors.append("blocchi: attesi %d, trovati %d" % [expected_blocks.size(), blocks.size()])
		for i in range(blocks.size()):
			var bv: Variant = blocks[i]
			if typeof(bv) != TYPE_RECT2:
				errors.append("blocco %d: non è un Rect2" % i)
				continue
			var blk: Rect2 = bv
			if not _is_tile_int(blk.position) or not _is_tile_int(blk.size):
				errors.append("blocco %d: coordinate non intere" % i)
				continue
			if not blk.has_area():
				errors.append("blocco %d: privo di area" % i)
				continue
			if blk.position.x < 0 or blk.position.y < 0 or blk.end.x > GRID_W3 or blk.end.y > GRID_H3:
				errors.append("blocco %d: fuori dalla griglia %dx%d" % [i, GRID_W3, GRID_H3])
				continue
			for j in range(roads.size()):
				if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(blk, roads[j]):
					errors.append("blocco %d: sovrapposto alla strada %d" % [i, j])
			if typeof(layout.get("river", null)) == TYPE_RECT2 and _rects_overlap(blk, river):
				errors.append("blocco %d: sovrapposto al fiume" % i)
			for k in range(i + 1, blocks.size()):
				var bv2: Variant = blocks[k]
				if typeof(bv2) == TYPE_RECT2 and _rects_overlap(blk, bv2):
					errors.append("blocchi %d e %d: sovrapposti" % [i, k])
			for d in districts:
				if typeof(d) == TYPE_DICTIONARY and typeof(d.get("rect", null)) == TYPE_RECT2 \
						and _rects_overlap(blk, d["rect"]):
					errors.append("blocco %d: sovrapposto al quartiere '%s'" % [i, String(d["id"])])

	# --- Lotti sede (hq_sites): 12 lotti edificabili, id/nomi fissi ---
	var expected_hq := HQ_SITES_V2.size() + HQ_SITES_V3_NEW.size()
	if typeof(layout.get("hq_sites", null)) != TYPE_ARRAY:
		errors.append("layout: manca la chiave 'hq_sites' (Array)")
	else:
		var hq_sites: Array = layout.get("hq_sites", [])
		if hq_sites.size() != expected_hq:
			errors.append("hq_sites: attesi %d, trovati %d" % [expected_hq, hq_sites.size()])
		var hq_seen: Dictionary = {}
		for i in range(hq_sites.size()):
			var sv: Variant = hq_sites[i]
			if typeof(sv) != TYPE_DICTIONARY:
				errors.append("hq_sites %d: non è un Dictionary" % i)
				continue
			var site: Dictionary = sv
			var sid := String(site.get("id", ""))
			var sref := _hq_site_v3_ref(sid)
			if sref.is_empty():
				errors.append("hq_sites %d: id sconosciuto per il world v3 '%s'" % [i, sid])
				continue
			if hq_seen.has(sid):
				errors.append("hq_sites %d: id duplicato '%s'" % [i, sid])
				continue
			hq_seen[sid] = true
			if String(site.get("name", "")) != String(sref["name"]):
				errors.append("hq_sites '%s': nome non fisso ('%s')" % [sid, String(site.get("name", ""))])
			var srectv: Variant = site.get("rect", null)
			if typeof(srectv) != TYPE_RECT2:
				errors.append("hq_sites '%s': manca il rect (Rect2)" % sid)
				continue
			var srect: Rect2 = srectv
			if not _is_tile_int(srect.position) or not _is_tile_int(srect.size):
				errors.append("hq_sites '%s': coordinate non intere" % sid)
				continue
			if srect.position.x < 0 or srect.position.y < 0 or srect.end.x > GRID_W3 or srect.end.y > GRID_H3:
				errors.append("hq_sites '%s': fuori dalla griglia %dx%d" % [sid, GRID_W3, GRID_H3])
				continue
			if srect.size != Vector2(10, 6):
				errors.append("hq_sites '%s': atteso lotto 10×6 (%s)" % [sid, str(srect.size)])
			if srect != sref["rect"]:
				errors.append("hq_sites '%s': geometria diversa dal catalogo" % sid)
			# Nessuna sovrapposizione con quartieri, strade, fiume e blocchi.
			for d in districts:
				if typeof(d) == TYPE_DICTIONARY and typeof(d.get("rect", null)) == TYPE_RECT2 \
						and _rects_overlap(srect, d["rect"]):
					errors.append("hq_sites '%s': sovrapposto al quartiere '%s'" % [sid, String(d["id"])])
			for j in range(roads.size()):
				if typeof(roads[j]) == TYPE_RECT2 and _rects_overlap(srect, roads[j]):
					errors.append("hq_sites '%s': sovrapposto alla strada %d" % [sid, j])
			if typeof(layout.get("river", null)) == TYPE_RECT2 and _rects_overlap(srect, river):
				errors.append("hq_sites '%s': sovrapposto al fiume" % sid)
			if typeof(layout.get("blocks", null)) == TYPE_ARRAY:
				for blk in layout.get("blocks", []):
					if typeof(blk) == TYPE_RECT2 and _rects_overlap(srect, blk):
						errors.append("hq_sites '%s': sovrapposto a un blocco urbano" % sid)
			# Adiacenza a una strada.
			var s_nearest := INF
			for j in range(roads.size()):
				if typeof(roads[j]) == TYPE_RECT2:
					s_nearest = minf(s_nearest, _rect_distance(srect, roads[j]))
			if s_nearest > ADJACENT_MAX:
				errors.append("hq_sites '%s': non adiacente a una strada (distanza %.1f)" % [sid, s_nearest])
		# Sovrapposizioni lotto-sede tra loro.
		for i in range(hq_sites.size()):
			var si: Variant = hq_sites[i]
			if typeof(si) != TYPE_DICTIONARY or typeof(si.get("rect", null)) != TYPE_RECT2:
				continue
			for j in range(i + 1, hq_sites.size()):
				var sj: Variant = hq_sites[j]
				if typeof(sj) != TYPE_DICTIONARY or typeof(sj.get("rect", null)) != TYPE_RECT2:
					continue
				if _rects_overlap(si["rect"], sj["rect"]):
					errors.append("hq_sites '%s' e '%s': sovrapposti" % [String(si["id"]), String(sj["id"])])
	return errors


# Coordinate/dimensioni "interi" (i float con parte frazionaria zero vanno bene:
# il JSON può restituire entrambi, come in SaveSystem._is_int).
static func _is_tile_int(v: Vector2) -> bool:
	return is_equal_approx(v.x, floorf(v.x)) and is_equal_approx(v.y, floorf(v.y))


static func _layout_errors_v4(layout: Dictionary) -> Array:
	var errors: Array = []
	var dimensions := {"grid_w": GRID_W3, "grid_h": GRID_H3,
			"world_w": WORLD_W3, "world_h": WORLD_H3, "world_version": 4}
	for key in dimensions:
		if layout.get(key) != dimensions[key]:
			errors.append("layout: '%s' deve valere %d" % [key, dimensions[key]])
	for key in ["roads", "bridges", "districts", "hq_sites", "blocks"]:
		if typeof(layout.get(key)) != TYPE_ARRAY:
			errors.append("layout: manca '%s' (Array)" % key)
	if not errors.is_empty():
		return errors

	var rv: Variant = layout.get("river")
	if not _v4_grid_rect(rv):
		return ["fiume: rettangolo intero atteso dentro la griglia"]
	var river: Rect2 = rv
	if river.position.x != 0 or river.size.x != GRID_W3 \
			or river.position.y <= 0 or river.end.y >= GRID_H3:
		errors.append("fiume: atteso a tutta larghezza con due sponde")
	var roads: Array = layout["roads"]
	if roads.is_empty():
		return errors + ["strade: rete vuota"]
	var has_alley := false
	for r in roads:
		if not _v4_grid_rect(r) or minf(r.size.x, r.size.y) != 2 or maxf(r.size.x, r.size.y) < 4:
			return errors + ["strade: rettangoli assiali interi, larghi 2 e lunghi almeno 4 tile"]
		has_alley = has_alley or (maxf(r.size.x, r.size.y) <= V4_SIDE_DEPTH + 1)
	if not has_alley:
		errors.append("strade: manca un vicolo")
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
	if not _v4_roads_connected(roads):
		errors.append("strade: rete non connessa")

	var occupied := roads.duplicate()
	occupied.append(river)
	var orientations := {}
	for key in ["districts", "hq_sites"]:
		var districts: bool = key == "districts"
		var entries: Array = layout[key]
		var expected := DISTRICTS_V2.size() + DISTRICTS_V3_NEW.size() if districts \
				else HQ_SITES_V2.size() + HQ_SITES_V3_NEW.size()
		if entries.size() != expected:
			errors.append("%s: attesi %d lotti" % [key, expected])
		var seen := {}
		for entry in entries:
			if typeof(entry) != TYPE_DICTIONARY or typeof(entry.get("id")) != TYPE_STRING:
				errors.append("%s: voce senza id" % key)
				continue
			var id: String = entry["id"]
			var ref := _district_v3_ref(id) if districts else _hq_site_v3_ref(id)
			if ref.is_empty() or seen.has(id):
				errors.append("%s: id sconosciuto o duplicato '%s'" % [key, id])
			else:
				if entry.get("name") != ref["name"] or (districts and entry.get("color") != ref["color"]):
					errors.append("%s '%s': nome o colore diverso dal catalogo" % [key, id])
				seen[id] = true
			var raw: Variant = entry.get("rect")
			if not _v4_grid_rect(raw):
				errors.append("%s '%s': rettangolo non intero o fuori griglia" % [key, id])
				continue
			var r: Rect2 = raw
			var label := "%s '%s'" % [key, id]
			_v4_register_rect(r, occupied, label, errors)
			if (districts and minf(r.size.x, r.size.y) < 4) or (not districts and r.size != Vector2(10, 6)):
				errors.append("%s: dimensioni lotto non valide" % label)
				continue
			var front := _v4_access_road(r, roads)
			if not front.has_area():
				errors.append("%s: fronte stradale assente o ambiguo" % label)
				continue
			if districts:
				orientations[front.size.x == 2] = true
				var capacity := int(GameData.location_def(id).get("max_machines", 0))
				var slots := max_slots_for_in(layout, entry)
				if capacity < 1 or slots < capacity:
					errors.append("%s: slot fisici insufficienti per il contratto" % label)
				if not _v4_valid_pads(layout, entry, r, front, slots):
					errors.append("%s: pad non validi" % label)
	if orientations.size() != 2:
		errors.append("quartieri: servono fronti sia orizzontali sia verticali")

	var blocks: Array = layout["blocks"]
	if blocks.is_empty():
		errors.append("blocchi: lista vuota")
	for i in range(blocks.size()):
		if not _v4_grid_rect(blocks[i]):
			errors.append("blocco %d: rettangolo non intero o fuori griglia" % i)
		else:
			_v4_register_rect(blocks[i], occupied, "blocco %d" % i, errors)
	return errors


static func _v4_grid_rect(value: Variant) -> bool:
	if typeof(value) != TYPE_RECT2:
		return false
	var r: Rect2 = value
	return r.has_area() and Rect2(0, 0, GRID_W3, GRID_H3).encloses(r) \
			and r.position == r.position.floor() and r.size == r.size.floor()


static func _v4_register_rect(r: Rect2, occupied: Array, label: String, errors: Array) -> void:
	for other: Rect2 in occupied:
		if r.intersects(other):
			errors.append("%s: sovrapposto a un altro elemento della mappa" % label)
			break
	occupied.append(r)


static func _v4_access_road(r: Rect2, roads: Array) -> Rect2:
	var found := Rect2()
	var best := INF
	var tied := false
	for road: Rect2 in roads:
		var distance := _rect_distance(r, road)
		if distance < best:
			found = road
			best = distance
			tied = false
		elif distance == best:
			tied = true
	if best > ADJACENT_MAX or tied:
		return Rect2()
	# Non basta sfiorare la strada con un angolo: serve un fronte reale.
	if found.size.x == 2 and minf(found.end.y, r.end.y) <= maxf(found.position.y, r.position.y):
		return Rect2()
	if found.size.y == 2 and minf(found.end.x, r.end.x) <= maxf(found.position.x, r.position.x):
		return Rect2()
	return found


static func _v4_valid_pads(layout: Dictionary, entry: Dictionary, r: Rect2, front: Rect2, slots: int) -> bool:
	var pad := pad_for_in(layout, entry)
	if pad.size != Vector2(3, 2) or not r.encloses(pad) or _rect_distance(pad, front) > ADJACENT_MAX:
		return false
	var pads := pads_for_in(layout, entry, slots)
	if pads.size() != slots:
		return false
	for i in range(pads.size()):
		var slot: Rect2 = pads[i]
		if slot.size != Vector2(3, 2) or not r.encloses(slot) or _rect_distance(slot, front) > ADJACENT_MAX:
			return false
		for j in range(i):
			if slot.intersects(pads[j]):
				return false
	return true


# Equivalente al BFS sulle tile: ogni rettangolo intero è connesso; un arco
# esiste solo con almeno una cella in comune o un contatto lungo un lato.
static func _v4_roads_connected(roads: Array) -> bool:
	var queue: Array[int] = [0]
	var visited := {0: true}
	var head := 0
	while head < queue.size():
		var r: Rect2 = roads[queue[head]]
		head += 1
		for i in range(roads.size()):
			if visited.has(i):
				continue
			var other: Rect2 = roads[i]
			var x := minf(r.end.x, other.end.x) - maxf(r.position.x, other.position.x)
			var y := minf(r.end.y, other.end.y) - maxf(r.position.y, other.position.y)
			if (x > 0 and y >= 0) or (y > 0 and x >= 0):
				visited[i] = true
				queue.append(i)
	return visited.size() == roads.size()
