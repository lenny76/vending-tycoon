extends Node2D

# ---------------------------------------------------------------------------
# CityMap: renderizza la città 8-bit vista dall'alto e gestisce l'input.
# È una "vista" su GameState: si ridisegna a ogni game.changed (e ogni frame
# per i cittadini). Il layout ATTIVO dipende dal seme di partita E dalla
# versione del mondo (v0.8.0): MapData.layout_for_seed(game.seed, wv) —
# v1 = generatore storico 64×40 (invariato), v2 = città espansa 128×80
# (fiume, due ponti, viali, dodici quartieri; geometria fissa, il seme varia
# solo i cosmetici). Al cambio di seme o versione corsie, quartieri, pad e
# passanti vengono ricostruiti; gli altri "changed" non toccano la mappa.
# Il click su un quartiere senza concessione valida viene inoltrato a Main
# (bando / accordo / rinnovo). Il click su un lotto sede (layout "hq_sites",
# solo v2) emette hq_site_clicked e apre il modal sede di Main.
# I passanti decorativi camminano SOLO sulle strade del layout attivo: corsie
# assiali ricavate dalle strade (estremi + incroci), senza interpolazioni
# fuori strada.
#
# INPUT TOUCH (mobile): pinch a due dita (zoom ancorato al punto medio + pan
# del punto medio), pan a un dito, tap = click sulla mappa. Gli eventi mouse
# EMULATI dal motore (device = DEVICE_ID_EMULATION) sono ignorati: il touch
# nativo è l'unica fonte per i gesti (niente pan/click doppi, niente ghost
# click dopo un drag); il mouse reale (desktop) resta invariato. API pubblica
# per i consumer della vista — zoom_step, reset_camera_view,
# center_camera_on, camera_world_view (pulsanti zoom e minimap di Main).
#
# RENDER A DUE LAYER (v0.8.0): il disegno è separato in due nodi figli
# MapLayer — _static (terreno, fiume, strade, ponti, quartieri, tessuto
# urbano: cambia solo al rebuild del layout) e _fx (distributori, cittadini,
# etichette, avvisi, lotti sede, hover, riflessi: cambia a ogni frame).
# Ridisegnare _fx NON riprocessa la geometria statica; CityMap stessa non ha
# _draw.
# ---------------------------------------------------------------------------

signal machine_clicked(location_id: String)
signal machine_slot_clicked(location_id: String, slot: int)
signal district_clicked(location_id: String)
signal hq_site_clicked(site_id: String)

var game: Node
var camera: Camera2D
const DATA_MODES := ["", "demand", "stock", "rent", "wear", "distance"]
const DATA_OK := Color8(150, 220, 140)
const DATA_ALERT := Color8(255, 170, 88)
const DATA_BAD := Color8(255, 142, 128)
const DATA_UNKNOWN := Color8(154, 163, 173)
# Anelli di copertura (issue #64): la fascia 85% usa lo stesso verde chiaro di
# distance_tint(0.85); 100% = DATA_OK, 70% = DATA_ALERT, 55% (oltre 2R) è già
# rosso nei lotti. I cerchi sono strokati (draw_circle filled=false).
const COVERAGE_RING_85 := Color8(205, 217, 115)
var data_overlay: String:
	get:
		return _data_overlay
var _data_overlay := ""
var _overlay_values: Dictionary = {}
var _prestige_scores: Dictionary = {}


func set_data_overlay(mode: String) -> void:
	if mode not in DATA_MODES or mode == _data_overlay:
		return
	_data_overlay = mode
	_refresh_data_overlay()
	_request_fx_redraw()


func get_data_overlay() -> String:
	return data_overlay


# --- Copertura/rete (issue #64) ----------------------------------------------
# Isolamento della copertura di una sede sotto l'overlay «distance»: il focus
# vuoto mostra tutte le sedi possedute, un id isola quella sede (anelli in
# evidenza, altre tenute). `level_override` > 0 mostra un'anteprima WHAT-IF
# (acquisto lotto libero a Liv. 1, trasferimento al livello d'origine,
# potenziamento al livello successivo). Funziona anche con l'overlay spento:
# lo stato resta valido e viene applicato al primo set_data_overlay("distance").
func set_coverage_focus(site_id: String, level_override := 0) -> void:
	if site_id.is_empty():
		_coverage_focus = ""
		_coverage_focus_level = 0
		_coverage_focus_data = {}
	else:
		var cov: Dictionary = game.hq_coverage(site_id, level_override)
		if cov.is_empty():
			return  # id fuori dal catalogo del mondo attivo: focus invariato
		if level_override == 0 and not bool(cov["owned"]):
			return  # senza anteprima esplicita si isola solo ciò che è nostro
		_coverage_focus = site_id
		_coverage_focus_level = level_override
		_coverage_focus_data = cov
	_refresh_data_overlay()
	_request_fx_redraw()


func get_coverage_focus() -> String:
	return _coverage_focus


func get_coverage_focus_level() -> int:
	return _coverage_focus_level


# Copertura di ogni sede posseduta (id → dict di game.hq_coverage), aggiornata
# da _refresh_data_overlay quando l'overlay è «distance». Copia difensiva.
func get_coverage_owned() -> Dictionary:
	return _coverage_owned.duplicate(true)


static func prestige_tint(score: float) -> Color:
	return DATA_BAD if score < 40.0 else (DATA_OK if score >= 60.0 else Color8(255, 215, 120))


# -1 = dato non noto/non applicabile. Scorte: gravità 0, 1 o 2.
static func overlay_tint(mode: String, value: float) -> Color:
	if mode.is_empty():
		return Color.TRANSPARENT
	if value < 0.0:
		return DATA_UNKNOWN
	match mode:
		"demand":
			return DATA_OK if value >= 1.0 else (DATA_ALERT if value > 0.0 else DATA_BAD)
		"stock":
			return DATA_BAD if value >= 2.0 else (DATA_ALERT if value >= 1.0 else DATA_OK)
		"rent":
			return Color8(255, 225, 133).lerp(Color8(239, 124, 54), clampf(value, 0.0, 1.0))
		"wear":
			return DATA_OK if value >= 60.0 else (DATA_BAD if value < 30.0 else DATA_ALERT)
		"distance":
			return distance_tint(value)
	return Color.TRANSPARENT


static func distance_tint(efficiency: float) -> Color:
	if efficiency <= 0.0:
		return DATA_UNKNOWN
	if efficiency >= 1.0:
		return DATA_OK
	if efficiency >= 0.85:
		return Color8(205, 217, 115)
	return DATA_ALERT if efficiency >= 0.70 else DATA_BAD


# Per il chip conta la distanza; nel pannello cliente conta l'efficienza,
# con la distanza come spareggio e l'ordine del catalogo a parità di entrambe.
static func service_for_location(state: Node, ids: Array, location_id: String, nearest := false) -> Dictionary:
	var best := {}
	for id in ids:
		var info: Dictionary = state.hq_service_info(id, location_id)
		if not bool(info["reachable"]):
			continue
		if best.is_empty() or (info["distance"] < best["distance"] if nearest else (
			info["efficiency"] > best["efficiency"] or (info["efficiency"] == best["efficiency"]
			and info["distance"] < best["distance"]))):
			best = info
			best["site_id"] = id
	return best


func _refresh_distance_cache() -> void:
	if _distance_valid:
		return
	var ids: Array = game.owned_hq_ids()
	_distance_values.clear()
	for loc in game.locations:
		var id := String(loc["id"])
		var nearest := service_for_location(game, ids, id, true)
		_distance_values[id] = float(nearest.get("efficiency", -1.0))
	_distance_valid = true


# Calcola al cambio di stato/strato, non durante ogni ridisegno animato.
func _refresh_data_overlay() -> void:
	_overlay_values.clear()
	if game == null or _data_overlay.is_empty():
		return
	if _data_overlay == "distance":
		# Issue #64: snapshot della copertura di ogni sede posseduta (pannello
		# «Rete» di Main e anelli della mappa).
		_coverage_owned = {}
		for sid: String in game.owned_hq_ids():
			_coverage_owned[sid] = game.hq_coverage(sid)
		if not _coverage_focus.is_empty():
			# Focus attivo: la copertura isola una sede (o un'anteprima). Se la
			# sede è sparita dal catalogo o non è più posseduta (vendita) il
			# focus si autoinvalida e si torna alla vista «tutte le sedi».
			var cov: Dictionary = game.hq_coverage(_coverage_focus, _coverage_focus_level)
			if cov.is_empty() or (_coverage_focus_level == 0 and not bool(cov["owned"])):
				_coverage_focus = ""
				_coverage_focus_level = 0
				_coverage_focus_data = {}
			else:
				_coverage_focus_data = cov
				for loc in game.locations:
					_overlay_values[String(loc["id"])] = \
						float(cov["by_location"].get(String(loc["id"]), 0.0))
				return
		_coverage_focus_data = {}
		_refresh_distance_cache()
		for loc in game.locations:
			if loc["unlocked"]:
				var id := String(loc["id"])
				_overlay_values[id] = _distance_values.get(id, -1.0)
		return
	if _data_overlay == "demand":
		var board: Dictionary = game.city_demand_board()["locations"]
		for id in board:
			var row: Dictionary = board[id]
			var potential := int(row["total_potential"])
			_overlay_values[id] = -1.0 if not row["known"] else (
				float(row["covered"]) / potential if potential > 0 else 1.0)
		return
	var max_rent := 0.0
	if _data_overlay == "rent":
		for loc in game.locations:
			if loc["unlocked"] and loc["tipo"] == "pubblico":
				max_rent = maxf(max_rent, _active_rent(loc))
	for loc in game.locations:
		if not loc["unlocked"]:
			continue
		var id := String(loc["id"])
		if _data_overlay == "rent":
			_overlay_values[id] = _active_rent(loc) / max_rent if max_rent > 0.0 else 0.0
			continue
		var machines := _machines_of(loc)
		if machines.is_empty():
			_overlay_values[id] = -1.0
			continue
		var severity := 0
		var condition := 0.0
		for m in machines:
			var level := 2 if m["broken"] else (1 if float(m["stock"]) <= GameData.MACHINE_CAPACITY / 4.0 else 0)
			severity = maxi(severity, level)
			condition += float(m["condition"])
		_overlay_values[id] = float(severity) if _data_overlay == "stock" else condition / machines.size()


func _active_rent(loc: Dictionary) -> float:
	var contract: Dictionary = loc["concessione"]
	return 0.0 if contract["scaduta"] else float(contract.get("canone", 0.0))


func _refresh_prestige() -> void:
	_prestige_scores.clear()
	for loc in game.locations:
		_prestige_scores[loc["id"]] = game.location_prestige(loc["id"])["score"]

const CITIZEN_COUNT := 60
const CITIZEN_COUNT_V2 := 120        # la città espansa è 4× più grande
const CITIZEN_COUNT_V3 := 150        # world v3 (~2,3× l'area di v2): più
                                     # passanti, la LOD del disegno resta
                                     # invariata (vedono solo la vista)
const ZOOM_MIN := 0.6
const ZOOM_MAX := 4.0
const DRAG_THRESHOLD := 6.0
const SWITCH_CHANCE := 0.4        # probabilità di cambiare strada a un incrocio
const SWITCH_COOLDOWN := 0.6      # s di attesa prima di un altro cambio (niente oscillazioni)
const LANE_MARGIN := 6.0          # i segmenti corsia restano dentro i bordi strada
const LANE_OFF := 9.0             # offset laterale massimo del passante dal centro strada
# Issue #61 (v0.22): sheet premium del distributore — 3 celle 32×32 con il
# LED di stato già cotto (verde attivo / giallo scorte / rosso guasto). Asset
# vettoriale: il filtro LINEAR va impostato sul layer _fx in _ready (texture_filter
# non è ereditato dai figli in Godot 4).
# Issue #63 (v0.22): 3 tipi di distributore × 3 stati in celle 32×32.
# Righe: 0 caffè, 1 snack, 2 bibite; colonne: 0 attivo, 1 scorte basse,
# 2 guasto (stessi LED cotto dell'atlante singolo, pixel (21,10)).
const MACHINE_SHEET := preload("res://assets/grafica_premium/distributori_tipi_mappa.png")
const MACHINE_FRAME_SIZE := Vector2(32, 32)
const MACHINE_CELL_SIZE := Vector2(32, 32)
const MACHINE_TYPE_ROWS := {"coffee": 0, "snack": 1, "drinks": 2}
const DISTRICT_SIGN_SHEET := preload("res://assets/prototipi/insegne_moderno.png")
# Grafica flat moderno con profondità (guida assets/style/style_guide_flat_moderno.md):
# atlas moderni degli edifici (stessi frame/griglie degli SVG 8-bit, ora legacy)
# e tasselli di superficie (64×16: 0 erba, 1 asfalto, 2 marciapiede, 3 acqua).
# Issue #61 (v0.22): atlanti premium (stesse griglie/indici dei moderni).
const BUILDING_ATLAS := preload("res://assets/grafica_premium/edifici_citta_premium.png")
const NEIGHBORHOOD_ATLAS := preload("res://assets/grafica_premium/edifici_quartiere_premium.png")
const URBAN_ATLAS := preload("res://assets/mappa/tessuto_quartieri_moderno.png")
const TILES_MODERN := preload("res://assets/mappa/tiles_moderno.png")
const TILE_CELL := 16
const URBAN_CELL := Vector2(48, 48)
const BUILDING_CELL := Vector2(72, 72)
const HQ_ATLAS := preload("res://assets/grafica_premium/sedi_livelli_premium.png")
const BUILDING_FRAMES := {
	"station": 0, "office": 1, "park": 2, "school": 3, "hospital": 4,
	"gym": 5, "supermarket": 6, "stadium": 7, "university": 8, "factory": 9,
	"mall": 10, "bus_terminal": 11, "hq_centro": 12, "hq_quartiere": 13,
	"hq_periferia": 14,
}
const NEIGHBORHOOD_FRAMES := {
	"market": 0, "clinic": 1, "library": 2, "museum": 3, "sports_center": 4,
	"bakery": 5, "cinema": 6, "workshop": 7, "swimming_pool": 8, "post_office": 9,
	"hotel": 10, "coworking": 11,
}
# Fotogrammi riusati a rotazione nelle due fasce sud: i tipi affini
# condividono la sagoma, mentre tinta dell'insegna e nome distinguono i lotti.
const SOUTH_NEIGHBORHOOD_FRAMES := {
	"theater": 6, "pharmacy": 1, "pizzeria": 5, "metro": 7,
	"council": 9, "gallery": 3, "planetarium": 4, "academy": 2,
	"research": 11, "nightclub": 10, "courthouse": 0, "florist": 8,
}
const SOUTH_BUILDING_FRAMES := {
	"fish_market": 6, "lido": 5, "harbor": 11, "bike_shop": 3,
	"botanical": 2, "convention": 10, "brewery": 9, "observatory": 8,
	"ice_rink": 7, "tech_hub": 1, "tram_depot": 0, "spa": 4,
}
# I 24 lotti v3 usano sagome distinte fra loro, scelte per famiglia:
# servizi di vicinato nell'atlante quartiere, strutture ampie in quello città.
const V3_NEIGHBORHOOD_FRAMES := {
	"food_hall": 0, "dental_clinic": 1, "media_library": 2, "science_museum": 3,
	"bowling": 4, "bookstore": 5, "arcade": 6, "print_shop": 7,
	"aquarium": 8, "community_center": 9, "hostel": 10, "live_club": 11,
}
const V3_BUILDING_FRAMES := {
	"airport": 0, "business_park": 1, "high_school": 3, "veterinary": 4,
	"skate_park": 5, "electronics": 6, "water_park": 7, "data_center": 8,
	"logistics_hub": 9, "marina": 11, "kindergarten": 13, "solar_farm": 14,
}
const DISTRICT_SIGN_SIZE := Vector2(24, 24)
const DISTRICT_SIGN_CELL_SIZE := Vector2(128, 128)
const DISTRICT_SIGN_FRAMES := {
	"station": 0, "office": 1, "hospital": 2, "park": 3, "school": 4, "gym": 5,
}
# Issue #66: foglio premium dei cittadini - 8 archetipi (righe) ×
# 4 fotogrammi di camminata (colonne), celle 32×32 con ombra e bob già cotti.
const CITIZEN_SHEET := preload("res://assets/grafica_premium/cittadini_premium_8.png")
const CITIZEN_CELL_SIZE := Vector2(32, 32)
const CITIZEN_DRAW_SIZE := Vector2(12, 12)   # dimensione a schermo del passante
const CITIZEN_STRIDE := 22.0                 # px percorsi per un ciclo di 4 frame
const MapLayerScript := preload("res://src/map/MapLayer.gd")

# --- Asset «città viva» (issue #18, aggiornati issue #61) ---------------------
# Il LED di stato del distributore è ora cotto nel sheet premium
# (distributore_premium_mappa.png): restano solo gli aloni animati disegnati
# nel layer _fx sopra il nucleo del LED. L'acqua del fiume resta a scala 1:1.
# Colore dell'alone per ogni frame LED (colori esatti del sheet premium):
# verde attivo, giallo scorte, rosso guasto.
const LED_COLS := [
	Color8(62, 207, 110), Color8(242, 201, 76), Color8(229, 72, 77),
]
const POPUP_SHEET := preload("res://assets/grafica_premium/popup_euro_premium.png")
const POPUP_FRAME_SIZE := Vector2(64, 40)
const POPUP_DRAW_SIZE := POPUP_FRAME_SIZE * 0.75
# La scritta «+€» si alza all'interno della cella durante l'animazione.
const POPUP_AMOUNT_BASELINES := [7.0, 6.0, 3.0, 1.5]
# Riga 0: moneta in rotazione; riga 1: scintilla. Quattro frame per riga.
const SALE_PARTICLE_SHEET := preload("res://assets/grafica_premium/particelle_premium.png")
const SALE_PARTICLE_CELL_SIZE := Vector2(16, 16)
const SALE_PARTICLE_VECTORS := [Vector2(-32, -19), Vector2(-14, -33), Vector2(14, -32), Vector2(32, -17)]
const RAIN_SPLASH_SHEET := preload("res://assets/grafica_premium/pioggia_schizzi_premium.png")
const RAIN_SPLASH_CELL_SIZE := Vector2(24, 24)
const RAIN_SPLASH_DRAW_SIZE := RAIN_SPLASH_CELL_SIZE * 0.65
const WATER_SHEET := preload("res://assets/mappa/acqua_moderno.png")
const WATER_FRAME_SIZE := Vector2(16, 16)  # 4 frame 16×16 dell'acqua animata
# Testo del pop-up vendite (stesso verde «tutto a posto» di Main.COL_OK).
const POPUP_COL := Color8(150, 220, 140)
# Pop-up «+€» delle vendite: durata in secondi e dislivello di salita (px).
const POPUP_TTL := 1.6
const POPUP_RISE := 26.0
# Furgone decorativo alla fermata delle consegne (solo cosmetico): secondi
# di visibilità dopo show_delivery_stops.
const STOP_VAN_TTL := 4.0

# --- Grafica premium «città viva» (issue #61, v0.22) --------------------------
# Veicoli stradali e furgoni: 10 celle 48×80 orientate a NORD (0 auto rossa,
# 1 auto blu, 2 auto bianca, 3 bici, 4 furgone città bianco tintabile con
# l'accento del lotto, 5 furgone consegna VT, 6 scooter, 7 taxi, 8 bus,
# 9 camion). Ombre e dettagli cotti nel
# foglio: nessuna tinta sui colori nativi (modulare sprite rossi/blu produce
# fango). La rotazione usa draw_set_transform con angolo + PI/2: il texture
# guarda a nord, la cella si allinea alla direzione di marcia.
const VEHICLE_SHEET := preload("res://assets/grafica_premium/veicoli_premium_esteso.png")
const VEHICLE_CELL_SIZE := Vector2(48, 80)
const VEHICLE_DRAW_SIZE := Vector2(10.0, 16.7)  # auto/bici in strada
const STREET_VEHICLE_CELLS := [0, 1, 2, 6, 7, 0, 8, 1, 9, 2]
const VAN_DRAW_SIZE := Vector2(12.0, 20.0)      # furgoni (corpo ~8.5×16 ruotato)
# Alberi: 4 celle 32×32 (0 tondo, 1 a lobi, 2 conifera, 3 fiorito). Le
# varianti procedurali storiche vengono rimappate: 0 tondo→0, 1 cipresso→2,
# 2 latifoglia→1; i park usano la cella fiorita (3).
const TREE_SHEET := preload("res://assets/grafica_premium/alberi_premium.png")
const TREE_CELL_SIZE := Vector2(32, 32)
const TREE_DRAW_SIZE := Vector2(15, 15)         # cella a schermo (ombra inclusa)
const TREE_VARIANT_MAP := [0, 2, 1, 3]          # variante storica → cella sheet

# Palette urbana v2 (facciate dei blocchi decorativi, auto, alberi).
const URBAN_COLS := [
	Color8(96, 100, 110), Color8(120, 108, 92), Color8(88, 96, 108), Color8(110, 100, 110),
]
const CAR_COLS := [
	Color8(196, 84, 70), Color8(88, 132, 190), Color8(210, 178, 92), Color8(150, 156, 164),
	Color8(101, 174, 151),
]
const STREET_PAINT := Color8(227, 225, 209)
const STREET_METAL := Color8(55, 66, 79)
const STREET_LAMP := Color8(255, 216, 144)
const SIGNAL_RED := Color8(247, 103, 99)
const SIGNAL_GREEN := Color8(100, 230, 160)
const SOFT_SHADOW := Color(0.039, 0.055, 0.086, 0.24)
const SKY_NIGHT := Color("#121b3b")
const SKY_DAWN := Color("#f3cfb2")
const SKY_TWILIGHT := Color("#eda063")
const UMBRELLA_COLORS := [Color("#52838d"), Color("#916478"), Color("#a38958")]
const CONCERT_COLORS := [Color("#5ad9f0"), Color("#e87aaa"), Color("#ac9ffb")]
enum EventFx { HEAT = 1, CONCERT = 2, BLACKOUT = 4 }
const WINDOW_WARM := Color("#ffde9f")
const CLOSE_DETAIL_ZOOM := 0.72
var _window_rows := PackedVector3Array()
var _name_plates: Dictionary = {}
var _traffic_peak := 0.0
const NIGHT_SIGN_IDS := [&"gym", &"supermarket", &"mall", &"market", &"bakery", &"cinema",
		&"hotel", &"stadium", &"sports_center", &"swimming_pool", &"theater", &"pizzeria",
		&"metro", &"nightclub", &"convention", &"spa",
		# Issue #62 (world v3): vita notturna e locali delle nuove fasce.
		&"live_club", &"arcade", &"food_hall"]
var _front_pads: Dictionary = {}
var _slot_pads: Dictionary = {}
enum StreetProp { LAMP, SHELTER, PLANTER, SIGN }

# Palette dei lotti sede: colore d'accento per lotto (cartelli, capannoni).
# I nomi dei lotti stanno in MapData.HQ_SITES_V2 / HQ_SITES_V3_NEW /
# GameData.HQ_SITES (id e nomi combaciano). Issue #62 (world v3): i 4 nuovi
# lotti hanno accenti propri; hq_col(id) è la lookup SAFE per id ignoti
# (fallback deterministico sull'oro del lotto centrale).
const HQ_COLS := {
	"hq_centro": Color8(216, 158, 84),      # #D89E54 ambra
	"hq_quartiere": Color8(110, 147, 200),  # #6E93C8 azzurro
	"hq_periferia": Color8(143, 174, 110),  # #8FAE6E verde
	"hq_sud_a": Color8(229, 174, 88),
	"hq_sud_b": Color8(104, 184, 218),
	"hq_sud_c": Color8(117, 194, 146),
	"hq_ovest": Color8(202, 141, 177),
	"hq_est": Color8(157, 151, 221),
	"hq_nord": Color8(126, 170, 214),       # azzurro nord (v3)
	"hq_lungofiume": Color8(96, 186, 178),  # teal lungofiume (v3)
	"hq_sud_d": Color8(214, 158, 118),      # terracotta sud D (v3)
	"hq_sud_e": Color8(150, 190, 120),      # verde oliva sud E (v3)
}


# Accento di un lotto sede: la palette HQ con fallback deterministico (mai
# crash su id ignoti — es. salvataggi con lotti di world diversi).
static func hq_col(id: String) -> Color:
	return HQ_COLS.get(id, HQ_COLS["hq_centro"])

# --- Helper puri di adattamento (v0.6.0) -------------------------------------
# Funzioni STATICHE e PURE (nessuna dipendenza da nodi live): verificabili
# headless con size arbitrari (vedi tools/test_interfaccia.gd). Lo stretch è
# DISABLED (project.godot): il viewport coincide con la size della finestra,
# quindi su un telefono in verticale è portrait (es. 430×930) — mai ASSUMERE
# la size base.
#
# v0.8.0: le dimensioni del mondo letto da questi helper sono le VARIABILI
# STATICHE fit_world_w/fit_world_h (default = costanti v1 1024×640): CityMap
# le allinea al layout ATTIVO in _rebuild_layout (v2: 2048×1280), così il fit
# e il cover restano geometria-corretti su entrambe le versioni e i chiamanti
# a un argomento (test inclusi) continuano a vedere il contratto v0.6.0.

static var fit_world_w := MapData.WORLD_W
static var fit_world_h := MapData.WORLD_H

# Portrait = viewport più alto che largo. Regola strict: il quadrato (h == w)
# non è portrait — in headless la size di default è quadrata (1100×1100) e va
# trattata come landscape (fit 0.92 invariato).
static func is_portrait(vp_size: Vector2) -> bool:
	return vp_size.y > vp_size.x


# Zoom COVER in portrait: la mappa riempie il viewport in ENTRAMBE le
# dimensioni (max dei due rapporti: quello che comanda è l'asse "carente").
# Niente margini, niente strisce di vuoto sopra/sotto: l'esplorazione avviene
# con pan (drag) e zoom-in (vedi effective_zoom_min).
static func portrait_cover_zoom(vp_size: Vector2) -> float:
	return maxf(vp_size.x / float(fit_world_w), vp_size.y / float(fit_world_h))


# Zoom di fit per qualsiasi orientamento: portrait = COVER (la mappa riempie
# tutto il viewport); landscape = INVARIATO (min dei due assi × 0.92), come
# prima della v0.6.0.
static func fit_zoom(vp_size: Vector2) -> float:
	if is_portrait(vp_size):
		return portrait_cover_zoom(vp_size)
	return minf(vp_size.x / float(fit_world_w), vp_size.y / float(fit_world_h)) * 0.92


# Limite INFERIORE dello zoom manuale (rotellina): in landscape resta ZOOM_MIN
# (comportamento desktop invariato); in portrait vale il COVER
# (portrait_cover_zoom): lo zoom manuale minimo È il full-screen, quindi non
# si può zoomare OUT sotto il viewport e il vuoto non appare mai. Lo zoom
# manuale può solo salire (esplorazione più ravvicinata della mappa).
static func effective_zoom_min(vp_size: Vector2) -> float:
	if is_portrait(vp_size):
		return portrait_cover_zoom(vp_size)
	return minf(ZOOM_MIN, fit_zoom(vp_size))


# --- Helper puri «città viva» (issue #18) ------------------------------------
# Statici e puri come gli helper di adattamento: verificabili headless senza
# scena (vedi tools/test_layout.gd e tools/test_interfaccia.gd).

# Frame LED del distributore (issue #61: il foglio premium ha il LED cotto,
# cella 0 verde / 1 giallo / 2 rosso; la stessa enum resta per Main.gd):
# 0 = verde attivo, 1 = giallo scorte basse (stock <= 1/4 della capacità,
# vuoto compreso), 2 = rosso guasto.
static func machine_led_frame(m: Dictionary) -> int:
	if bool(m.get("broken", false)):
		return 2
	if int(m.get("stock", 0)) <= int(GameData.MACHINE_CAPACITY / 4.0):
		return 1
	return 0


# Riga del foglio tipi (issue #63): 0 caffè, 1 snack, 2 bibite. Usa l'helper
# unico GameData.machine_type_for_product (condiviso con Main e test).
static func machine_type_row(product_id: String) -> int:
	return int(MACHINE_TYPE_ROWS.get(GameData.machine_type_for_product(product_id), 2))


# Alpha della tinta serale del ciclo giorno/notte: 0 fino alle 16:00 (960 min),
# smoothstep fino a 0.42 a mezzanotte (1440 min). Monotona in [960, 1440].
static func time_tint_alpha(minute: int) -> float:
	var t := clampf((float(minute) - 960.0) / 480.0, 0.0, 1.0)
	return 0.42 * t * t * (3.0 - 2.0 * t)


static func close_detail(zoom: float) -> bool:
	return zoom >= CLOSE_DETAIL_ZOOM


static func building_shadow(bounds: Rect2) -> Rect2:
	return Rect2(bounds.position + bounds.size * Vector2(0.18, 0.22) + Vector2(5, 6),
		bounds.size * Vector2(0.70, 0.66))


static func window_light(minute: int, powered: bool) -> float:
	return smoothstep(0.05, 0.35, time_tint_alpha(minute)) if powered else 0.0


static func dawn_light(minute: int) -> float:
	return 0.10 * smoothstep(355.0, 405.0, float(minute)) \
			* (1.0 - smoothstep(425.0, 545.0, float(minute)))


static func twilight_alpha(minute: int) -> float:
	return 0.16 * smoothstep(960.0, 1035.0, float(minute)) \
			* (1.0 - smoothstep(1060.0, 1160.0, float(minute)))


static func morning_haze(minute: int) -> float:
	return 0.13 * smoothstep(350.0, 390.0, float(minute)) \
			* (1.0 - smoothstep(405.0, 530.0, float(minute)))


# Slittamento in minuti a gruppi di accensione, indipendente dall'ordine
# con cui i lotti entrano nella vista. A mezzanotte tutti a regime.
static func light_delay(key: int) -> int:
	return (posmod(key, 9) - 4) * 7


static func event_visual_flags(events: Array) -> int:
	var flags := 0
	for entry: Dictionary in events:
		match entry["id"]:
			"heatwave": flags |= EventFx.HEAT
			"stadium_concert": flags |= EventFx.CONCERT
			"blackout": flags |= EventFx.BLACKOUT
	return flags


static func citizen_umbrella(crowd_seed: float) -> int:
	# Il seme esiste già nel passante; uso la parte frazionaria moltiplicata
	# per non correlare copertura e visibilità della folla.
	var slot := int(fposmod(crowd_seed * 137.0, 1.0) * 5.0)
	return slot if slot < UMBRELLA_COLORS.size() else -1


static func v3_building_tint(id: String) -> Color:
	var palette := posmod(id.hash(), 10) - 5
	if palette >= 0:
		palette += 1
	return Color(1.0 + palette * 0.010, 1.0 + palette * 0.007, 1.0 + palette * 0.004)


# Pioggia deterministica per (seme di partita, giorno): circa un giorno su
# quattro. Stesso input => stesso risultato, in ogni sessione.
static func rain_on_day(seed_val: int, day: int) -> bool:
	return GameData.rain_on_day(seed_val, day)


static func sign_lights_enabled(events: Array) -> bool:
	return (event_visual_flags(events) & EventFx.BLACKOUT) == 0


# Un passante è visibile se il suo seme casuale sta sotto la soglia della
# quota di transito del quartiere (share in [0, 1]): al picco della folla
# (share = 1) tutti sono visibili, a quota 0 resta il 25% di base.
static func crowd_visible(crowd_seed: float, share: float) -> bool:
	return crowd_seed < 0.25 + 0.75 * clampf(share, 0.0, 1.0)


# Origine in pixel della cella del foglio premium cittadini (issue #66:
# 8 archetipi × 4 fotogrammi di camminata, celle 32×32). La variante del
# passante [0..7] mappa direttamente sulla riga:
# ogni passante tiene l'archetipo fisso (issue #41: niente lampeggio tra
# celle); il fotogramma è scelto a disegno da citizen_walk_frame. Varianti
# fuori range vengono clampate a [0, 7].
static func citizen_cell_origin(variant: int, frame := 0) -> Vector2:
	var v := clampi(variant, 0, 7)
	return Vector2(frame * CITIZEN_CELL_SIZE.x, v * CITIZEN_CELL_SIZE.y)


# Fotogramma di camminata [0..3] del passante: la fase deriva dalla distanza
# percorsa sulla corsia (ct["s"]) più un offset individuale (ct["walk_offset"],
# [0,1)) per sfasare la folla. Funzione pura e deterministica, chiamata a
# disegno: nessuna modifica alla simulazione (issue #61).
static func citizen_walk_frame(distance: float, walk_offset: float) -> int:
	return floori(fposmod(float(distance) / CITIZEN_STRIDE + float(walk_offset), 1.0) * 4.0)


# --- Layer di disegno (v0.8.0) ------------------------------------------------
# _static: geometria (rilasciata solo al rebuild). _fx: animati/eventi
# (rilasciati a ogni frame da _process e dagli hover).
var _static: Node2D
var _fx: Node2D
# Tasselli di superficie 16×16 (ImageTexture ritagliate da TILES_MODERN):
# 0 erba, 1 asfalto, 2 marciapiede, 3 acqua base. Create al primo uso.
var _tile_tex: Array = []

var _citizens: Array = []
var _lanes: Array = []
var _walk_clock := 0.0
var _hover: Dictionary = {}
var _fit_done := false

# Layout ATTIVO (v0.5.0/v0.8.0): MapData.layout_for_seed(game.seed, wv).
# Il layout vuoto distingue l'avvio da qualunque coppia seme/versione.
var _layout: Dictionary = {}
var _layout_seed := -1
var _layout_wv := 1
var _bridge_spans: Array[Rect2] = []
var _district_visuals: Dictionary = {}
var _street_crossings: Array[Rect2] = []
var _street_zebras: Array[Vector3] = []
var _street_props: Array[Vector4] = []
var _street_signals: Array[Vector3] = []
var _street_arrows: Array[Vector3] = []
var _street_traffic: Array[Vector4] = []
var _street_wet: Array[Vector3] = []
var _street_lamps := PackedVector3Array()
var _park_flights: Array[Vector4] = []
var _night_signs: Array[Vector2] = []
var _night_sign_colors: PackedColorArray = []
var _sign_delays := PackedInt32Array()
var _rain_seeds: PackedVector2Array = []
var _rain_enabled := false
var _sign_lights_day := -1
var _sign_lights_seed := 0
var _sign_lights_enabled := true
var _event_fx := 0
var _stadium_lot := Rect2()
var _heat_sources := PackedVector3Array()
var _light_veil: GradientTexture2D
var _haze_veil: GradientTexture2D
var _beam_points := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _beam_colors := PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT, Color.TRANSPARENT])
var _water_seeds: PackedVector3Array = []
var _decor_hq_sites: Dictionary = {}
var _distance_values: Dictionary = {}
var _distance_valid := false
# Copertura/rete (issue #64): focus dell'isolamento (vuoto = tutte le sedi),
# livello di anteprima (>0 = what-if), snapshot delle copie delle sedi
# possedute e dati di copertura del focus (game.hq_coverage).
var _coverage_focus := ""
var _coverage_focus_level := 0
var _coverage_owned: Dictionary = {}
var _coverage_focus_data: Dictionary = {}
var _machine_stock_seen: Dictionary = {}
var _restock_glints: Dictionary = {}

# Furgone delle consegne: copia difensiva dei punti del percorso in pixel
# mondo (convertiti da TILE), lunghezze cumulative dei segmenti e avanzamento
# normalizzato in [0, 1]. È pura vista: nessuna dipendenza dall'economia.
var _delivery_points: Array[Vector2] = []
var _delivery_lengths: Array[float] = []
var _delivery_total_len := 0.0
var _delivery_progress := 0.0

# --- Stato «città viva» (issue #18) -------------------------------------------
# Orologio di animazione monotono (mai riavvolto): deriva nuvole, pioggia e
# scorrimento dell'acqua. _day_minute/_day_phase: orario del ciclo giorno/
# notte spinto da Main (_sync_city_clock). _traffic_by_id: transito per
# locazione (CityRhythm) che regola la densità dei passanti. _popups: pop-up
# «+€» delle vendite {pos, text, age}. _stop_van_ids/_stop_van_timer: fermate
# delle consegne con furgone decorativo a tempo.
var _anim_time := 0.0
var _day_minute := 0
var _day_phase := 0
var _traffic_by_id: Dictionary = {}
var _popups: Array = []
var _stop_van_ids: Array[String] = []
var _stop_van_accents: Dictionary = {}
var _stop_van_timer := 0.0

# pan
var _dragging := false
var _navigation_blocked := false
var _moved := false
var _drag_screen := Vector2.ZERO
var _cam_start := Vector2.ZERO

# Touch nativo (mobile): dito (index) → posizione screen in px viewport. Il
# tracking delle dita abilita il pinch a due dita e il pan a un dito; la
# vista "ancora" del pinch (punto medio + distanza) vive in _pinch_mid /
# _pinch_dist e viene riancorata a ogni movimento.
var _fingers: Dictionary = {}
var _pinch_mid := Vector2.ZERO
var _pinch_dist := 0.0


func _ready() -> void:
	game = get_node("/root/Game")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_static = MapLayerScript.new()
	_static.owner_map = self
	_static.method = &"_draw_static_content"
	add_child(_static)
	# Tasselli di superficie ripetuti (draw_texture_rect con tile = true).
	_static.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_fx = MapLayerScript.new()
	_fx.owner_map = self
	_fx.method = &"_draw_fx_content"
	# Issue #61: gli asset premium (distributori, cittadini, veicoli, furgoni)
	# sono vettoriali, non pixel art: filtro LINEAR sul layer animato. In
	# Godot 4 texture_filter NON è ereditato dai figli (il default di progetto
	# è NEAREST), quindi va impostato esplicitamente. Sul _fx passano anche i
	# fogli 16×16 di acqua e pop-up, disegnati a scala 1:1: nessuna degradazione.
	# Il layer _static resta NEAREST: edifici e tessuti urbani sono scalati e
	# il pixel art va mantenuto croccante (gli alberi premium restano leggermente
	# sgranati: compromesso accettato per non toccare la geometria statica).
	_fx.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_fx)
	var veil_gradient := Gradient.new()
	veil_gradient.set_color(0, Color.WHITE)
	veil_gradient.set_color(1, Color(1, 1, 1, 0))
	_light_veil = GradientTexture2D.new()
	_light_veil.gradient = veil_gradient
	_light_veil.fill_from = Vector2(0, 1)
	_light_veil.fill_to = Vector2(0.55, 0.1)
	_haze_veil = GradientTexture2D.new()
	_haze_veil.gradient = veil_gradient
	_haze_veil.fill_from = Vector2(0, 1)
	_haze_veil.fill_to = Vector2(0, 0.35)
	game.changed.connect(_on_game_changed)
	# Resize live (desktop) e cambio di orientamento (mobile): il segnale è
	# guidato dal sistema, quindi il rifit non avviene a ogni frame (niente
	# jitter) ma solo quando la size del viewport cambia davvero.
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_on_game_changed()


# Al cambio di size del viewport (resize finestra, rotazione dispositivo,
# cambio di classe portrait↔landscape) il fit viene ricalcolato da zero:
# zoom e centratura seguono la nuova size, e _clamp_camera resta coerente
# (pan verticale abilitato quando la mappa è più alta della vista). Il gesto
# touch/screen in corso è annullato: le posizioni delle dita (screen-space)
# non valgono più sulla nuova size.
func _on_viewport_size_changed() -> void:
	_fingers.clear()
	_dragging = false
	_pinch_dist = 0.0
	_fit_camera()


# HUD con backdrop: termina anche un gesto cominciato prima dell'apertura,
# altrimenti il suo rilascio potrebbe essere interpretato come un tap.
func set_navigation_blocked(blocked: bool) -> void:
	if _navigation_blocked == blocked:
		return
	_navigation_blocked = blocked
	if blocked:
		_fingers.clear()
		_dragging = false
		_pinch_dist = 0.0
		_hover = {}
		_request_fx_redraw()


# Ricostruisce il layout attivo dal seme di partita E dalla versione del mondo
# (v0.8.0): al cambio di seme (nuova partita, caricamento) o di world_version
# rigenera corsie, quartieri e passanti, e allinea le dimensioni fit degli
# helper statici al layout attivo. Gli altri "changed" (mutazioni economiche)
# escono subito: la mappa non cambia con l'economia.
func _rebuild_layout() -> void:
	var s := int(game.seed)
	var wv := 1
	if game.get("world_version") != null:
		wv = int(game.get("world_version"))
	if not _layout.is_empty() and s == _layout_seed and wv == _layout_wv:
		return
	_layout_seed = s
	_layout_wv = wv
	_layout = MapData.layout_for_seed(s, wv)
	_bridge_spans.clear()
	for road: Rect2 in _layout.get("bridges", []):
		var span := bridge_span(_layout, road)
		if span.has_area():
			_bridge_spans.append(_tile_rect(span))
	_clear_delivery_state()
	fit_world_w = int(_layout.get("world_w", MapData.WORLD_W))
	fit_world_h = int(_layout.get("world_h", MapData.WORLD_H))
	_hover = {}
	_fit_camera()
	_build_lanes()
	_seed_citizens()
	_rebuild_city_details(s)
	_decor_hq_sites.clear()
	_distance_valid = false
	# Issue #64: nuova partita/caricamento => azzera focus e snapshot copertura
	# (la sede isolata potrebbe non appartenere più al mondo attivo).
	_coverage_focus = ""
	_coverage_focus_level = 0
	_coverage_owned = {}
	_coverage_focus_data = {}
	_update_hq_details()
	_machine_stock_seen.clear()
	_restock_glints.clear()
	_track_restock_feedback()
	clear_effects()  # nuova partita/caricamento: via pop-up e furgone fermata
	_static.queue_redraw()
	_fx.queue_redraw()


func _on_game_changed() -> void:
	_rebuild_layout()
	_sync_sign_lights()
	if _update_hq_details():
		_distance_valid = false
		_static.queue_redraw()
	_track_restock_feedback()
	_refresh_prestige()
	_refresh_data_overlay()
	_request_fx_redraw()


func _track_restock_feedback() -> void:
	# Snapshot solo cosmetico, aggiornato da changed: non accede alle azioni di gioco.
	for d: Dictionary in _layout["districts"]:
		var id := String(d["id"])
		var loc := _location_of(id)
		if loc.is_empty() or not bool(loc["unlocked"]):
			_machine_stock_seen.erase(id)
			_restock_glints.erase(id)
			continue
		var machines := _machines_of(loc)
		var previous: PackedInt32Array = _machine_stock_seen.get(id, PackedInt32Array())
		var glints: PackedFloat64Array = _restock_glints.get(id, PackedFloat64Array())
		glints.resize(machines.size())
		var stock := PackedInt32Array()
		for i in range(machines.size()):
			var amount := int(machines[i]["stock"])
			if i < previous.size() and amount > previous[i]:
				glints[i] = _anim_time + 2.2
			stock.append(amount)
		_machine_stock_seen[id] = stock
		_restock_glints[id] = glints


# Piano cosmetico puro in pixel mondo. Intersezioni e rive sono zone di
# esclusione; il seme cambia la sequenza lungo il marciapiede, non la viabilità.
static func street_detail_plan(layout: Dictionary, seed_value: int) -> Dictionary:
	var roads: Array[Rect2] = []
	var crossings: Array[Rect2] = []
	var zebras: Array[Vector3] = []
	var signals: Array[Vector3] = []
	var arrows: Array[Vector3] = []
	var props: Array[Vector4] = []
	var wet: Array[Vector3] = []
	var traffic: Array[Vector4] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x46A119
	var procedural := int(layout.get("world_version", 1)) >= 4
	var river: Rect2 = layout.get("river", Rect2())
	var river_px := Rect2(river.position * MapData.TILE, river.size * MapData.TILE)
	for r: Rect2 in layout.get("roads", []):
		roads.append(Rect2(r.position * MapData.TILE, r.size * MapData.TILE))
	for i in range(roads.size()):
		var h := roads[i]
		if h.size.x <= h.size.y:
			continue
		for v in roads:
			if v.size.y <= v.size.x:
				continue
			if not h.intersects(v):
				# Gli assi dei ponti terminano sul bordo nord del viale C.
				# Apri il cordolo fino alla mezzeria per l'innesto a T.
				if v.end.y == h.position.y and v.position.x < h.end.x and h.position.x < v.end.x:
					crossings.append(Rect2(v.position.x, h.position.y, v.size.x, h.size.y * 0.5))
				continue
			var cross := h.intersection(v)
			var mid := cross.get_center()
			crossings.append(cross)
			for sign_dir in [-1, 1]:
				var arm := float(sign_dir)
				var x := mid + Vector2(22.0 * arm, 0)
				if h.has_point(x + Vector2(4.0 * arm, 0)):
					zebras.append(Vector3(x.x, x.y, 0))
					var a := x + Vector2(20.0 * arm, -7.5 * arm)
					if h.has_point(a + Vector2(8.0 * arm, 0)):
						arrows.append(Vector3(a.x, a.y, PI if arm > 0 else 0.0))
				var y := mid + Vector2(0, 22.0 * arm)
				if v.has_point(y + Vector2(0, 4.0 * arm)):
					zebras.append(Vector3(y.x, y.y, 1))
			# Due teste ortogonali, sfalsate tra incroci e mai entrambe verdi.
			var offset := rng.randf_range(0.0, 10.0)
			if procedural:
				# Nei T il centro dell'intersezione non è quello dell'asse.
				var x := v.position.x - 12.0 if h.position.x < v.position.x else v.end.x + 12.0
				var hs := Vector2(x, h.end.y - 5.0)
				var vs := Vector2(v.position.x + 5.0, h.end.y + 12.0)
				if h.grow(-4.0).has_point(hs) and v.grow(-4.0).has_point(vs):
					signals.append(Vector3(hs.x, hs.y, offset))
					signals.append(Vector3(vs.x, vs.y, offset + 5.0))
			else:
				signals.append(Vector3(mid.x - 26, mid.y + 13, offset))
				signals.append(Vector3(mid.x - 13, mid.y + 26, offset + 5.0))
	var traffic_roads: Array[int] = []
	if procedural:
		for i in range(roads.size()):
			if maxf(roads[i].size.x, roads[i].size.y) >= 16.0 * MapData.TILE:
				traffic_roads.append(i)
		for i in range(traffic_roads.size() - 1, 0, -1):
			var other := rng.randi_range(0, i)
			var swap := traffic_roads[other]
			traffic_roads[other] = traffic_roads[i]
			traffic_roads[i] = swap
		traffic_roads.resize(mini(14, traffic_roads.size()))
	for i in range(roads.size()):
		var road := roads[i]
		var along := Vector2.RIGHT if road.size.x > road.size.y else Vector2.DOWN
		var across := Vector2(-along.y, along.x)
		var length := road.size.dot(along)
		var start := road.get_center() - along * length * 0.5
		var dist := rng.randf_range(46.0, 94.0)
		var index := 0
		while dist < length - 26.0:
			var center := start + along * dist
			if _street_clear(center, crossings, river_px):
				var side := 1.0 if (index + i) % 2 == 0 else -1.0
				var p := center + across * side * 13.0
				var kind := StreetProp.LAMP
				if index % 4 == 1:
					kind = StreetProp.SHELTER if along == Vector2.RIGHT else StreetProp.SIGN
				elif index % 4 == 3:
					kind = StreetProp.PLANTER
				if procedural and kind == StreetProp.SHELTER and (
						dist + 32.0 >= length or not _street_clear(center + along * 26.0, crossings, river_px)):
					kind = StreetProp.LAMP
				props.append(Vector4(p.x, p.y, along.angle(), kind))
				if kind == StreetProp.SHELTER:
					var lamp := p + along * 26.0
					props.append(Vector4(lamp.x, lamp.y, along.angle(), StreetProp.LAMP))
				if wet.size() < 24 and kind != StreetProp.LAMP:
					var puddle := center + across * side * 9.0
					wet.append(Vector3(puddle.x, puddle.y, rng.randf()))
				index += 1
			dist += rng.randf_range(106.0, 145.0)
		for dir in [-1.0, 1.0]:
			if (i in traffic_roads if procedural else traffic.size() < 28):
				traffic.append(Vector4(i, dir, rng.randf(), rng.randi_range(0, CAR_COLS.size() - 1)))
		# Gruppo piccolo sulle arterie: stessa velocità nella medesima corsia,
		# fase distinta per non sorpassare/sovrapporsi.
		if not procedural and along == Vector2.RIGHT and traffic.size() + 2 * (roads.size() - i) <= 28:
			var first := traffic[traffic.size() - 1]
			traffic.append(Vector4(i, 1, fposmod(first.z + 0.47, 1.0), rng.randi_range(0, CAR_COLS.size() - 1)))
			traffic.append(Vector4(i, -1, rng.randf(), -1)) # bici sul margine opposto
	return {"crossings": crossings, "zebras": zebras, "signals": signals, "props": props,
			"arrows": arrows, "traffic": traffic, "wet": wet}


static func _street_clear(point: Vector2, crossings: Array[Rect2], river: Rect2) -> bool:
	if river.has_area() and river.grow(18.0).has_point(point):
		return false
	for cross in crossings:
		if cross.grow(42.0).has_point(point):
			return false
	return true


static func signal_green(seconds: float, phase_offset: float) -> bool:
	# Ultimi 0,5 s di ciascuna fase: rosso in entrambi i sensi.
	return fposmod(seconds + phase_offset, 10.0) < 4.5


static func hq_van_count(vehicles: int, parking_slots: int) -> int:
	return clampi(vehicles, 0, maxi(0, parking_slots))


static func street_vehicle_color(index: int) -> Color:
	return CAR_COLS[posmod(index, CAR_COLS.size())]


static func premium_vehicle_draw_size(cell: int) -> Vector2:
	match cell:
		6: return VEHICLE_DRAW_SIZE * 0.75
		# La lunghezza distingue i mezzi pesanti; la larghezza della cella
		# resta entro i 12,2 px tra i due centri di corsia.
		8: return Vector2(12.0, VEHICLE_DRAW_SIZE.y * 1.45)
		9: return Vector2(12.0, VEHICLE_DRAW_SIZE.y * 1.60)
	return VEHICLE_DRAW_SIZE


func _rebuild_city_details(seed_value: int) -> void:
	var plan := street_detail_plan(_layout, seed_value)
	_street_crossings = plan["crossings"]
	_street_zebras = plan["zebras"]
	_street_signals = plan["signals"]
	_street_props = plan["props"]
	_street_arrows = plan["arrows"]
	_street_traffic = plan["traffic"]
	_street_wet = plan["wet"]
	_street_lamps.clear()
	for i in range(_street_props.size()):
		var prop := _street_props[i]
		if int(prop.w) == StreetProp.LAMP:
			_street_lamps.append(Vector3(prop.x, prop.y, light_delay(i)))
	_stadium_lot = Rect2()
	_heat_sources.clear()
	for i in range(0, _street_wet.size(), 2):
		_heat_sources.append(_street_wet[i])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x46D564
	_rain_seeds.resize(70)
	for i in range(_rain_seeds.size()):
		_rain_seeds[i] = Vector2(rng.randf(), rng.randf())
	_water_seeds.resize(50)
	for i in range(_water_seeds.size()):
		_water_seeds[i] = Vector3(rng.randf(), rng.randf(), rng.randf())
	_park_flights.clear()
	_window_rows.clear()
	_name_plates.clear()
	_front_pads.clear()
	_slot_pads.clear()
	_district_visuals.clear()
	_night_signs.clear()
	_night_sign_colors.clear()
	_sign_delays.clear()
	for d: Dictionary in _layout["districts"]:
		var id := String(d["id"])
		var col: Color = d["color"]
		_front_pads[id] = _tile_rect(MapData.pad_for_in(_layout, d))
		var definition := GameData.location_def(id)
		var pads := MapData.pads_for_in(_layout, d, int(definition.get("max_machines", 1)))
		for i in range(pads.size()):
			pads[i] = _tile_rect(pads[i])
		_slot_pads[id] = pads
		if _layout_wv >= 2 and not _name_plates.has(col):
			_name_plates[col] = _rounded_box(Color("#152131ed"), 6, Color(col.lightened(0.22), 0.84),
				1, 3, SOFT_SHADOW)
		var lot := _tile_rect(d["rect"])
		var body := compact_footprint(lot, id) if _layout_wv >= 2 else lot.grow(-10.0)
		if _layout_wv >= 4:
			var visual := district_visual_v4(lot, _front_pads[id], pads, id)
			_district_visuals[id] = visual
			body = visual["body"]
		var key := id.hash()
		if id == "stadium":
			_stadium_lot = body if _layout_wv >= 4 else lot
		if posmod(key, 3) == 0:
			var p := Vector2(body.get_center().x, body.end.y - 4.0)
			_heat_sources.append(Vector3(p.x, p.y, posmod(key, 101) / 101.0))
		if id not in [&"park", &"stadium", &"swimming_pool", &"sports_center", &"water_park"]:
			var p := body.get_center() + Vector2(-body.size.x * 0.13, body.size.y * 0.21)
			if _layout_wv >= 4:
				p.x = body.get_center().x - 9.5
			_window_rows.append(Vector3(p.x, p.y, light_delay(key)))
		if id == &"park":
			var park := body.get_center() if _layout_wv >= 4 else _park_center(lot)
			for i in range(6):
				var p := park + Vector2(rng.randf_range(-18, 18), rng.randf_range(-12, 12))
				if _layout_wv >= 4:
					p = park + (p - park) * minf(1.0, body.size.x / 96.0)
				_park_flights.append(Vector4(p.x, p.y, rng.randf_range(0, TAU), float(i)))
		if id in NIGHT_SIGN_IDS:
			_night_signs.append(body.get_center() + body.size * (0.12 if _layout_wv >= 4 else 0.24))
			_night_sign_colors.append(d["color"])
			_sign_delays.append(light_delay(key))


# --- Furgone delle consegne: API pubblica -----------------------------------
# La mappa riceve il percorso già risolto in coordinate TILE (centro strade /
# nodi del grafo reale) e un avanzamento normalizzato [0, 1] ricavato dai
# minuti di consegna. Metodi idempotenti e null-safe: prima del _ready (_fx
# ancora assente) o con array vuoto/invalido il furgone resta nascosto.

# Imposta (o sostituisce) il percorso del furgone e il suo avanzamento.
# `points` è un Array[Vector2] in coordinate TILE, con almeno 2 punti validi;
# ne viene fatta una copia in pixel mondo e `progress_minutes` viene normalizzato
# in [0, 1]. Percorsi vuoti, con un solo punto o degeneri nascondono il furgone.
func set_delivery_path(points: Array, progress_minutes: float = 0.0) -> void:
	_clear_delivery_state()
	if points != null and points.size() >= 2:
		var t := float(MapData.TILE)
		var pts: Array[Vector2] = []
		for p in points:
			if typeof(p) != TYPE_VECTOR2:
				continue
			var px: Vector2 = (p as Vector2) * t
			if not pts.is_empty() and px.distance_to(pts.back()) < 0.001:
				continue  # punti consecutivi uguali: nessun segmento nullo
			pts.append(px)
		if pts.size() >= 2:
			var lengths: Array[float] = [0.0]
			var total := 0.0
			for i in range(1, pts.size()):
				total += pts[i - 1].distance_to(pts[i])
				lengths.append(total)
			if total > 0.001:
				_delivery_points = pts
				_delivery_lengths = lengths
				_delivery_total_len = total
				_delivery_progress = clampf(progress_minutes, 0.0, 1.0)
	_request_fx_redraw()


# Aggiorna solo l'avanzamento lungo il percorso attivo (normalizzato in [0, 1]).
func update_delivery(progress_minutes: float) -> void:
	var p := clampf(progress_minutes, 0.0, 1.0)
	if is_equal_approx(p, _delivery_progress):
		return
	_delivery_progress = p
	_request_fx_redraw()


# Nasconde il furgone e il suo percorso.
func clear_delivery() -> void:
	if _delivery_points.is_empty() and is_equal_approx(_delivery_progress, 0.0):
		return
	_clear_delivery_state()
	_request_fx_redraw()


func _clear_delivery_state() -> void:
	_delivery_points.clear()
	_delivery_lengths.clear()
	_delivery_total_len = 0.0
	_delivery_progress = 0.0


func _request_fx_redraw() -> void:
	if _fx != null and is_instance_valid(_fx):
		_fx.queue_redraw()


# --- Tasselli e forme flat moderno (guida grafica) ---------------------------
# Ritaglia i 4 tasselli 16×16 da TILES_MODERN in ImageTexture (una volta sola).
# Null-safe: se l'immagine non è disponibile i chiamanti ripiegano sui colori
# pieni di MapData.COL.
func _ensure_tiles() -> void:
	if not _tile_tex.is_empty():
		return
	var img := TILES_MODERN.get_image()
	if img == null:
		return
	for i in range(4):
		var sub := img.get_region(Rect2i(i * TILE_CELL, 0, TILE_CELL, TILE_CELL))
		_tile_tex.append(ImageTexture.create_from_image(sub))


func _tile(index: int) -> Texture2D:
	_ensure_tiles()
	if index < 0 or index >= _tile_tex.size():
		return null
	return _tile_tex[index]


# StyleBoxFlat arrotondato per le forme flat moderno (angoli morbidi, ombra
# blu-notte opzionale verso sud-est, bordo tonale opzionale — mai nero).
func _rounded_box(col: Color, radius := 6.0, border_col := Color(0, 0, 0, 0), border_w := 0,
		shadow_size := 0, shadow_col := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(radius))
	if border_w > 0:
		sb.set_border_width_all(border_w)
		sb.border_color = border_col
	if shadow_size > 0:
		sb.shadow_size = shadow_size
		sb.shadow_color = shadow_col
		sb.shadow_offset = Vector2(1.5, 2.0)
	return sb


# --- API «città viva» (issue #18) ---------------------------------------------
# Metodi idempotenti e null-safe come quelli del furgone: chiamabili prima del
# _ready e con dati parziali senza effetti collaterali.

# Orario del ciclo giorno/notte spinto da Main (_sync_city_clock): minuto
# nell'intervallo [0, 1440] e fase CityRhythm. Niente avanzamento proprio.
func set_time_of_day(minute: int, phase: int) -> void:
	var lights_changed := _sync_sign_lights()
	if minute == _day_minute and phase == _day_phase and not lights_changed:
		return
	_day_minute = minute
	_day_phase = phase
	_request_fx_redraw()


# Luci e meteo seguono game.day, non il giorno della previsione. La cache
# compatta degli eventi si aggiorna solo al cambio giorno/seme, mai nel draw.
func _sync_sign_lights() -> bool:
	if game == null:
		return false
	var day := int(game.day)
	var seed_value := int(game.seed)
	if day == _sign_lights_day and seed_value == _sign_lights_seed:
		return false
	_sign_lights_day = day
	_sign_lights_seed = seed_value
	var flags := event_visual_flags(game.active_events(day))
	var wet := rain_on_day(seed_value, day)
	var changed := flags != _event_fx or wet != _rain_enabled
	_event_fx = flags
	_rain_enabled = wet
	_sign_lights_enabled = (flags & EventFx.BLACKOUT) == 0
	return changed


# Transito per locazione (dict id → passaggi della fase corrente, da
# game.city_activity): regola la densità dei passanti visibili. Copia difensiva.
func set_traffic(traffic: Dictionary) -> void:
	if traffic == _traffic_by_id:
		return
	_traffic_by_id = traffic.duplicate()
	_traffic_peak = 0.0
	for value in traffic.values():
		_traffic_peak = maxf(_traffic_peak, float(value))
	_request_fx_redraw()


# Pop-up «+€» fluttuante su una vendita: true se la locazione esiste, è
# attiva e ha almeno un distributore (altrimenti il pop-up viene scartato).
func spawn_sale_popup(location_id: String, amount: float) -> bool:
	var d := _district_by_id(location_id)
	if d.is_empty():
		return false
	var loc := _location_of(location_id)
	if loc.is_empty():
		return false
	var machines: Array = _machines_of(loc)
	if machines.is_empty():
		return false
	var pads: Array = MapData.pads_for_in(_layout, d, _max_machines_of(loc, machines))
	var pad: Rect2 = _tile_rect(pads[0] if not pads.is_empty() else MapData.pad_for_in(_layout, d))
	var caption := "+€%.2f" % amount
	# Il badge premium incorpora già il prefisso «+€».
	var digits := caption.trim_prefix("+€")
	var width := ThemeDB.fallback_font.get_string_size(digits, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	_popups.append({"pos": pad.get_center() + Vector2(0.0, -10.0), "text": caption, "age": 0.0,
		"digits": digits, "width": width})
	_request_fx_redraw()
	return true


func clear_popups() -> void:
	if _popups.is_empty():
		return
	_popups.clear()
	_request_fx_redraw()


# Fermate del giro consegne (Array di dict {id, site_id, name, units} da
# game.last_delivery_report["stops"]): un furgone decorativo per cliente
# valido, con l'accento della prima sosta in caso di più sedi. Nessuna influenza sulla
# simulazione (il percorso vero resta set_delivery_path/update_delivery).
func show_delivery_stops(stops: Array) -> void:
	_stop_van_ids.clear()
	_stop_van_accents.clear()
	for s in stops:
		if typeof(s) == TYPE_DICTIONARY:
			# str() invece di String(): accetta qualunque Variant (id sempre
			# String da GameState, ma la conversione diretta abortirebbe su
			# tipi diversi) e mantiene la funzione davvero difensiva.
			var sid := str((s as Dictionary).get("id", ""))
			if not sid.is_empty() and not _stop_van_accents.has(sid):
				_stop_van_ids.append(sid)
				_stop_van_accents[sid] = _delivery_accent(str(s.get("site_id", "")))
	_stop_van_timer = STOP_VAN_TTL if not _stop_van_ids.is_empty() else 0.0
	_request_fx_redraw()


func clear_delivery_stops() -> void:
	_stop_van_ids.clear()
	_stop_van_accents.clear()
	_stop_van_timer = 0.0
	_request_fx_redraw()


# Azzera tutti gli effetti cosmetici (pop-up e furgone fermata): nuova
# partita, caricamento e rebuild del layout.
func clear_effects() -> void:
	_popups.clear()
	_stop_van_ids.clear()
	_stop_van_timer = 0.0
	_request_fx_redraw()


# Posizione interpolata lungo la polilinea alla distanza cumulata `dist` (px).
func _delivery_point_at(dist: float) -> Vector2:
	var n := _delivery_points.size()
	if n == 0:
		return Vector2.ZERO
	if n == 1 or _delivery_total_len <= 0.0:
		return _delivery_points[0]
	var d := clampf(dist, 0.0, _delivery_total_len)
	for i in range(n - 1):
		var end_d: float = _delivery_lengths[i + 1]
		if d <= end_d or i == n - 2:
			var span := end_d - _delivery_lengths[i]
			var t := 0.0 if span <= 0.0 else (d - _delivery_lengths[i]) / span
			return _delivery_points[i].lerp(_delivery_points[i + 1], clampf(t, 0.0, 1.0))
	return _delivery_points[n - 1]


# --- Cittadini (passanti che camminano solo sulle strade) -------------------
# Modello semplice ricavato dalle strade del layout ATTIVO: ogni strada
# diventa una corsia assiale — un segmento con due estremi (i bordi della
# strada) e gli incroci (i punti in cui un'altra strada la attraversa). I
# passanti percorrono la corsia con un offset laterale fisso, invertono agli
# estremi e agli incroci possono cambiare strada. La posizione è sempre
# proiettata sulla corsia: mai interpolazioni fuori dalle strade.

func _build_lanes() -> void:
	_lanes.clear()
	var t := float(MapData.TILE)
	for r in _layout.get("roads", []):
		var pos: Vector2 = r.position * t
		var size: Vector2 = r.size * t
		var a := Vector2.ZERO
		var b := Vector2.ZERO
		var dir := Vector2.ZERO
		var perp := Vector2.ZERO
		if size.x >= size.y:
			# Strada orizzontale: corsia lungo x, al centro della sede stradale.
			var cy := pos.y + size.y / 2.0
			a = Vector2(pos.x + LANE_MARGIN, cy)
			b = Vector2(pos.x + size.x - LANE_MARGIN, cy)
			dir = Vector2.RIGHT
			perp = Vector2.DOWN
		else:
			# Strada verticale: corsia lungo y.
			var cx := pos.x + size.x / 2.0
			a = Vector2(cx, pos.y + LANE_MARGIN)
			b = Vector2(cx, pos.y + size.y - LANE_MARGIN)
			dir = Vector2.DOWN
			perp = Vector2.RIGHT
		_lanes.append({"a": a, "b": b, "dir": dir, "perp": perp,
				"len": (b - a).length(), "cross": []})
	# Incroci: per ogni corsia, i punti in cui una corsia ortogonale la
	# attraversa, con la coordinata lungo la corsia stessa.
	for i in range(_lanes.size()):
		var l: Dictionary = _lanes[i]
		for j in range(_lanes.size()):
			if i == j or absf(l["dir"].dot(_lanes[j]["dir"])) > 0.5:
				continue  # se stessa o parallele: nessun incrocio
			var o: Dictionary = _lanes[j]
			var si: float = (o["a"] - l["a"]).dot(l["dir"])
			var sj: float = (l["a"] - o["a"]).dot(o["dir"])
			if si >= 0.0 and si <= float(l["len"]) and sj >= 0.0 and sj <= float(o["len"]):
				l["cross"].append({"lane": j, "s": si})


func _seed_citizens() -> void:
	_citizens.clear()
	if _lanes.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	# Seme della folla derivato dal seme di partita (deterministico): stesso
	# seme => stessi passanti, semi diversi => folla diversa.
	rng.seed = 20261222 + int(game.seed)
	var n := CITIZEN_COUNT_V3 if _layout_wv >= 3 else (CITIZEN_COUNT_V2 if _layout_wv == 2 else CITIZEN_COUNT)
	for i in range(n):
		var lane := i % _lanes.size()  # distribuzione uniforme sulle strade
		var l: Dictionary = _lanes[lane]
		var c := {
			"lane": lane,
			"s": rng.randf() * float(l["len"]),
			"dir": 1.0 if rng.randf() < 0.5 else -1.0,
			"off": rng.randf_range(-LANE_OFF, LANE_OFF),
			"speed": rng.randf_range(10.0, 26.0),
			"walk_offset": rng.randf(),
			"cool": 0.0,
		}
		c["pos"] = _citizen_pos(c)
		# Quartiere più vicino e seme casuale proprio: la densità visibile
		# dei passanti segue il transito del quartiere (issue #18).
		c["district"] = _nearest_district_id(c["pos"])
		c["crowd_seed"] = rng.randf()
		c["umbrella"] = citizen_umbrella(c["crowd_seed"])
		# Variante fissa dell'archetipo (issue #41): ciascun valore 0..7
		# seleziona una riga del foglio premium esteso (issue #66).
		c["variant"] = rng.randi_range(0, 7)
		_citizens.append(c)


# Quartiere il cui lotto è più vicino al punto mondo `p` (distanza punto-
# rettangolo): serve per legare ogni passante al transito del suo quartiere.
func _nearest_district_id(p: Vector2) -> String:
	var best := ""
	var best_d := INF
	for d in _layout.get("districts", []):
		var lot := _tile_rect(d["rect"])
		var dist := p.distance_squared_to(p.clamp(lot.position, lot.end))
		if dist < best_d:
			best_d = dist
			best = String(d["id"])
	return best


func _citizen_pos(c: Dictionary) -> Vector2:
	var l: Dictionary = _lanes[int(c["lane"])]
	return l["a"] + l["dir"] * float(c["s"]) + l["perp"] * float(c["off"])


func _move_citizens(delta: float) -> void:
	for c in _citizens:
		c["cool"] = maxf(0.0, float(c["cool"]) - delta)
		var l: Dictionary = _lanes[int(c["lane"])]
		var s0: float = float(c["s"])
		var s1: float = s0 + float(c["dir"]) * float(c["speed"]) * delta
		# Incrocio attraversato in questo passo: a volte il passante cambia strada.
		var switched := false
		if float(c["cool"]) <= 0.0:
			for x in l["cross"]:
				if _crossed_between(s0, s1, float(x["s"])):
					if randf() < SWITCH_CHANCE:
						switched = _switch_lane(c, int(x["lane"]), float(x["s"]))
					break
		if switched:
			c["cool"] = SWITCH_COOLDOWN
			c["pos"] = _citizen_pos(c)
			continue
		# Estremi della corsia: andata e ritorno (si resta sempre sulla strada).
		var ln := float(l["len"])
		if s1 < 0.0:
			s1 = -s1
			c["dir"] = -float(c["dir"])
		elif s1 > ln:
			s1 = 2.0 * ln - s1
			c["dir"] = -float(c["dir"])
		c["s"] = clampf(s1, 0.0, ln)
		c["pos"] = _citizen_pos(c)


# Agli incroci il passante può passare alla corsia ortogonale: la nuova
# coordinata è la proiezione del punto d'incrocio sulla corsia di destinazione.
func _switch_lane(c: Dictionary, target: int, cross_s: float) -> bool:
	var l: Dictionary = _lanes[int(c["lane"])]
	var pos: Vector2 = l["a"] + l["dir"] * cross_s + l["perp"] * float(c["off"])
	var o: Dictionary = _lanes[target]
	var s: float = (pos - o["a"]).dot(o["dir"])
	if s < 0.0 or s > float(o["len"]):
		return false
	c["lane"] = target
	c["s"] = s
	c["dir"] = 1.0 if randf() < 0.5 else -1.0
	return true


func _crossed_between(a: float, b: float, x: float) -> bool:
	return (a < x and x <= b) or (b < x and x <= a)


# --- Loop e camera -----------------------------------------------------------

func _process(delta: float) -> void:
	if not _fit_done:
		_fit_camera()
	_anim_time += delta
	if not _popups.is_empty():
		for i in range(_popups.size() - 1, -1, -1):
			var p: Dictionary = _popups[i]
			p["age"] = float(p["age"]) + delta
			if p["age"] >= POPUP_TTL:
				_popups.remove_at(i)
	if _stop_van_timer > 0.0:
		_stop_van_timer = maxf(0.0, _stop_van_timer - delta)
		if _stop_van_timer == 0.0:
			_stop_van_ids.clear()
	_walk_clock = fmod(_walk_clock + delta, 1.0)
	_move_citizens(delta)
	# Solo il layer dinamico: la geometria statica resta in memoria finché
	# cambia il layout (v0.8.0).
	_fx.queue_redraw()


func _fit_camera() -> void:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 0 or vp.y <= 0:
		return
	# Portrait (mobile verticale): la mappa riempie TUTTO il viewport in
	# ENTRAMBE le dimensioni (cover, vedi fit_zoom / portrait_cover_zoom):
	# niente strisce di vuoto sopra/sotto, esplorazione con pan e zoom-in.
	# Landscape: fit invariato (min dei due assi × 0.92). Le dimensioni del
	# mondo sono quelle del layout ATTIVO (fit_world_w/h allineate al rebuild).
	var zoom := fit_zoom(vp)
	camera.zoom = Vector2(zoom, zoom)
	camera.position = Vector2(_layout_world_w() / 2.0, _layout_world_h() / 2.0)
	_fit_done = true


# Mantiene la visuale dentro i bordi della mappa: il pan non si "perde"
# nemmeno con la mappa allargata; se l'intera mappa entra nel viewport,
# la centratura resta quella di _fit_camera. La regola è simmetrica sui due
# assi: in portrait la mappa può essere più alta della vista solo con zoom
# manuale spinto — in quel caso il pan verticale funziona e i bordi mappa non
# si scoprono mai (stessa regola di landscape).
func _clamp_camera() -> void:
	var vp := get_viewport().get_visible_rect().size
	var w := _layout_world_w()
	var h := _layout_world_h()
	var hx := vp.x / (2.0 * camera.zoom.x)
	var hy := vp.y / (2.0 * camera.zoom.y)
	var cx: float = camera.position.x
	var cy: float = camera.position.y
	if hx * 2.0 >= w:
		cx = w / 2.0
	else:
		cx = clampf(cx, hx, w - hx)
	if hy * 2.0 >= h:
		cy = h / 2.0
	else:
		cy = clampf(cy, hy, h - hy)
	camera.position = Vector2(cx, cy)


# Dimensioni del mondo (px) del layout ATTIVO.
func _layout_world_w() -> float:
	return float(_layout.get("world_w", MapData.WORLD_W))


func _layout_world_h() -> float:
	return float(_layout.get("world_h", MapData.WORLD_H))


# --- API camera pubblica (pulsanti zoom e minimap di Main) --------------------
# Quattro metodi per i consumer della vista: Main li collega ai pulsanti
# «−» / «+» / reset della mappa, la Minimap legge la vista corrente ogni
# frame e ci porta il punto del mondo cliccato/toccato. Pura vista: nessuna
# modifica alla simulazione, nessun accesso a GameState.

# Zoom a step rispetto al CENTRO del viewport: direction > 0 avanti (×1.12),
# altrimenti indietro (÷1.12). Stessi limiti del rotellina (effective_zoom_min
# in portrait è il COVER: non si zooma OUT sotto il full-screen).
func zoom_step(direction: int) -> void:
	var vp := get_viewport().get_visible_rect().size
	_zoom_at(vp / 2.0, 1.12 if direction > 0 else 1.0 / 1.12)


# Rifà il fit iniziale e ricentra la mappa (pulsante «reset vista»): portrait
# COVER, landscape fit con margine, centratura sul centro del mondo attivo.
func reset_camera_view() -> void:
	_fit_camera()


# Centra la vista su un punto del MONDO in px (la minimap ci porta il punto
# cliccato/toccato, rapportato alle dimensioni del mondo attivo). Il punto
# viene limitato dai bordi mappa da _clamp_camera: la vista non si perde
# mai fuori dalla città.
func center_camera_on(world_point: Vector2) -> void:
	camera.position = world_point
	_clamp_camera()


# Centro del lotto sede `site_id` nel MONDO (px), per il tasto «Sede» di
# Main (issue #15). Vector2.ZERO se il sito non esiste nel layout attivo.
func hq_site_world_center(site_id: String) -> Vector2:
	for site in _layout.get("hq_sites", []):
		if String(site.get("id", "")) == site_id:
			return _tile_rect(site["rect"]).get_center()
	return Vector2.ZERO


# Rettangolo del MONDO visibile in questo momento (px mondo), centrato sulla
# camera. NON è clipato ai bordi mappa: è la minimap a ritagliarlo per la
# sua viewport. Lettura pura, nessun effetto collaterale (la minimap lo
# chiama a ogni frame).
func camera_world_view() -> Rect2:
	var vp := get_viewport().get_visible_rect().size
	var view_size := vp / camera.zoom
	return Rect2(camera.position - view_size / 2.0, view_size)


# --- Coordinate ------------------------------------------------------------

func _tile_rect(r: Rect2) -> Rect2:
	var t := float(MapData.TILE)
	return Rect2(r.position * t, r.size * t)


func _screen_to_world(s: Vector2) -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	var center := vp / 2.0
	return camera.position + (s - center) / camera.zoom.x


# Entry locazione nel GameState ({} se l'id non è nell'economia attiva: i
# quartieri v2 prima del supporto economico, o salvataggi parziali). I
# chiamanti trattano il dict vuoto come "bloccato".
func _location_of(id: String) -> Dictionary:
	return game._location(id)


# Distributori della locazione (contratto #10: loc["machines"] Array di dict
# macchina nell'ordine degli slot). Difensivo prima di #10: se "machines" non
# è un Array si ripiega sul vecchio loc["machine"] singolo (dict o null).
func _machines_of(loc: Dictionary) -> Array:
	var mv: Variant = loc.get("machines", null)
	if typeof(mv) == TYPE_ARRAY:
		return mv
	var single: Variant = loc.get("machine", null)
	if single != null:
		return [single]
	return []


# Numero di slot fisici mostrati per la locazione: "max_machines" (#10) con
# fallback al numero di macchine installate, minimo 1.
func _max_machines_of(loc: Dictionary, machines: Array) -> int:
	return maxi(1, int(loc.get("max_machines", maxi(1, machines.size()))))


# --- Input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _navigation_blocked:
		return
	# Su mobile il motore emula il mouse dal primo dito (device = EMULATION,
	# vedi core/input/input.cpp): quegli eventi sono GIÀ coperti dai gesti
	# touch nativi qui sotto — gestirli anche noi significherebbe pan/click
	# doppi e "ghost click" dopo un drag o un pinch. Il mouse reale (desktop)
	# porta device MOUSE, quindi il percorso mouse desktop resta invariato.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_press(event.position, event.index)
		else:
			_touch_release(event.position, event.index)
	elif event is InputEventScreenDrag:
		_touch_drag(event.position, event.index)
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_dragging = true
					_moved = false
					_drag_screen = event.position
					_cam_start = camera.position
				else:
					# Un click valido sulla mappa richiede press E release sulla
					# mappa stessa. Se il press è stato consumato da un control UI
					# (es. «Compra scorte» del pannello, il cui release non viene
					# accettato perché il rebuild distacca il pulsante durante la
					# propria emissione) e qui arriva da solo, NON è un click sulla
					# mappa: ignorarlo evita modal spurii del quartiere sotto il cursore.
					var era_in_press := _dragging
					_dragging = false
					if era_in_press and not _moved:
						_handle_click(event.position)
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(event.position, 1.12)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(event.position, 1.0 / 1.12)
	elif event is InputEventMouseMotion:
		if _dragging:
			var ds: Vector2 = event.position - _drag_screen
			if ds.length() > DRAG_THRESHOLD:
				_moved = true
			if _moved:
				camera.position = _cam_start - ds / camera.zoom.x
				_clamp_camera()
		_update_hover(event.position)


# --- Gesti touch nativi (mobile) ----------------------------------------------
# Una sola fonte di verità per il touch: gli eventi mouse emulati dal motore
# sono già stati scartati in cima a _unhandled_input. Semantica:
#  - un dito premuto → pan (stessa soglia DRAG_THRESHOLD del mouse);
#  - due dita → pinch: zoom ancorato al punto medio (puntamento) + pan del
#    punto medio; il primo dito che si solleva lascia il pan al dito residuo;
#  - tap (press + release senza oltrepassare la soglia) → click sulla mappa
#    (_handle_click: quartieri, lotti sede, distributori);
#  - drag/pinch → nessun click (niente ghost click al rilascio).

func _touch_press(pos: Vector2, index: int) -> void:
	_fingers[index] = pos
	if _fingers.size() == 1:
		# Primo dito: parte il pan (stessa semantica del tasto sinistro).
		_dragging = true
		_moved = false
		_drag_screen = pos
		_cam_start = camera.position
	else:
		# Secondo dito (o più): il pan singolo è annullato, parte il pinch.
		_dragging = false
		_refresh_pinch_anchor()


func _touch_release(pos: Vector2, index: int) -> void:
	_fingers.erase(index)
	var n := _fingers.size()
	if n == 0:
		# Ultimo dito sollevato: click solo se il gesto è stato un tap
		# (press e release sulla mappa stessa, sotto soglia).
		if _dragging and not _moved:
			_handle_click(pos)
		_dragging = false
	elif n == 1:
		# Da pinch a un dito: il dito residuo continua il pan, ma il gesto
		# non produce click (era un pinch).
		_dragging = true
		_moved = true
		_drag_screen = _fingers.values()[0]
		_cam_start = camera.position
	else:
		# Ancora due o più dita: riancora il pinch alle dita rimaste.
		_refresh_pinch_anchor()


func _touch_drag(pos: Vector2, index: int) -> void:
	_fingers[index] = pos
	if _fingers.size() >= 2:
		# Pinch: zoom ancorato al punto medio + traslazione del punto medio.
		_dragging = false
		var old_dist := _pinch_dist
		var old_mid := _pinch_mid
		_refresh_pinch_anchor()
		if old_dist > 1.0:
			_zoom_at(_pinch_mid, _pinch_dist / old_dist)
		var mid_move := _pinch_mid - old_mid
		if mid_move.length() > 0.5:
			camera.position -= mid_move / camera.zoom.x
			_clamp_camera()
	elif _dragging:
		# Pan a un dito: identico al drag del mouse (soglia + ancoraggio).
		var ds: Vector2 = pos - _drag_screen
		if ds.length() > DRAG_THRESHOLD:
			_moved = true
		if _moved:
			camera.position = _cam_start - ds / camera.zoom.x
			_clamp_camera()


# Riancora il pinch alle prime due dita pressate (ordine di pressione): il
# punto medio e la distanza fra esse diventano la nuova ancora del gesto.
func _refresh_pinch_anchor() -> void:
	var pts: Array = _fingers.values()
	if pts.size() < 2:
		return
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	_pinch_mid = (a + b) / 2.0
	_pinch_dist = a.distance_to(b)


func _zoom_at(s: Vector2, factor: float) -> void:
	var before := _screen_to_world(s)
	# Limite inferiore adattivo (vedi effective_zoom_min): in landscape resta
	# ZOOM_MIN; in portrait vale il COVER, così lo zoom-out non può mai
	# mostrare vuoto sotto il full-screen.
	var zmin := effective_zoom_min(get_viewport().get_visible_rect().size)
	var nz := clampf(camera.zoom.x * factor, zmin, ZOOM_MAX)
	camera.zoom = Vector2(nz, nz)
	var after := _screen_to_world(s)
	camera.position += before - after
	_clamp_camera()


func _district_at(w: Vector2) -> Dictionary:
	for d in _layout.get("districts", []):
		if _tile_rect(d["rect"]).has_point(w):
			return d
	return {}


# Entry del quartiere nel layout ATTIVO (per id): {} se assente. Usata da
# test e da qualsiasi codice che debba risolvere un id locazione in lotto.
func _district_by_id(id: String) -> Dictionary:
	for d in _layout.get("districts", []):
		if String(d["id"]) == id:
			return d
	return {}


# Lotto sede nel layout ATTIVO sotto il punto dato ({} se assente — anche in
# v1, dove la chiave "hq_sites" non esiste). I lotti sede NON sono quartieri
# economici: nessun pad, nessuna concessione; il click apre il modal sede di
# Main (segnale hq_site_clicked).
func _hq_site_at(w: Vector2) -> Dictionary:
	for site in _layout.get("hq_sites", []):
		if _tile_rect(site["rect"]).has_point(w):
			return site
	return {}


func _handle_click(s: Vector2) -> void:
	var w := _screen_to_world(s)
	# I lotti sede hanno la precedenza sui quartieri: sono lotti edificabili a
	# sé e il click apre il preventivo sede (Main._show_hq_site).
	var site := _hq_site_at(w)
	if not site.is_empty():
		hq_site_clicked.emit(String(site["id"]))
		return
	var d := _district_at(w)
	if d.is_empty():
		return
	var loc: Dictionary = _location_of(String(d["id"]))
	# Locazione assente o senza concessione valida: Main apre il modal
	# (bando / accordo diretto / rinnovo). Locazione attiva: il click apre
	# sempre il pannello del distributore (issue #21) — anche senza machine
	# installate, dove il pannello offre «Installa dal magazzino»; l'acquisto
	# diretto dei distributori non passa più dalla mappa (Sede → magazzino).
	if loc.is_empty() or not bool(loc["unlocked"]) or bool(loc["concessione"]["scaduta"]):
		district_clicked.emit(d["id"])
	else:
		if _layout_wv >= 4:
			var pads: Array = _slot_pads[d["id"]]
			for i in range(mini(pads.size(), _machines_of(loc).size())):
				if pads[i].has_point(w):
					machine_slot_clicked.emit(d["id"], i)
					return
		machine_clicked.emit(d["id"])


func _update_hover(s: Vector2) -> void:
	var w := _screen_to_world(s)
	var found := _district_at(w)
	if found.is_empty():
		found = _hq_site_at(w)
	if found != _hover:
		_hover = found
		_fx.queue_redraw()


# --- Drawing: layer statico (geometria) --------------------------------------

# Tutto ciò che cambia solo al rebuild del layout: terreno, fiume, tessuto
# urbano dei blocchi, quartieri (lotti + edifici + facciate) e strade (con
# i ponti). Il layer viene passato come CanvasItem: le draw_* colpiscono il
# layer, non CityMap.
func _draw_static_content(c: CanvasItem) -> void:
	var world := Rect2(0, 0, _layout_world_w(), _layout_world_h())
	# Terreno: tassello d'erba moderno ripetuto (fallback colore pieno).
	var grass := _tile(0)
	if grass != null:
		c.draw_texture_rect(grass, world, true)
	else:
		c.draw_rect(world, MapData.COL["ground"])
	if _layout_wv >= 2:
		_draw_river(c)
		_draw_urban_blocks(c)
	# Quartieri (lotti + edifici) — layout attivo
	for d in _layout.get("districts", []):
		_draw_district(c, d)
	for i in range(_night_signs.size()):
		c.draw_style_box(_rounded_box(_night_sign_colors[i].darkened(0.55), 2),
				Rect2(_night_signs[i] - Vector2(8, 2), Vector2(16, 4)))
	# Strade — layout attivo (i ponti sono tra le strade)
	for r in _layout.get("roads", []):
		_draw_road(c, r)
	_draw_street_furniture(c)
	_draw_hq_ground(c)
	c.draw_rect(world.grow(-1), Color(SOFT_SHADOW, 0.34), false, 2.0)


func _draw_street_furniture(c: CanvasItem) -> void:
	# Rimuove cordoli/tratteggi che le due strade sovrappongono all'incrocio.
	for cross in _street_crossings:
		c.draw_rect(cross, MapData.COL["road"])
	for z in _street_zebras:
		c.draw_set_transform(Vector2(z.x, z.y), z.z * PI * 0.5)
		for i in range(-2, 3):
			c.draw_rect(Rect2(-3, i * 5 - 1.5, 6, 3), STREET_PAINT)
	for a in _street_arrows:
		c.draw_set_transform(Vector2(a.x, a.y), a.z)
		c.draw_line(Vector2(-5, 0), Vector2(4, 0), STREET_PAINT, 1.6, true)
		c.draw_line(Vector2(1, -3), Vector2(4, 0), STREET_PAINT, 1.6, true)
		c.draw_line(Vector2(1, 3), Vector2(4, 0), STREET_PAINT, 1.6, true)
	for prop in _street_props:
		c.draw_set_transform(Vector2(prop.x, prop.y), prop.z)
		match int(prop.w):
			StreetProp.LAMP:
				c.draw_line(Vector2(0, 0), Vector2(-4, 2), SOFT_SHADOW, 3, true)
				c.draw_line(Vector2(-3, 0), Vector2(0, 0), STREET_METAL, 2, true)
				c.draw_circle(Vector2.ZERO, 3.0, STREET_METAL, true, -1.0, true)
				c.draw_circle(Vector2.ZERO, 1.6, STREET_LAMP.darkened(0.26), true, -1.0, true)
			StreetProp.SHELTER:
				# Banchina, tetto traslucido, panchina e cestino a lato.
				c.draw_line(Vector2(-13, 0), Vector2(17, 0), MapData.COL["sidewalk"], 7.0)
				c.draw_line(Vector2(-8, 1), Vector2(4, 1), SOFT_SHADOW, 7.0, true)
				c.draw_style_box(_rounded_box(Color8(72, 131, 146), 2), Rect2(-10, -3.5, 16, 7))
				c.draw_line(Vector2(-8, -1.5), Vector2(4, -1.5), Color8(163, 205, 211), 2, true)
				c.draw_line(Vector2(8, 0), Vector2(13, 0), Color8(151, 108, 72), 3, true)
				c.draw_circle(Vector2(16, 0), 2.0, STREET_METAL, true, -1, true)
			StreetProp.PLANTER:
				c.draw_style_box(_rounded_box(Color8(161, 130, 105), 2), Rect2(-8, -3, 16, 6))
				c.draw_circle(Vector2(-4, 0), 2.6, Color8(63, 124, 88), true, -1.0, true)
				c.draw_circle(Vector2(1, -0.5), 2.8, Color8(85, 168, 99), true, -1.0, true)
				c.draw_circle(Vector2(5, 0), 1.7, Color8(239, 191, 131), true, -1.0, true)
			StreetProp.SIGN:
				c.draw_line(Vector2(-3, 0), Vector2(1, 0), STREET_METAL, 2, true)
				c.draw_rect(Rect2(-1, -2.5, 5, 5), Color8(109, 146, 192))
				c.draw_circle(Vector2(1.5, 0), 1.2, STREET_PAINT, true, -1, true)
	c.draw_set_transform(Vector2.ZERO)
	for s in _street_signals:
		var p := Vector2(s.x, s.y)
		# Il corpo resta statico: solo la luce passa nel layer animato.
		c.draw_circle(p + Vector2(1, 2), 4.2, SOFT_SHADOW, true, -1, true)
		c.draw_circle(p, 4.0, STREET_METAL, true, -1, true)


# Fiume v2 (sola v0.8.0): acqua con banda profonda e sponde "masticate"
# deterministiche dal seme (cosmetico): dentelli d'acqua che mordono la
# terra su entrambi i bordi, stabili per seme. Palette flat moderno (guida
# §1: acqua #3E7CA0, profondo #2E6386, sponda sul cordolo #A9A496).
func _draw_river(c: CanvasItem) -> void:
	var river := _tile_rect(_layout.get("river"))
	var water: Color = MapData.COL["water"]
	var deep: Color = MapData.COL["water_deep"]
	c.draw_rect(Rect2(river.position - Vector2(0, 7), river.size + Vector2(0, 14)), MapData.COL["curb"])
	c.draw_rect(river, water)
	c.draw_rect(Rect2(river.position.x, river.position.y + river.size.y * 0.35,
			river.size.x, river.size.y * 0.30), deep)
	c.draw_rect(Rect2(river.position.x, river.position.y + 3, river.size.x, 6), Color(SOFT_SHADOW, 0.22))
	c.draw_rect(Rect2(river.position.x, river.end.y - 7, river.size.x, 2),
		Color(MapData.COL["water_shine"], 0.32))
	var rng := RandomNumberGenerator.new()
	rng.seed = 90000 + int(game.seed)
	var step := 8.0
	var x := 0.0
	while x < river.size.x:
		var up := rng.randf_range(0.0, 5.0)
		var down := rng.randf_range(0.0, 5.0)
		if up > 0.0:
			c.draw_rect(Rect2(river.position.x + x, river.position.y - up, step, up), water)
		if down > 0.0:
			c.draw_rect(Rect2(river.position.x + x, river.end.y, step, down), water)
		x += step


# I blocchi decorativi hanno una zona stabile; il seme cambia solo i
# dettagli e non sposta attività, strade o bersagli cliccabili.
# World v5 (fase UI pre-release): il layout porta "block_zones" esplicite
# (parallelo a "blocks") e il tessuto si disegna con il renderer compatto
# _block_v5 — centro/verde/residenziale/industria distinguibili su tessuto
# denso. v1-v4 restano sul percorso storico invariato (stessa scelta stabile
# di zona e stesse routine di disegno, byte per byte).
func _draw_urban_blocks(c: CanvasItem) -> void:
	var rng := RandomNumberGenerator.new()
	var blocks: Array = _layout.get("blocks", [])
	var zones: Array = _layout.get("block_zones", []) if _layout_wv >= 5 else []
	for i in range(blocks.size()):
		var block: Rect2 = blocks[i]
		var lot := _tile_rect(block)
		rng.seed = 70000 + int(game.seed) + int(block.position.x) * 157 + int(block.position.y) * 997
		c.draw_rect(lot, MapData.COL["ground"].darkened(0.04))
		if _layout_wv >= 5:
			_block_v5(c, lot, urban_block_zone(zones, i), rng)
			continue
		# World v3 (issue #62): zone con le proprie soglie (i blocchi v2
		# traslati restano coerenti con block_zone_v2 in coordinate locali).
		var zone := MapData.block_zone_v3(block) if _layout_wv >= 3 else MapData.block_zone_v2(block)
		if _layout_wv >= 4:
			zone = ["residential", "commercial", "industrial", "plaza"][rng.randi_range(0, 3)]
		match zone:
			"residential":
				_block_residential(c, lot, rng)
			"commercial":
				_block_commercial(c, lot, rng)
			"industrial":
				_block_industrial(c, lot, rng)
			_:
				_block_plaza(c, lot, rng)


# Zona di tessuto del blocco i-esimo di un layout v5: "block_zones" è
# parallelo a "blocks" (invariante del validatore v5). Difensivamente un
# indice fuori scala o un nome ignoto ricade su "plaza": il renderer non
# crasha su layout malformati. Funzione pura e statica: i test la consumano
# sul layout reale senza istanziare la scena.
static func urban_block_zone(zones: Array, index: int) -> String:
	if index < 0 or index >= zones.size():
		return "plaza"
	var zone := String(zones[index])
	return zone if zone in ["residential", "commercial", "industrial", "green"] else "plaza"


# --- Tessuto v5 compatto (fase UI) -------------------------------------------
# I blocchi v5 sono piccoli (4-14 tile di lato) e fitti: le routine storiche,
# calate su blocchi grandi, non bastano. Qui la stessa lingua visiva —
# atlante tessuto, palette urbana, alberi premium, vista rigorosamente
# dall'alto — dimensionata sulla misura del blocco: piastra di zona, 1-4
# strutture e dettagli, sempre DENTRO il lotto, così i passaggi di 1 tile
# fra blocchi restano erba e strade/concessioni/pad restano leggibili.
# Determinismo: il rng del blocco (seme stabile per posizione) varia solo i
# dettagli; il disegno vive nel layer _static, ridisegnato solo al rebuild
# del layout (nessun lavoro ripetuto a ogni frame).
func _block_v5(c: CanvasItem, lot: Rect2, zone: String, rng: RandomNumberGenerator) -> void:
	match zone:
		"residential":
			_block_v5_residential(c, lot, rng)
		"commercial":
			_block_v5_commercial(c, lot, rng)
		"industrial":
			_block_v5_industrial(c, lot, rng)
		_:
			_block_v5_green(c, lot, rng)


# Residenziale: cortili alternati con case dell'atlante tessuto (frame 0-2)
# e alberi; il fondo verde caldo distingue il quartiere dal centro grigio.
func _block_v5_residential(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var cols := clampi(int(lot.size.x / 40.0), 1, 4)
	var rows := clampi(int(lot.size.y / 40.0), 1, 3)
	var cell := lot.size / Vector2(cols, rows)
	c.draw_rect(lot, Color8(99, 128, 80))
	for ry in range(rows):
		for rx in range(cols):
			var yard := Rect2(lot.position + Vector2(rx, ry) * cell, cell).grow(-2.0)
			if yard.size.x < 10.0 or yard.size.y < 10.0:
				continue
			c.draw_rect(yard, Color8(111, 145, 89) if (rx + ry) % 2 == 0 else Color8(103, 137, 84))
			var side := minf(30.0, minf(yard.size.x, yard.size.y) - 4.0)
			var house := Rect2(yard.position + (yard.size - Vector2.ONE * side) * 0.5,
					Vector2.ONE * side)
			_draw_urban_tile(c, house.get_center(), side, rng.randi_range(0, 2))
			if rng.randf() < 0.45:
				_draw_tree(c, yard.position + Vector2(yard.size.x - 11.0, 3.0), 0.85,
						rng.randi_range(0, 1))


# Centro/commerciale: pavement chiaro, insegne dell'atlante (frame 3-5) e
# marciapiede con cordolo: la zona più "costruita" e chiara del tessuto.
func _block_v5_commercial(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var cols := clampi(int(lot.size.x / 48.0), 1, 4)
	var band := minf(16.0, lot.size.y * 0.3)
	var cell_w := lot.size.x / float(cols)
	c.draw_rect(lot, Color8(150, 146, 136))
	c.draw_rect(Rect2(lot.position.x, lot.end.y - band, lot.size.x, band),
			Color8(201, 196, 182))
	c.draw_rect(Rect2(lot.position.x, lot.end.y - band, lot.size.x, 2.0), Color8(169, 164, 150))
	for i in range(cols):
		var side := minf(34.0, minf(cell_w - 6.0, lot.size.y - band - 6.0))
		if side < 10.0:
			continue
		var center := Vector2(lot.position.x + (i + 0.5) * cell_w,
				lot.position.y + (lot.size.y - band) * 0.5)
		_draw_urban_tile(c, center, side, rng.randi_range(3, 5))
		if i + 1 < cols:
			var seam := lot.position.x + (i + 1) * cell_w
			c.draw_line(Vector2(seam, lot.position.y + 2.0), Vector2(seam, lot.end.y - band),
					Color8(150, 146, 136).darkened(0.15))


# Industria: capannoni dell'atlante (frame 6-8) su lastra grigia con bordo
# e corsia di carico asfaltata (auto parcheggiate a caso): il tono scuro
# freddo distingue l'industria lungo il fiume.
func _block_v5_industrial(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var cols := clampi(int(lot.size.x / 56.0), 1, 3)
	var lane := minf(12.0, lot.size.y * 0.25)
	var cell_w := lot.size.x / float(cols)
	c.draw_rect(lot, Color8(94, 101, 108))
	c.draw_rect(lot, Color8(120, 126, 132), false, 2.0)
	c.draw_rect(Rect2(lot.position.x, lot.end.y - lane, lot.size.x, lane), MapData.COL["road"])
	for i in range(cols):
		var side := minf(38.0, minf(cell_w - 8.0, lot.size.y - lane - 8.0))
		if side < 10.0:
			continue
		var center := Vector2(lot.position.x + (i + 0.5) * cell_w,
				lot.position.y + (lot.size.y - lane) * 0.5)
		_draw_urban_tile(c, center, side, rng.randi_range(6, 8))
		if rng.randf() < 0.5:
			_draw_car(c, Vector2(lot.position.x + (i + 0.5) * cell_w - 4.0,
					lot.end.y - lane + 1.0), Color8(160, 166, 160))


# Verde: parco tascabile — piastra erbosa con siepe chiara, sentiero,
# alberi sparsi e stagno sui blocchi grandi: deve distinguersi dall'erba
# circostante anche da lontano (zoom di fit).
func _block_v5_green(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	c.draw_style_box(_rounded_box(Color8(111, 145, 89), 6, Color8(133, 167, 110), 2),
			lot.grow(-2.0))
	var inner := lot.grow(-8.0)
	if inner.size.x > 20.0 and inner.size.y > 20.0:
		c.draw_rect(Rect2(lot.position.x + 4.0, lot.get_center().y - 3.0,
				lot.size.x - 8.0, 6.0), Color8(201, 196, 182))
	var span_x := maxf(inner.size.x - 14.0, 1.0)
	var span_y := maxf(inner.size.y - 14.0, 1.0)
	var trees := clampi(int(lot.get_area() / 2200.0), 2, 6)
	for i in range(trees):
		var p := inner.position + Vector2(rng.randf_range(0.0, span_x), rng.randf_range(0.0, span_y))
		_draw_tree(c, p, rng.randf_range(0.9, 1.2), rng.randi_range(0, 2))
	if lot.size.x >= 112.0 and lot.size.y >= 96.0:
		var pond := Rect2(lot.get_center() - Vector2(14, 9), Vector2(28, 18))
		c.draw_style_box(_rounded_box(MapData.COL["water"], 8), pond)
		c.draw_line(pond.position + Vector2(4, 5), pond.end - Vector2(6, 5),
				MapData.COL["water_shine"], 2, true)


func _block_residential(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var inner := lot.grow(-8.0)
	var cols := maxi(2, floori(inner.size.x / 59.0))
	var rows := maxi(1, floori(inner.size.y / 74.0))
	var cell := inner.size / Vector2(cols, rows)
	c.draw_rect(inner, Color8(99, 128, 80))
	for ry in range(rows):
		var y := inner.position.y + (ry + 1) * cell.y - 5.0
		c.draw_rect(Rect2(inner.position.x, y, inner.size.x, 3.0), Color8(166, 161, 148))
		for rx in range(cols):
			var yard := Rect2(inner.position + Vector2(rx, ry) * cell, cell).grow(-3.0)
			c.draw_rect(yard, Color8(111, 145, 89) if (rx + ry) % 2 == 0 else Color8(103, 137, 84))
			c.draw_rect(yard, Color8(133, 167, 110), false, 1.0)
			var house := yard.position + Vector2(yard.size.x * 0.46, minf(yard.size.y * 47.0 / 100.0, 42.0))
			c.draw_line(house, Vector2(house.x, y), Color8(186, 181, 167), 4.0)
			var side := minf(59.0, yard.size.x * 0.92)
			if _layout_wv >= 4:
				side = minf(side, (house.y - yard.position.y) * 2.0)
			_draw_urban_tile(c, house, side, rng.randi_range(0, 2))
			_draw_tree(c, yard.position + Vector2(yard.size.x - 16.0, 8.0), 1.05)


func _block_commercial(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var inner := lot.grow(-7.0)
	var cols := maxi(2, floori(inner.size.x / 62.0))
	var rows := 2 if inner.size.y >= 176.0 else 1
	var cell := inner.size / Vector2(cols, rows)
	c.draw_rect(inner, Color8(150, 146, 136))
	for row in range(rows):
		var top := inner.position.y + row * cell.y
		var walk_y := top + cell.y - 28.0
		c.draw_rect(Rect2(inner.position.x, walk_y, inner.size.x, 22.0), Color8(201, 196, 182))
		c.draw_rect(Rect2(inner.position.x, walk_y + 20.0, inner.size.x, 2.0), Color8(169, 164, 150))
		for col in range(cols):
			var x := inner.position.x + (col + 0.5) * cell.x
			var side := minf(82.0, minf(cell.x * 1.04, cell.y - 30.0))
			var center := Vector2(x, walk_y - side * 0.30)
			_draw_urban_tile(c, center, side, rng.randi_range(3, 5))
			if (col + row) % 2 == 0:
				_draw_tree(c, Vector2(x + cell.x * 0.26, walk_y + 4.0), 1.05)
			if col + 1 < cols:
				c.draw_line(Vector2(x + cell.x * 0.5, walk_y),
						Vector2(x + cell.x * 0.5, walk_y + 20.0), Color8(150, 146, 136).darkened(0.15))


func _block_industrial(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var inner := lot.grow(-8.0)
	var cols := maxi(1, floori(inner.size.x / 106.0))
	var rows := 2 if inner.size.y >= 210.0 else 1
	var cell := inner.size / Vector2(cols, rows)
	c.draw_rect(inner, Color8(94, 101, 108))
	c.draw_rect(inner, Color8(120, 126, 132), false, 2.0)
	for ry in range(rows):
		for rx in range(cols):
			var bay := Rect2(inner.position + Vector2(rx, ry) * cell, cell).grow(-5.0)
			var lane_y := bay.end.y - 19.0
			c.draw_rect(Rect2(bay.position.x, lane_y, bay.size.x, 17.0), MapData.COL["road"])
			var side := minf(110.0, minf(bay.size.x, bay.size.y - 22.0))
			_draw_urban_tile(c, Vector2(bay.get_center().x, lane_y - side * 0.40), side, rng.randi_range(6, 8))
			for stall in range(2):
				var x := bay.position.x + bay.size.x * float(stall + 1) / 3.0
				c.draw_rect(Rect2(x - 8.0, lane_y, 16.0, 14.0), Color8(186, 181, 167), false, 1.0)
				if rng.randf() < 0.58:
					_draw_car(c, Vector2(x - 4.0, lane_y + 1.0), Color8(160, 166, 160))


func _draw_urban_tile(c: CanvasItem, center: Vector2, side: float, frame: int) -> void:
	@warning_ignore("integer_division")
	var source := Vector2(frame % 3, frame / 3) * URBAN_CELL
	var size := Vector2(side, side).floor()
	c.draw_texture_rect_region(URBAN_ATLAS, Rect2((center - size * 0.5).floor(), size),
			Rect2(source, URBAN_CELL))


func _block_plaza(c: CanvasItem, lot: Rect2, rng: RandomNumberGenerator) -> void:
	var center := lot.get_center()
	var border := lot.grow(-8.0)
	c.draw_rect(border, MapData.COL["ground"])
	# Percorso perimetrale e viale centrale: una piazza, non un rettangolo vuoto.
	c.draw_rect(border.grow(-12.0), Color8(201, 196, 182), false, 5.0)
	c.draw_rect(Rect2(center.x - 4.0, border.position.y, 8.0, border.size.y), Color8(186, 181, 167))
	c.draw_rect(Rect2(border.position.x, center.y - 4.0, border.size.x, 8.0), Color8(186, 181, 167))
	c.draw_rect(Rect2(center - Vector2(18, 14), Vector2(36, 28)), Color8(201, 196, 182))
	c.draw_rect(Rect2(center - Vector2(12, 8), Vector2(24, 16)), MapData.COL["water"])
	c.draw_rect(Rect2(center - Vector2(6, 3), Vector2(12, 2)), MapData.COL["water_shine"])
	for row in [0.26, 0.70]:
		for i in range(1, maxi(3, floori(border.size.x / 54.0))):
			var columns := maxi(3, floori(border.size.x / 54.0))
			if absf(float(i) / columns - 0.5) < 0.14:
				continue
			var p := border.position + Vector2(border.size.x * float(i) / columns, border.size.y * float(row))
			_draw_tree(c, p - Vector2(7, 7), rng.randf_range(1.6, 2.3), rng.randi_range(0, 2))


# Albero premium (issue #61): cella 32×32 del foglio alberi_premium.png,
# disegnata a 15×15·s con ombra morbida già cotta nel foglio. Le vecchie
# varianti procedurali vengono rimappate (TREE_VARIANT_MAP): 0 tondo→0,
# 1 cipresso→2 (conifera), 2 latifoglia a lobi→1. Il footprint a terra
# (~−1.1..11.6 px per s=1) coincide con l'albero procedurale storico.
func _draw_tree(c: CanvasItem, p: Vector2, scale := 1.0, variant := 0) -> void:
	var s := maxf(scale, 0.2)
	var cell: int = TREE_VARIANT_MAP[clampi(variant, 0, 3)]
	var source := Rect2(Vector2(cell * TREE_CELL_SIZE.x, 0), TREE_CELL_SIZE)
	c.draw_texture_rect_region(TREE_SHEET,
			Rect2(p + Vector2(-2.5, -2.0) * s, TREE_DRAW_SIZE * s), source)


static func _park_center(lot: Rect2) -> Vector2:
	return lot.get_center() + Vector2(0, lot.size.y * 0.12)


func _draw_park(c: CanvasItem, lot: Rect2) -> void:
	var garden := lot.grow(-6.0)
	var center := _park_center(lot)
	var rng := RandomNumberGenerator.new()
	rng.seed = _layout_seed ^ 0x4694CE
	c.draw_style_box(_rounded_box(Color8(111, 145, 89), 10, Color8(133, 167, 110), 2),
			garden)
	c.draw_style_box(_rounded_box(Color8(126, 156, 102), 14, Color8(145, 172, 117), 1),
		Rect2(center - Vector2(35, 29), Vector2(70, 58)))
	var pond := Rect2(center - Vector2(19, 13), Vector2(38, 26))
	c.draw_style_box(_rounded_box(Color8(157, 176, 127), 15), pond.grow(6.0))
	c.draw_style_box(_rounded_box(MapData.COL["water_deep"], 13), pond)
	c.draw_style_box(_rounded_box(MapData.COL["water"], 10), pond.grow(-3.0))
	c.draw_line(center + Vector2(-10, -5), center + Vector2(6, -5), MapData.COL["water_shine"], 2, true)
	c.draw_line(center + Vector2(3, 4), center + Vector2(12, 4), MapData.COL["water_shine"], 1.4, true)
	for side in [-1, 1]:
		for i in range(4):
			var p := center + Vector2(float(side) * rng.randf_range(28, 33), -30 + i * 18)
			# Issue #61: nel parco usano la cella «fiorita» del foglio premium.
			_draw_tree(c, p - Vector2(4, 4), rng.randf_range(0.9, 1.24), 3)
	for side in [-1, 1]:
		var bed := center + Vector2(10 * side, 22)
		c.draw_circle(bed, 5.0, Color8(63, 124, 88), true, -1, true)
		c.draw_circle(bed + Vector2(-1, -1), 2.5, Color8(216, 158, 84), true, -1, true)


func _draw_roof_details(c: CanvasItem, body: Rect2, id: StringName) -> void:
	# Un solo accento, dentro il corpo dell'atlas: non copre il profilo.
	var rng := RandomNumberGenerator.new()
	rng.seed = _layout_seed ^ hash(id) ^ 0x4629D1
	var p := body.get_center() + Vector2(rng.randf_range(-10, 4), rng.randf_range(-13, -7))
	match rng.randi_range(0, 3):
		0: # pannello fotovoltaico
			c.draw_style_box(_rounded_box(Color8(54, 80, 107), 2, Color8(120, 157, 182), 1),
					Rect2(p + Vector2(-7, -4), Vector2(16, 8)))
			c.draw_line(p + Vector2(0, -3), p + Vector2(0, 3), Color8(120, 157, 182), 1)
		1: # antenna
			c.draw_circle(p + Vector2(1, 2), 3.6, SOFT_SHADOW, true, -1, true)
			c.draw_line(p + Vector2(-4, 3), p + Vector2(4, -4), Color8(66, 77, 94), 2, true)
			c.draw_line(p + Vector2(-3, -4), p + Vector2(5, 2), Color8(214, 225, 233), 2, true)
		2: # condizionatore
			c.draw_style_box(_rounded_box(Color8(187, 198, 208), 2), Rect2(p + Vector2(-5, -4), Vector2(11, 8)))
			c.draw_circle(p, 2.5, Color8(94, 115, 133), true, -1, true)
		_: # lucernario
			c.draw_style_box(_rounded_box(Color8(111, 154, 174), 2, Color8(190, 219, 224), 1),
					Rect2(p + Vector2(-6, -3), Vector2(14, 7)))
			c.draw_line(p + Vector2(-4, -1), p + Vector2(3, -1), Color8(208, 229, 232), 1, true)

# Auto decorativa flat: corpo arrotondato con ombra morbida e due fasce
# (fronte/retro) più scure, niente pixel grid.
func _draw_car(c: CanvasItem, p: Vector2, col: Color) -> void:
	var sh: Color = MapData.COL["shadow"]
	c.draw_style_box(_rounded_box(Color(sh.r, sh.g, sh.b, 0.22), 2.0),
			Rect2(p + Vector2(1.5, 2.0), Vector2(8.0, 12.0)))
	c.draw_style_box(_rounded_box(col, 2.0), Rect2(p, Vector2(8.0, 12.0)))
	c.draw_rect(Rect2(p + Vector2(1.4, 2.2), Vector2(5.2, 2.6)), col.darkened(0.35))
	c.draw_rect(Rect2(p + Vector2(1.4, 7.2), Vector2(5.2, 2.6)), col.darkened(0.20))


# Quartiere: lotto + edificio. v1 = corpo storico invariato (lotto scuro,
# edificio con griglia di finestre calmata v0.7.0). v2 = stessa struttura
# base più ombra proiettata e dettagli di facciata per id (v0.8.0).
func _draw_district(c: CanvasItem, d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var col: Color = d["color"]
	var id := String(d["id"])
	var visual: Dictionary = _district_visuals.get(id, {})
	if _layout_wv >= 4:
		var rear: Rect2 = visual["rear"]
		c.draw_rect(lot, MapData.COL["ground"].darkened(0.13))
		c.draw_rect(rear, col.darkened(0.59))
		c.draw_rect(lot.grow(-1), col.darkened(0.12), false, 2)
	if id == "park":
		if _layout_wv >= 4:
			var park: Rect2 = visual["body"]
			var scale := park.size.x / 104.0
			c.draw_set_transform(park.get_center(), 0.0, Vector2.ONE * scale)
			_draw_park(c, Rect2(-52, -64.48, 104, 104))
			c.draw_set_transform(Vector2.ZERO)
		else:
			_draw_park(c, lot)
		return
	var bld := lot.grow(-10.0)
	if _layout_wv >= 2:
		bld = compact_footprint(lot, id)
		if _layout_wv >= 4:
			bld = visual["body"]
		var neighborhood := NEIGHBORHOOD_FRAMES.has(id) or SOUTH_NEIGHBORHOOD_FRAMES.has(id) \
				or V3_NEIGHBORHOOD_FRAMES.has(id)
		var frame := int(NEIGHBORHOOD_FRAMES.get(id, SOUTH_NEIGHBORHOOD_FRAMES.get(id,
				V3_NEIGHBORHOOD_FRAMES.get(id, -1)))) if neighborhood \
				else int(BUILDING_FRAMES.get(id, SOUTH_BUILDING_FRAMES.get(id,
				V3_BUILDING_FRAMES.get(id, -1))))
		if frame >= 0:
			var front: Rect2 = _front_pads[id]
			_draw_site_yard(c, bld, front.get_center())
			var shade := building_shadow(bld)
			c.draw_style_box(_rounded_box(Color(SOFT_SHADOW, 0.19), 9, Color.TRANSPARENT,
				0, 7, Color(SOFT_SHADOW, 0.25)), shade)
			c.draw_line(shade.position + Vector2(3, shade.size.y - 4),
				shade.end - Vector2(3, 4), Color(SOFT_SHADOW, 0.30), 5, true)
			var atlas := NEIGHBORHOOD_ATLAS if neighborhood else BUILDING_ATLAS
			var tint := v3_building_tint(id) if V3_NEIGHBORHOOD_FRAMES.has(id) \
					or V3_BUILDING_FRAMES.has(id) else Color.WHITE
			_draw_building_frame(c, _fit_building(bld), frame, tint, atlas)
			if id != "stadium" and id != "swimming_pool" and id != "sports_center" \
					and (_layout_wv < 4 or bld.size.x >= 40.0):
				_draw_roof_details(c, bld, id)
			return
	c.draw_rect(lot, col.darkened(0.62))
	c.draw_rect(lot, col.darkened(0.30), false, 2.0)
	if _layout_wv >= 2:
		# Ombra proiettata morbida (blu-notte, offset 4 px in basso a destra).
		var sh_d: Color = MapData.COL["shadow"]
		c.draw_rect(Rect2(bld.position + Vector2(4.0, 4.0), bld.size), Color(sh_d.r, sh_d.g, sh_d.b, 0.24))
	c.draw_rect(bld, col.darkened(0.18))
	c.draw_rect(Rect2(bld.position.x, bld.end.y - 9, bld.size.x, 9), col.darkened(0.38))
	c.draw_rect(bld, col.darkened(0.55), false, 2.0)
	# Finestre (punti spenti/accesi deterministici). v0.7.0 (audit P2-3):
	# pattern calmato — contrasto più tenue su accese/spente e periodo più
	# largo (12 → 14 px) così la texture non scintilla e non compete con le
	# etichette; hash immutato e i bordi lotto/edificio restano i separatori
	# principali.
	var step := 14.0
	var idx := 0
	var y := bld.position.y + 8.0
	while y < bld.end.y - 8.0:
		var x := bld.position.x + 8.0
		while x < bld.end.x - 8.0:
			idx += 1
			var lit := (idx * 7 + int(d["id"].hash())) % 5 != 0
			var wc := col.lightened(0.15) if lit else col.darkened(0.32)
			c.draw_rect(Rect2(x, y, 4.0, 4.0), wc)
			x += step
		y += step
	if _layout_wv < 4 or bld.size.x >= 40.0:
		_draw_roof_details(c, bld, id)


# Coordinate in pixel mondo: area quasi quadrata, su pochi tile. I lotti
# larghi non stirano più gli edifici; solo le strutture maggiori crescono.
static func compact_footprint(lot: Rect2, id: String) -> Rect2:
	var side := 84.0
	match id:
		"gym", "hq_centro":
			side = 72.0
		"station", "stadium", "mall", "factory", "hq_periferia":
			side = 94.0
	side = floorf(minf(minf(side, sqrt(lot.get_area() * 0.30)), minf(lot.size.x * 0.53, lot.size.y * 0.66)))
	var size := Vector2(side, side)
	var center := lot.get_center() + Vector2(0, lot.size.y * 0.12)
	return Rect2((center - size / 2.0).floor(), size)


# Riserva l'intera fascia dei pad sul fronte, non solo il pad centrale.
# Tutti gli elementi del retro condividono la stessa geometria in pixel.
static func district_visual_v4(lot: Rect2, pad: Rect2, pads: Array, id: String) -> Dictionary:
	var face := _road_face(lot, pad)
	var rear := _lot_rear(lot, face, pad.size.dot(face.abs()))
	var label_band := rear
	if face.x != 0.0 and not pads.is_empty():
		# Sui fronti verticali sfrutta la fascia libera sopra/sotto gli slot:
		# può essere molto più larga del retro, soprattutto sui lotti da 5 tile.
		var first: Rect2 = pads.front()
		var last: Rect2 = pads.back()
		if first.position.y - lot.position.y >= 28.0:
			label_band = Rect2(lot.position, Vector2(lot.size.x, first.position.y - lot.position.y))
		elif lot.end.y - last.end.y >= 28.0:
			label_band = Rect2(lot.position.x, last.end.y, lot.size.x, lot.end.y - last.end.y)
	var label := Rect2(label_band.position + Vector2(3, 3),
			Vector2(label_band.size.x - 6, minf(40.0, label_band.size.y - 6.0)))
	var buildable := rear.grow(-7)
	# Il corpo può salire sotto l'insegna nei lotti bassi, ma non sotto i pad.
	var max_side := 94.0 if id in ["park", "stadium", "station", "mall", "factory"] else 84.0
	var side := floorf(minf(max_side, minf(buildable.size.x, buildable.size.y)))
	var center := buildable.get_center()
	center.y = minf(center.y + 10.0, buildable.end.y - side / 2.0)
	var body := Rect2((center - Vector2.ONE * side / 2.0).floor(), Vector2.ONE * side)
	return {"face": face, "rear": rear, "body": body, "label": label}


static func _lot_rear(lot: Rect2, face: Vector2, depth: float) -> Rect2:
	var rear := lot
	if face.x != 0.0:
		rear.size.x -= depth
		if face == Vector2.LEFT:
			rear.position.x += depth
	else:
		rear.size.y -= depth
		if face == Vector2.UP:
			rear.position.y += depth
	return rear


static func _fit_building(bounds: Rect2, max_width: float = 160.0) -> Rect2:
	var scale := minf(minf(bounds.size.x, max_width) / BUILDING_CELL.x, bounds.size.y / BUILDING_CELL.y)
	var size := (BUILDING_CELL * scale).floor()
	return Rect2((bounds.get_center() - size / 2.0).floor(), size)


func _draw_building_frame(c: CanvasItem, bounds: Rect2, frame: int, tint := Color.WHITE, atlas: Texture2D = BUILDING_ATLAS) -> void:
	@warning_ignore("integer_division")
	var source := Vector2(frame % 4, frame / 4) * BUILDING_CELL
	c.draw_texture_rect_region(atlas, bounds, Rect2(source, BUILDING_CELL), tint)


func _draw_site_yard(c: CanvasItem, body: Rect2, access: Vector2) -> void:
	var center := body.get_center().floor()
	var half := floorf(body.size.x * 0.43)
	var walk: Color = MapData.COL["sidewalk"]
	var curb: Color = MapData.COL["curb"]
	var bend := Vector2(center.x, access.y)
	# Vialetto d'accesso: cordolo tenue + camminamento chiaro, estremità tonde.
	c.draw_line(center, bend, curb, 9.0, true)
	c.draw_line(bend, access, curb, 9.0, true)
	c.draw_line(center, bend, walk, 7.0, true)
	c.draw_line(bend, access, walk, 7.0, true)
	var yard := Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)
	var sh: Color = MapData.COL["shadow"]
	c.draw_style_box(_rounded_box(MapData.COL["ground"], 6.0, MapData.COL["ground_light"], 1,
			4, Color(sh.r, sh.g, sh.b, 0.25)), yard)
	_draw_tree(c, yard.position + Vector2(3, 3))
	_draw_tree(c, yard.end - Vector2(12, 12))


# Direzioni verso la strada che serve il lotto (dove cade il pad): i
# dettagli "rivolti alla strada" (pensiline, ingressi) si orientano così
# su qualsiasi layout.
static func _road_face(lot: Rect2, pad: Rect2) -> Vector2:
	var delta := pad.get_center() - lot.get_center()
	if absf(delta.x) > absf(delta.y):
		return Vector2.RIGHT if delta.x > 0.0 else Vector2.LEFT
	return Vector2.DOWN if delta.y > 0.0 else Vector2.UP


# Strade (flat moderno): asfalto tiled, marciapiedi sui lati lunghi esterni
# con cordolo, corsia centrale tratteggiata (triglia evoluta). I ponti
# (layout["bridges"]) ricevono la ringhiera ai bordi.
func _draw_road(c: CanvasItem, r: Rect2) -> void:
	var rect := _tile_rect(r)
	var horizontal := rect.size.x > rect.size.y
	var asp := _tile(1)
	if asp != null:
		c.draw_texture_rect(asp, rect, true)
	else:
		c.draw_rect(rect, MapData.COL["road"])
	if _layout_wv < 4 and _is_bridge(r):
		_draw_bridge_rails(c, rect)
	else:
		if horizontal:
			c.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 4.0),
					MapData.COL["sidewalk_light"])
			c.draw_rect(Rect2(rect.position.x, rect.end.y - 4.0, rect.size.x, 4.0),
					MapData.COL["sidewalk"])
			c.draw_rect(Rect2(rect.position.x, rect.end.y - 1.0, rect.size.x, 1.0),
					MapData.COL["curb"])
		else:
			c.draw_rect(Rect2(rect.position.x, rect.position.y, 4.0, rect.size.y),
					MapData.COL["sidewalk_light"])
			c.draw_rect(Rect2(rect.end.x - 4.0, rect.position.y, 4.0, rect.size.y),
					MapData.COL["sidewalk"])
			c.draw_rect(Rect2(rect.end.x - 1.0, rect.position.y, 1.0, rect.size.y),
					MapData.COL["curb"])
		_draw_sidewalk_seams(c, rect, horizontal)
		if _layout_wv >= 4 and _is_bridge(r):
			var span := bridge_span(_layout, r)
			if span.has_area():
				_draw_bridge_rails(c, _tile_rect(span))
	if horizontal:
		var y := rect.position.y + rect.size.y / 2.0
		var x := rect.position.x + 6.0
		while x < rect.end.x - 12.0:
			c.draw_rect(Rect2(x, y - 1.0, 12.0, 2.0), MapData.COL["road_line"])
			x += 26.0
	else:
		var x2 := rect.position.x + rect.size.x / 2.0
		var y2 := rect.position.y + 6.0
		while y2 < rect.end.y - 12.0:
			c.draw_rect(Rect2(x2 - 1.0, y2, 2.0, 12.0), MapData.COL["road_line"])
			y2 += 26.0


func _draw_sidewalk_seams(c: CanvasItem, r: Rect2, horizontal: bool) -> void:
	var seam := Color(MapData.COL["curb"], 0.40)
	var length := r.size.x if horizontal else r.size.y
	var along := Vector2.RIGHT if horizontal else Vector2.DOWN
	var across := Vector2.DOWN if horizontal else Vector2.RIGHT
	var width := r.size.y if horizontal else r.size.x
	var i := 12.0
	while i < length - 10:
		var p := r.position + along * i
		c.draw_line(p, p + across * 3, seam, 1)
		c.draw_line(p + across * (width - 4), p + across * (width - 1), seam, 1)
		i += 24.0


# Un strada del layout è un ponte? (confronto esatto coi rettangoli bridges)
func _is_bridge(road: Rect2) -> bool:
	for b in _layout.get("bridges", []):
		if typeof(b) != TYPE_RECT2:
			continue
		var br: Rect2 = b
		if is_equal_approx(br.position.x, road.position.x) \
				and is_equal_approx(br.position.y, road.position.y) \
				and is_equal_approx(br.size.x, road.size.x) \
				and is_equal_approx(br.size.y, road.size.y):
			return true
	return false


# Nel v4 "bridges" contiene gli assi, non il loro impalcato.
static func bridge_span(layout: Dictionary, axis: Rect2) -> Rect2:
	if not layout.get("bridges", []).has(axis):
		return Rect2()
	return axis.intersection(layout.get("river", Rect2())) \
			if int(layout.get("world_version", 1)) >= 4 else axis


# Guard-rail dei ponti (flat moderno): ringhiere chiare ai bordi della sede
# stradale con montanti tonali, ombra morbida a sud-est per la profondità.
func _draw_bridge_rails(c: CanvasItem, rect: Rect2) -> void:
	var rail: Color = MapData.COL["sidewalk_light"]
	var post: Color = MapData.COL["curb"]
	var sh: Color = MapData.COL["shadow"]
	var trim_shadow := 1.0 if _layout_wv >= 4 else 0.0
	c.draw_rect(Rect2(rect.end.x + 1.5, rect.position.y + 1.5, 2.0, rect.size.y - 1.5 * trim_shadow),
			Color(sh.r, sh.g, sh.b, 0.20))
	c.draw_rect(Rect2(rect.end.x + 3.5, rect.position.y + 2, 5, rect.size.y - 2.0 * trim_shadow),
		Color(sh, 0.13))
	c.draw_rect(Rect2(rect.position.x, rect.position.y, 3.0, rect.size.y), rail)
	c.draw_rect(Rect2(rect.end.x - 3.0, rect.position.y, 3.0, rect.size.y), rail)
	var y := rect.position.y + 6.0
	while y < rect.end.y - 6.0:
		c.draw_rect(Rect2(rect.position.x, y, 3.0, 3.0), post)
		c.draw_rect(Rect2(rect.end.x - 3.0, y, 3.0, 3.0), post)
		y += 24.0


# --- Drawing: layer dinamico (eventi/animazioni) -----------------------------

# Tutto ciò che cambia a ogni frame o a ogni evento economico: riflessi
# dell'acqua, pad + distributori, cittadini, etichette dei quartieri,
# avvisi e hover.
func _draw_fx_content(c: CanvasItem) -> void:
	var view := camera_world_view().grow(24.0)
	if _layout_wv >= 2:
		_draw_water_shimmer(c, view)
	# Atmosfera sopra al fondo ma sotto le luci, gli overlay e le etichette.
	_draw_time_tint(c)
	_draw_cloud_shadows(c)
	if _event_fx != 0:
		_draw_event_atmosphere(c, view)
	if _rain_enabled:
		c.draw_rect(view.intersection(Rect2(0, 0, _layout_world_w(), _layout_world_h())),
				Color("#6d8ca7", 0.08))
		_draw_wet_streets(c, view)
	_draw_street_motion(c, view)
	_draw_city_lights(c, view)
	if close_detail(camera.zoom.x):
		_draw_park_flights(c, view)
	if not _data_overlay.is_empty():
		for d in _layout.get("districts", []):
			var id := String(d["id"])
			if _overlay_values.has(id):
				_draw_data_lot(c, _tile_rect(d["rect"]), float(_overlay_values[id]), view)
		if _data_overlay != "distance":
			for site in _layout.get("hq_sites", []):
				_draw_data_lot(c, _tile_rect(site["rect"]), -1.0, view)
	# Issue #64: anelli stradali di copertura (R, 1,5R, 2R) sopra i lotti dati,
	# sotto a pad e distributori.
	if _data_overlay == "distance":
		_draw_coverage(c, view)
	# Pad + distributori (con LED di stato)
	for d in _layout["districts"]:
		if view.intersects(_tile_rect(d["rect"])):
			_draw_pad_and_machine(c, d)
	# Pop-up «+€» delle vendite
	_draw_popups(c, view)
	# Cittadini (densità legata al ritmo città)
	_draw_citizens(c, view)
	# Pioggia deterministica nei giorni piovosi
	if _rain_enabled:
		_draw_rain(c, view)
	# Overlay di stato dei quartieri (lucchetto / concessione scaduta): sono
	# informazione, non etichetta — restano a ogni zoom (issue #62).
	for d in _layout["districts"]:
		if view.intersects(_tile_rect(d["rect"])):
			_draw_district_status(c, d)
	# Nomi dei quartieri + overlay blocco (insegne illuminate di notte), con
	# LOD e anti-collisione (issue #62).
	if _layout_wv < 4:
		_draw_district_names(c, view)
	# Avvisi sopra gli overlay dei quartieri, vicino al distributore.
	for d in _layout["districts"]:
		if view.intersects(_tile_rect(d["rect"])):
			_draw_machine_alert(c, d)
	_draw_hq_fx(c)
	if _layout_wv >= 4:
		_draw_names_v4(c, camera_world_view())
	# Hover
	if not _hover.is_empty():
		var lot := _tile_rect(_hover["rect"])
		c.draw_rect(lot.grow(-2.0) if _layout_wv >= 4 else lot, MapData.COL["highlight"], false, 3.0)
	# Furgone e percorso delle consegne (sempre visibile, anche a zoom città)
	_draw_delivery(c)
	# Furgone decorativo alla fermata delle consegne (solo cosmetico).
	_draw_stop_van(c)


func _draw_data_lot(c: CanvasItem, lot: Rect2, value: float, view: Rect2) -> void:
	if not view.intersects(lot):
		return
	var tint := overlay_tint(_data_overlay, value)
	var inset := lot.grow(-3.0)
	c.draw_rect(inset, Color(tint, 0.15))
	c.draw_rect(inset, Color(tint, 0.78), false, 2.0)


# --- Copertura/rete: anelli stradali (issue #64) -----------------------------
# Tre cerchi concentrici per sede (R, 1,5R, 2R) nelle tinte delle fasce:
# 100% verde, 85% verde chiaro, 70% arancio; oltre 2R (55%) i lotti sono già
# rossi. Spessore costante a schermo (2 px / zoom, clamp 1–4), alpha basso per
# non coprire la mappa. Sede senza squadre: anelli grigi + etichetta rossa.
# In anteprima (livello what-if) gli anelli del livello successivo sono
# tratteggiati; il lotto in focus/anteprima prende un bordo accento.
func _draw_coverage(c: CanvasItem, view: Rect2) -> void:
	var width := clampf(2.0 / camera.zoom.x, 1.0, 4.0)
	var tile := float(MapData.TILE)
	if _coverage_focus.is_empty():
		# Nessun focus: anelli tenui su ogni sede posseduta.
		for sid: String in _coverage_owned:
			var cov: Dictionary = _coverage_owned[sid]
			var center := hq_site_world_center(sid)
			var radius := float(cov["radius"]) * tile
			if not view.grow(radius * 2.0).has_point(center):
				continue
			_draw_coverage_rings(c, center, radius, width, 0.26, bool(cov["no_teams"]))
			if bool(cov["no_teams"]):
				_draw_coverage_note(c, center, "Senza squadre", DATA_BAD)
		return
	# Focus attivo: la sede isolata (o l'anteprima) in evidenza, le altre tenue.
	var cov: Dictionary = _coverage_focus_data
	var center := hq_site_world_center(_coverage_focus)
	var radius := float(cov["radius"]) * tile
	for sid: String in _coverage_owned:
		if sid == _coverage_focus:
			continue
		var other: Dictionary = _coverage_owned[sid]
		var oc := hq_site_world_center(sid)
		var oradius := float(other["radius"]) * tile
		if view.grow(oradius * 2.0).has_point(oc):
			_draw_coverage_rings(c, oc, oradius, width, 0.12, bool(other["no_teams"]))
	var preview := _coverage_focus_level > 0
	var gray := bool(cov["no_teams"])
	var base_radius := GameData.hq_radius(int(cov["base_level"])) * tile
	if preview and bool(cov["owned"]) and int(cov["level"]) > int(cov["base_level"]):
		# Potenziamento: anelli pieni al livello attuale, tratteggiati al successivo.
		_draw_coverage_rings(c, center, base_radius, width, 0.85, gray)
		_draw_dashed_circle(c, center, radius, DATA_UNKNOWN if gray else DATA_OK, width)
	elif preview:
		# Lotto libero (acquisto/trasferimento): anelli tratteggiati al livello di anteprima.
		_draw_dashed_circle(c, center, radius, DATA_UNKNOWN if gray else DATA_OK, width)
	else:
		_draw_coverage_rings(c, center, radius, width, 0.85, gray)
	# Bordo del lotto in focus/anteprima: accento spesso ~2,5 px a schermo.
	var lot := _hq_lot_rect(_coverage_focus)
	if lot.size != Vector2.ZERO and view.intersects(lot):
		c.draw_rect(lot.grow(-2.0), Color(MapData.COL["highlight"], 0.9), false,
				clampf(2.5 / camera.zoom.x, 1.5, 3.5))
	if gray:
		_draw_coverage_note(c, center, "Senza squadre", DATA_BAD)
	if preview:
		_draw_coverage_note(c, center,
				"Anteprima L%d · R%d tile" % [int(cov["level"]), int(cov["radius"])],
				MapData.COL["highlight"])


# Tre cerchi concentrici (R, 1,5R, 2R) nelle tinte banda; gray = sede senza
# squadre (tutto grigio DATA_UNKNOWN). point_count proporzionale al raggio.
func _draw_coverage_rings(c: CanvasItem, center: Vector2, radius: float, width: float, alpha: float, gray: bool) -> void:
	var c100: Color = DATA_UNKNOWN if gray else DATA_OK
	var c85: Color = DATA_UNKNOWN if gray else COVERAGE_RING_85
	var c70: Color = DATA_UNKNOWN if gray else DATA_ALERT
	var points := clampi(int(radius / 3.0), 24, 96)
	c.draw_circle(center, radius, Color(c100, alpha), false, width)
	c.draw_circle(center, radius * 1.5, Color(c85, alpha), false, width)
	c.draw_circle(center, radius * 2.0, Color(c70, alpha), false, width)


# Cerchio tratteggiato 8-bit: tratti ~12 px con gap 8 (ritmo di
# _draw_dashed_border), ogni tratto è un piccolo arco draw_arc.
func _draw_dashed_circle(c: CanvasItem, center: Vector2, radius: float, col: Color, width: float) -> void:
	var dash := 12.0
	var gap := 8.0
	var segments := maxi(int(TAU * radius / (dash + gap)), 12)
	var step := TAU / float(segments)
	var dash_span := step * dash / (dash + gap)
	var angle := 0.0
	while angle < TAU - 0.0001:
		c.draw_arc(center, radius, angle, angle + dash_span, 2, col, width)
		angle += step


# Etichetta discreta sopra il centro dell'anello (font adattivo allo zoom come
# _draw_hq_label, con ombra scura per leggibilità sulla mappa).
func _draw_coverage_note(c: CanvasItem, center: Vector2, text: String, col: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size := clampi(ceili(11.0 / camera.zoom.x), 11, 32)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pos := Vector2(center.x - width / 2.0, center.y - float(font_size) - 6.0)
	c.draw_string(font, pos + Vector2.ONE, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
			Color(0.039, 0.055, 0.086, 0.75))
	c.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


# Rettangolo mondo del lotto sede `site_id` (vuoto se assente dal layout).
func _hq_lot_rect(site_id: String) -> Rect2:
	for site in _layout.get("hq_sites", []):
		if String(site.get("id", "")) == site_id:
			return _tile_rect(site["rect"])
	return Rect2()


func _draw_street_motion(c: CanvasItem, view: Rect2) -> void:
	var night := window_light(_day_minute, true)
	var close := close_detail(camera.zoom.x)
	for vehicle in _street_traffic:
		var lane: Dictionary = _lanes[int(vehicle.x)]
		var along: Vector2 = lane["dir"]
		var across := Vector2(-along.y, along.x)
		var length: float = lane["len"]
		var bike := vehicle.w < 0
		var speed := 29.0 if bike else 54.0 + 5.0 * float(int(vehicle.x) % 4)
		var dist := fposmod(vehicle.z * length + _anim_time * speed * vehicle.y, length)
		var p: Vector2 = lane["a"] + along * dist + across * vehicle.y * (11.4 if bike else 6.1)
		if not view.has_point(p):
			continue
		var alpha := minf(1.0, minf(dist, length - dist) / 13.0)
		# Issue #61: sprite premium (celle 48×80 orientate a NORD) ruotati
		# sulla direzione di marcia (angolo + PI/2). Colori nativi del foglio,
		# nessuna modulazione cromatica: il fade ai bordi strada resta solo
		# sull'alpha (bianco attenuato; tinture sui sprite rossi/blu farebbero
		# fango, come già notato per il traffico di CityActivity).
		c.draw_set_transform(p, (along * vehicle.y).angle() + PI / 2.0)
		var fade := Color(1.0, 1.0, 1.0, alpha)
		var cell := 3 if bike else int(STREET_VEHICLE_CELLS[(int(vehicle.w) + int(vehicle.x) * 3 \
				+ (2 if vehicle.y > 0 else 0)) % STREET_VEHICLE_CELLS.size()])
		var size := premium_vehicle_draw_size(cell)
		c.draw_texture_rect_region(VEHICLE_SHEET, Rect2(-size / 2.0, size),
				Rect2(Vector2(cell * VEHICLE_CELL_SIZE.x, 0), VEHICLE_CELL_SIZE), fade)
		if not bike and night > 0.1 and close:
			# Fari/stop ancorati al corpo, non ai bordi trasparenti della cella.
			var front := -size.y * (0.32 if cell == 6 else 0.42)
			var rear := size.y * (0.33 if cell == 6 else 0.40)
			var half_stop := size.x * (0.10 if cell == 6 else 0.20)
			c.draw_line(Vector2(0, front), Vector2(0, front - size.x), Color(WINDOW_WARM, 0.23 * night * alpha),
					size.x * (0.32 if cell == 6 else 0.50), true)
			var tail_glow := 0.83 + 0.17 * sin(_anim_time * 2.8 + vehicle.z * TAU)
			c.draw_line(Vector2(-half_stop, rear), Vector2(half_stop, rear),
					Color(SIGNAL_RED, night * alpha * tail_glow), 1.5, true)
	c.draw_set_transform(Vector2.ZERO)
	if not _sign_lights_enabled:
		return
	for s in _street_signals:
		var p := Vector2(s.x, s.y)
		if view.has_point(p):
			c.draw_circle(p, 2.35, SIGNAL_GREEN if signal_green(_anim_time, s.z) else SIGNAL_RED, true, -1, true)


func _draw_city_lights(c: CanvasItem, view: Rect2) -> void:
	if _day_minute < 965 or not _sign_lights_enabled:
		return
	for lamp in _street_lamps:
		var p := Vector2(lamp.x, lamp.y)
		if view.has_point(p):
			var glow := smoothstep(980.0, 1240.0, float(_day_minute - int(lamp.z)))
			if glow > 0.01:
				_draw_warm_light(c, p, glow)
	if _day_minute >= 1030 and close_detail(camera.zoom.x):
		for row in _window_rows:
			var p := Vector2(row.x, row.y)
			if view.has_point(p):
				var glow := window_light(_day_minute - int(row.z), true)
				if glow <= 0.01:
					continue
				c.draw_line(p, p + Vector2(19, 0), Color(WINDOW_WARM, glow * 0.16), 6, true)
				for j in range(3):
					c.draw_rect(Rect2(p + Vector2(j * 7, -1), Vector2(4, 2)), Color(WINDOW_WARM, glow * 0.86))
	for i in range(_night_signs.size()):
		var p := _night_signs[i]
		if view.has_point(p):
			var night := smoothstep(1020.0, 1330.0, float(_day_minute - _sign_delays[i]))
			if night <= 0.01:
				continue
			var col := _night_sign_colors[i].lightened(0.47)
			var pulse := 0.90 + 0.10 * sin(_anim_time * 2.0 + i)
			c.draw_circle(p, 15.0, Color(col, 0.15 * night * pulse), true, -1, true)
			c.draw_circle(p, 9.0, Color(col, 0.24 * night), true, -1, true)
			c.draw_line(p - Vector2(7, 0), p + Vector2(7, 0), Color(col, night), 3.0, true)


func _draw_warm_light(c: CanvasItem, p: Vector2, night: float) -> void:
	c.draw_circle(p, 12.0, Color(STREET_LAMP, 0.08 * night), true, -1, true)
	c.draw_circle(p, 8.0, Color(STREET_LAMP, 0.13 * night), true, -1, true)
	c.draw_circle(p, 4.5, Color(STREET_LAMP, 0.21 * night), true, -1, true)
	c.draw_circle(p, 2.2, Color(STREET_LAMP, night), true, -1, true)


func _draw_park_flights(c: CanvasItem, view: Rect2) -> void:
	var night := time_tint_alpha(_day_minute)
	for flight in _park_flights:
		var t := _anim_time * (0.55 if flight.w < 3 else 1.2) + flight.z
		var p := Vector2(flight.x, flight.y) + Vector2(cos(t) * 23, sin(t) * 12)
		if _layout_wv >= 4:
			var garden: Rect2 = _district_visuals["park"]["rear"]
			p = p.clamp(garden.position + Vector2.ONE * 6.0, garden.end - Vector2.ONE * 6.0)
		if not view.has_point(p):
			continue
		if flight.w < 3:
			var flap := sin(t * 11) * 2.5
			c.draw_line(p, p + Vector2(-4, flap), STREET_PAINT, 1.75, true)
			c.draw_line(p, p + Vector2(4, flap), STREET_PAINT, 1.75, true)
		elif night < 0.18:
			var spread := 0.8 + absf(cos(t * 7))
			c.draw_circle(p + Vector2(-spread, 0), 1.55, STREET_LAMP, true, -1, true)
			c.draw_circle(p + Vector2(spread, 0), 1.55, STREET_LAMP, true, -1, true)


# Riflessi dell'acqua v2: tratti chiari che derivano lentamente lungo il
# fiume (cosmetico, deterministico dal clock di camminata) + tessere del
# foglio acqua_moderno (4 frame) che scorrono in orizzontale.
func _draw_water_shimmer(c: CanvasItem, view: Rect2) -> void:
	var river := _tile_rect(_layout.get("river"))
	if not view.intersects(river):
		return
	var col: Color = MapData.COL["water_shine"]
	for i in range(14):
		var sample := _water_seeds[i]
		var phase := sample.x
		var yy := lerpf(river.position.y + 8.0, river.end.y - 12.0, sample.y)
		var speed := 20.0 + phase * 24.0
		var xx := fmod(sample.z * river.size.x + _walk_clock * speed, river.size.x - 16.0)
		var p := Vector2(river.position.x + xx, yy)
		var bounds := Rect2(p - Vector2.ONE, Vector2(12.0 + phase * 8.0, 3.0))
		if view.has_point(p) and _water_effect_visible(bounds):
			var shimmer := 0.23 + 0.16 * sin(_anim_time * 1.6 + i)
			c.draw_line(p, p + Vector2(10.0 + phase * 8.0, 0), Color(col, shimmer), 2, true)
	# Tessere animate del foglio acqua (issue #18): posizioni deterministiche
	# dal seme di partita, frame che scorrono col clock, deriva lenta in X.
	var frame := int(_walk_clock * 5.0) % 4
	for i in range(36 if close_detail(camera.zoom.x) else 12):
		var sample := _water_seeds[14 + i]
		var ph := sample.x
		var yy := lerpf(river.position.y, maxf(river.position.y, river.end.y - 16.0), sample.y)
		var spd := 14.0 + ph * 18.0
		var xx := fmod(sample.z * maxf(1.0, river.size.x - 16.0) + _anim_time * spd, maxf(1.0, river.size.x - 16.0))
		var bounds := Rect2(Vector2(river.position.x + xx, yy), WATER_FRAME_SIZE)
		if not view.has_point(bounds.position) or not _water_effect_visible(bounds):
			continue
		var src := Rect2(Vector2(((frame + i) % 4) * WATER_FRAME_SIZE.x, 0), WATER_FRAME_SIZE)
		c.draw_texture_rect_region(WATER_SHEET, bounds, src, Color(1, 1, 1, 0.85))


func _water_effect_visible(bounds: Rect2) -> bool:
	if _layout_wv >= 4:
		for span in _bridge_spans:
			if span.grow(1.0).intersects(bounds):
				return false
	return true


# Tinta serale del ciclo giorno/notte (issue #18): rettangolo scuro-su-blu
# su tutto il mondo attivo; l'alpha cresce dalle 16:00 (vedi time_tint_alpha).
func _draw_time_tint(c: CanvasItem) -> void:
	var night := time_tint_alpha(_day_minute)
	var dawn := dawn_light(_day_minute)
	var twilight := twilight_alpha(_day_minute)
	var haze := morning_haze(_day_minute)
	if night + dawn + twilight + haze <= 0.0:
		return
	var world := Rect2(0, 0, _layout_world_w(), _layout_world_h())
	if night > 0.0:
		c.draw_rect(world, Color(SKY_NIGHT, night))
	var warm := dawn + twilight
	if warm > 0.0:
		var sun := SKY_DAWN if dawn > 0.0 else SKY_TWILIGHT
		c.draw_rect(world, Color(sun, warm * 0.75))
		c.draw_texture_rect(_light_veil, world, false, Color(sun.lightened(0.20), warm * 0.85))
	if haze > 0.0:
		# Velo radente separato: massimo in basso, senza giunte fra strade e lotti.
		c.draw_texture_rect(_haze_veil, world, false, Color("#f0ded0", haze))


func _draw_event_atmosphere(c: CanvasItem, view: Rect2) -> void:
	var night := smoothstep(1000.0, 1350.0, float(_day_minute))
	var world := Rect2(0, 0, _layout_world_w(), _layout_world_h())
	if (_event_fx & EventFx.HEAT) != 0:
		var heat := 0.035 + 0.075 * smoothstep(400.0, 650.0, float(_day_minute)) * (1.0 - night)
		c.draw_rect(world, Color("#ebae65", heat * 0.45))
		c.draw_texture_rect(_light_veil, world, false, Color("#ebae65", heat))
		if close_detail(camera.zoom.x):
			for source in _heat_sources:
				var pos := Vector2(source.x, source.y)
				if not view.has_point(pos):
					continue
				var rise := fposmod(_anim_time * 0.6 + source.z, 1.0)
				var p := pos + Vector2(sin(rise * TAU + source.z * TAU) * 4.0, -rise * 12.0)
				var glint := Color("#ffe4a0", sin(rise * PI) * heat * 2.4)
				c.draw_line(p - Vector2(10, 0), p, glint, 1.5, true)
				c.draw_line(p, p + Vector2(8, -2), glint, 1.5, true)
	if (_event_fx & EventFx.BLACKOUT) != 0:
		c.draw_rect(world, Color("#161c31", 0.05 + 0.16 * night))
	elif (_event_fx & EventFx.CONCERT) != 0 and _stadium_lot.has_area() \
			and view.intersects(_stadium_lot.grow(110.0)):
		_draw_concert(c, night)


func _draw_concert(c: CanvasItem, night: float) -> void:
	var center := _stadium_lot.get_center()
	for i in range(CONCERT_COLORS.size()):
		var phase := _anim_time * (0.62 + i * 0.09) + i * 1.8
		var p := center + Vector2((i - 1) * _stadium_lot.size.x * 0.21, 6)
		if _layout_wv >= 4:
			p = p.clamp(_stadium_lot.position + Vector2.ONE * 9.0, _stadium_lot.end - Vector2.ONE * 9.0)
		var heading := Vector2.UP.rotated((i - 1) * 0.64 + sin(phase) * 0.31)
		var end := p + heading * (_stadium_lot.size.y * 0.43 + 54.0)
		var edge := heading.orthogonal() * (12.0 + 5.0 * sin(phase * 0.67))
		var pulse := (0.68 + 0.32 * sin(phase * 1.7)) * lerpf(0.14, 0.96, night)
		var hue: Color = CONCERT_COLORS[i]
		_beam_points[0] = p
		_beam_points[1] = end + edge
		_beam_points[2] = end - edge
		if _layout_wv >= 4:
			for j in [1, 2]:
				_beam_points[j] = _beam_points[j].clamp(_stadium_lot.position, _stadium_lot.end)
			if _beam_points[1].is_equal_approx(_beam_points[2]):
				continue
		_beam_colors[0] = Color(hue, pulse * 0.88)
		_beam_colors[1] = Color(hue, pulse * 0.07)
		_beam_colors[2] = _beam_colors[1]
		c.draw_polygon(_beam_points, _beam_colors)
		c.draw_circle(p, 8.0, Color(hue, pulse * 0.24), true, -1, true)
		c.draw_circle(p, 3.2, Color(hue.lightened(0.40), pulse), true, -1, true)


# Ombre di nuvole (issue #18): tre masse di cerchi sovrapposti che derivano
# lentamente in X e rientrano dal lato opposto. Deterministiche per frame
# (nessun RNG: solo _anim_time), alfa bassissimo — abbuiano, non oscurano.
func _draw_cloud_shadows(c: CanvasItem) -> void:
	var ww := _layout_world_w()
	var wh := _layout_world_h()
	for i in range(3):
		var base_x := ww * 0.35 * float(i) + 400.0 * float(i)
		var x := fposmod(base_x + _anim_time * (9.0 + 3.0 * float(i)), ww + 720.0) - 360.0
		var c0 := Vector2(x, wh * (0.22 + 0.26 * float(i)))
		var col := Color(0.02, 0.04, 0.08, 0.06)
		c.draw_circle(c0, 150.0, col)
		c.draw_circle(c0 + Vector2(120.0, -30.0), 120.0, col)
		c.draw_circle(c0 + Vector2(-130.0, 25.0), 125.0, col)
		c.draw_circle(c0 + Vector2(40.0, 60.0), 100.0, col)


# Pioggia deterministica (issue #18): solo nei giorni di rain_on_day, tratti
# obliqui dentro la vista corrente, posizioni stabili per drop e caduta in
# loop con _anim_time. Cosmetica: nessun effetto sulla simulazione.
func _draw_wet_streets(c: CanvasItem, view: Rect2) -> void:
	var close := close_detail(camera.zoom.x)
	for wet in _street_wet:
		var p := Vector2(wet.x, wet.y)
		if not view.has_point(p):
			continue
		var width := 6.0 + wet.z * 5.0
		c.draw_line(p - Vector2(width, 0), p + Vector2(width, 0), Color("#6396bc68"), 4.0, true)
		if not close:
			continue
		c.draw_rect(Rect2(p - Vector2(width - 2.0, 3.0), Vector2(width * 2.0 - 4.0, 6.0)),
				Color("#3b668a47"))
		var ripple := fposmod(_anim_time * 1.3 + wet.z, 1.0)
		var glint := 0.20 + 0.12 * sin(TAU * ripple)
		c.draw_line(p - Vector2(width - 2.0, 2.0), p + Vector2(1.0, -2.0),
				Color("#b0dbf5", glint), 1.0, true)
		var src := Rect2(Vector2(int(ripple * 6.0) * RAIN_SPLASH_CELL_SIZE.x, 0), RAIN_SPLASH_CELL_SIZE)
		c.draw_texture_rect_region(RAIN_SPLASH_SHEET, Rect2(p - RAIN_SPLASH_DRAW_SIZE / 2.0, RAIN_SPLASH_DRAW_SIZE),
				src, Color(0.80, 0.92, 1.0, 0.64 - 0.32 * ripple))


func _draw_rain(c: CanvasItem, view: Rect2) -> void:
	var close := close_detail(camera.zoom.x)
	var col := Color(0.68, 0.80, 0.95, 0.35)
	for i in range(_rain_seeds.size() if close else 35):
		var drop := _rain_seeds[i]
		var speed := 260.0 + 120.0 * drop.x
		var x := view.position.x + fposmod(drop.x * view.size.x + _anim_time * 60.0, view.size.x)
		var y := view.position.y + fposmod(drop.y * view.size.y + _anim_time * speed, view.size.y)
		var length := 8.0 + drop.x * 5.0
		c.draw_line(Vector2(x, y), Vector2(x - length / 3.0, y + length), col, 1.0)


# Pop-up «+€» delle vendite (issue #18): il frame del foglio cambia con la
# vita del pop-up, il testo sale con ease-out e sfuma dopo il 60% della TTL.
func _draw_popups(c: CanvasItem, view: Rect2) -> void:
	if _popups.is_empty():
		return
	var font := ThemeDB.fallback_font
	for p in _popups:
		var tt := clampf(float(p["age"]) / POPUP_TTL, 0.0, 1.0)
		var ease_t := 1.0 - pow(1.0 - tt, 2.0)
		var alpha := 1.0 if tt < 0.6 else clampf(1.0 - (tt - 0.6) / 0.4, 0.0, 1.0)
		var pos: Vector2 = p["pos"] - Vector2(0.0, POPUP_RISE * ease_t)
		var width := POPUP_DRAW_SIZE.x + float(p["width"])
		if not Rect2(pos - Vector2(width * 0.5 + 6.0, 42.0), Vector2(width + 12.0, 60.0)).intersects(view):
			continue
		_draw_sale_particles(c, pos, tt, ease_t)
		var frame := mini(int(tt * 4.0), 3)
		var src := Rect2(Vector2(frame * POPUP_FRAME_SIZE.x, 0), POPUP_FRAME_SIZE)
		var left := pos - Vector2(width * 0.5, 0)
		c.draw_texture_rect_region(POPUP_SHEET, Rect2(left - Vector2(0, POPUP_DRAW_SIZE.y * 0.5), POPUP_DRAW_SIZE),
				src, Color(1, 1, 1, alpha))
		var digits: String = p["digits"]
		var baseline := left + Vector2(POPUP_DRAW_SIZE.x, POPUP_AMOUNT_BASELINES[frame])
		c.draw_string_outline(font, baseline, digits, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(Color("#142635"), alpha))
		c.draw_string(font, baseline, digits, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(POPUP_COL, alpha))


func _draw_sale_particles(c: CanvasItem, pos: Vector2, tt: float, ease_t: float) -> void:
	var alpha := 0.85 * minf(tt * 14.0, 1.0) * (1.0 - tt)
	for i in range(SALE_PARTICLE_VECTORS.size()):
		var velocity: Vector2 = SALE_PARTICLE_VECTORS[i]
		var center := pos + velocity * (0.24 + 0.76 * ease_t)
		var frame := (int(tt * 12.0) + i) % 4
		var src := Rect2(Vector2(frame, i % 2) * SALE_PARTICLE_CELL_SIZE, SALE_PARTICLE_CELL_SIZE)
		var size := SALE_PARTICLE_CELL_SIZE * (0.55 if i % 2 == 0 else 0.48)
		c.draw_texture_rect_region(SALE_PARTICLE_SHEET, Rect2(center - size / 2.0, size), src, Color(1, 1, 1, alpha))


# Furgoni decorativi alle fermate valide delle consegne (issue #18/#56):
# stesso sprite del furgone reale, ombra inclusa. Puramente cosmetico: non
# tocca percorso, avanzamento né scomputi del giro automatico.
func _draw_stop_van(c: CanvasItem) -> void:
	if _stop_van_timer <= 0.0 or _stop_van_ids.is_empty():
		return
	for sid in _stop_van_ids:
		var d := _district_by_id(sid)
		if d.is_empty():
			continue
		var loc := _location_of(sid)
		if loc.is_empty():
			continue
		var machines: Array = _machines_of(loc)
		if machines.is_empty():
			continue
		var pads: Array = MapData.pads_for_in(_layout, d, _max_machines_of(loc, machines))
		var pad: Rect2 = _tile_rect(pads[0] if not pads.is_empty() else MapData.pad_for_in(_layout, d))
		if _layout_wv >= 4:
			var face: Vector2 = _district_visuals[sid]["face"]
			var pos := pad.get_center() + face * (pad.size.dot(face.abs()) * 0.5 + MapData.TILE)
			_draw_van(c, pos, _stop_van_accents[sid], 1.0, 1, PI / 2.0 if face.x != 0.0 else 0.0)
			continue
		var pos := pad.position + Vector2(-14.0, pad.size.y * 0.5)
		var sh_v: Color = MapData.COL["shadow"]
		c.draw_rect(Rect2(pos + Vector2(2.0, 3.0), Vector2(16.0, 8.0)), Color(sh_v.r, sh_v.g, sh_v.b, 0.38))
		_draw_van(c, pos, _stop_van_accents[sid], 1.0)


func _draw_pad_and_machine(c: CanvasItem, d: Dictionary) -> void:
	var id := String(d["id"])
	var loc: Dictionary = _location_of(id)
	if loc.is_empty():
		return  # locazione non nell'economia attiva: nessun pad da mostrare
	if not bool(loc["unlocked"]):
		return  # locazione bloccata: nessun pad
	var machines: Array = _machines_of(loc)
	var pads: Array = _slot_pads[id]
	var slots := mini(_max_machines_of(loc, machines), pads.size())
	var glints: Variant = _restock_glints.get(id)
	for i in range(slots):
		var pad: Rect2 = pads[i]
		if i < machines.size():
			_draw_machine(c, pad, machines[i])
			if glints != null and i < glints.size():
				var offset := Vector2(19, 9)
				if _layout_wv >= 4:
					offset = Vector2(18, 5)
				_draw_restock_glint(c, pad.get_center() + offset, glints[i] - _anim_time, _layout_wv >= 4)
		else:
			_draw_free_slot(c, pad)


# Slot libero "piazza qui": fondo scuro arrotondato, bordo highlight e croce
# gialla centrata (flat moderno, adattato al pad 3×2).
func _draw_free_slot(c: CanvasItem, pad: Rect2) -> void:
	var sh: Color = MapData.COL["shadow"]
	var hl: Color = MapData.COL["highlight"]
	c.draw_style_box(_rounded_box(Color(sh.r, sh.g, sh.b, 0.72), 4.0, hl, 2), pad)
	var cc := pad.get_center()
	var arm := minf(6.0, minf(pad.size.x, pad.size.y) * 0.25)
	c.draw_line(cc + Vector2(-arm, 0), cc + Vector2(arm, 0), hl, 2.0)
	c.draw_line(cc + Vector2(0, -arm), cc + Vector2(0, arm), hl, 2.0)


func _draw_machine(c: CanvasItem, pad: Rect2, m: Dictionary) -> void:
	# Issue #61/#63: il foglio premium 3×3 ha il LED di stato cotto nella
	# cella; il frame è la stessa logica LED usata da Main.gd
	# (machine_led_frame): guasto → rosso, scorte ≤ 1/4 → giallo, altrimenti
	# verde. La riga dipende dal tipo di prodotto (caffè/snack/bibite).
	var frame := machine_led_frame(m)
	var row := machine_type_row(String(m.get("product_id", "")))
	var top_left := pad.get_center() - MACHINE_FRAME_SIZE / 2.0
	if _layout_wv >= 4:
		# La sagoma completa (scaffale, scorte e ombra) rientra anche in
		# due pad consecutivi impilati verticalmente, senza ruotare lo sprite.
		c.draw_set_transform(pad.get_center(), 0.0, Vector2.ONE * 0.76)
		top_left = -MACHINE_FRAME_SIZE / 2.0
		c.draw_rect(Rect2(top_left + Vector2(-4, 24), Vector2(48, 12)), Color(SOFT_SHADOW, 0.24))
	var source := Rect2(Vector2(frame * MACHINE_CELL_SIZE.x, row * MACHINE_CELL_SIZE.y), MACHINE_CELL_SIZE)
	var sh_m: Color = MapData.COL["shadow"]
	c.draw_rect(Rect2(top_left + Vector2(1, 25), Vector2(30, 12)), Color(sh_m.r, sh_m.g, sh_m.b, 0.45))
	c.draw_texture_rect_region(MACHINE_SHEET, Rect2(top_left, MACHINE_FRAME_SIZE), source)
	var shelf := top_left + Vector2(34, 20)
	c.draw_line(shelf + Vector2(-1, 2), shelf + Vector2(7, 2), SOFT_SHADOW, 5.0, true)
	c.draw_rect(Rect2(shelf + Vector2(-1, 2), Vector2(8, 3)), Color8(123, 92, 67))
	c.draw_rect(Rect2(shelf + Vector2(0, -4), Vector2(6, 6)), Color8(188, 144, 99))
	c.draw_line(shelf + Vector2(1, -3), shelf + Vector2(5, -3), Color8(226, 190, 141), 1.0, true)

	# Chip di identità prodotto (v0.7.0, audit P2-2): a scala di gioco lo
	# sprite 32×32 non rende distinguibile il prodotto e la barra scorte
	# (4 px) è troppo sottile. Quadrato pieno 6×6 con bordo scuro 1 px
	# (8×8 complessivo) nell'angolo in alto dello sprite: colore
	# MapData.PRODUCT_COL, stile 8-bit top-down. Nessuna modifica a sheet,
	# frame (0/1/2) e logica di scorte/guasti.
	var pcol: Color = MapData.PRODUCT_COL.get(m["product_id"], MapData.COL["machine_g"])
	var chip := Rect2(top_left + Vector2(24.0, 0.0), Vector2(8.0, 8.0))
	c.draw_rect(chip, Color8(18, 20, 26))
	c.draw_rect(chip.grow(-1.0), pcol)

	# Aloni animati del LED (issue #18, adattati issue #61): il nucleo verde/
	# giallo/rosso è cotto nel foglio; restano gli aloni — pulsanti quando
	# attivo, alone lampeggiante quando guasto — centrati sul nucleo del LED
	# del sheet premium (verificato: x 20–22, y 8–11 della cella 32×32).
	var lcol: Color = LED_COLS[frame]
	var led_center := top_left + Vector2(21.5, 9.5)
	var blink := fmod(_walk_clock * 2.0, 1.0) < 0.6
	var pulse := 0.5 + 0.5 * sin(_walk_clock * TAU)
	var glow_a := 0.20
	if frame == 0:
		glow_a = 0.16 + 0.14 * pulse
	elif frame == 2:
		glow_a = 0.28 if blink else 0.08
	c.draw_circle(led_center, 7.0, Color(lcol, glow_a * 0.58), true, -1, true)
	c.draw_circle(led_center, 5.0, Color(lcol, glow_a), true, -1, true)

	var frac := clampf(float(m["stock"]) / float(GameData.MACHINE_CAPACITY), 0.0, 1.0)
	var bar := Rect2(top_left + Vector2(3, 32), Vector2(26, 4))
	c.draw_rect(bar, Color8(41, 52, 65))
	if frac > 0.0:
		bar.size.x = maxf(1.0, floorf(bar.size.x * frac))
		c.draw_rect(bar, pcol.lightened(0.28))
	if _layout_wv >= 4:
		c.draw_set_transform(Vector2.ZERO)


func _draw_restock_glint(c: CanvasItem, center: Vector2, remaining: float, compact := false) -> void:
	if remaining <= 0.0:
		return
	var p := center + Vector2(0, -(2.2 - remaining) * (6.0 if compact else 7.0))
	var ink := Color(Color8(170, 239, 177), minf(1.0, remaining))
	c.draw_line(p + Vector2(-3, 0), p + Vector2(0, -3), ink, 2.0, true)
	c.draw_line(p + Vector2(0, -3), p + Vector2(3, 0), ink, 2.0, true)
	c.draw_line(p, p + Vector2(0, 3), ink, 2.0, true)


# Rettangolo del badge avviso (coordinate mondo in px) ancorato al PROPRIO
# lotto: centrato sull'asse della macchina, sul lato del pad rivolto alla
# strada (top/bottom/left/right = dove il pad tocca il bordo del lotto) e
# clampato dentro i bordi del lotto (2 px di margine) così non sconfina mai
# sui lotti vicini. Funzione pura: testabile senza istanziare la scena.
static func machine_alert_rect(pad: Rect2, lot: Rect2, text_size: Vector2) -> Rect2:
	var h := 18.0
	var w := text_size.x + 17.0  # padding sinistro 12 + destro 5
	var gap := 2.0
	var margin := 2.0
	var center := pad.get_center()
	var side := "top"
	if pad.position.y <= lot.position.y + 0.5:
		side = "top"
	elif pad.end.y >= lot.end.y - 0.5:
		side = "bottom"
	elif pad.position.x <= lot.position.x + 0.5:
		side = "left"
	elif pad.end.x >= lot.end.x - 0.5:
		side = "right"
	var x := center.x - w / 2.0
	var y := center.y - h / 2.0
	if side == "top":
		y = pad.position.y - h - gap
		if lot.size.x >= w + margin * 2.0:
			x = clampf(x, lot.position.x + margin, lot.end.x - margin - w)
	elif side == "bottom":
		y = pad.end.y + gap
		if lot.size.x >= w + margin * 2.0:
			x = clampf(x, lot.position.x + margin, lot.end.x - margin - w)
	elif side == "left":
		x = pad.position.x - w - gap
		if lot.size.y >= h + margin * 2.0:
			y = clampf(y, lot.position.y + margin, lot.end.y - margin - h)
	elif side == "right":
		x = pad.end.x + gap
		if lot.size.y >= h + margin * 2.0:
			y = clampf(y, lot.position.y + margin, lot.end.y - margin - h)
	return Rect2(Vector2(x, y).floor(), Vector2(w, h))


# Testo del badge avviso aggregato per locazione (funzione pura, testabile
# senza scena). Priorità: Guasto (almeno una macchina rotta) > Vuoto (almeno
# una con stock 0) > Scorte basse (almeno una non rotta con 0 < stock <=
# MACHINE_CAPACITY/4). "" se nessuna macchina merita un avviso.
static func machine_alert_text(machines: Array) -> String:
	if machines.is_empty():
		return ""
	var empty := false
	var low := false
	for m in machines:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var md: Dictionary = m
		if bool(md.get("broken", false)):
			return "Guasto"
		var stock := int(md.get("stock", 0))
		if stock == 0:
			empty = true
		elif float(stock) <= GameData.MACHINE_CAPACITY / 4.0:
			low = true
	if empty:
		return "Vuoto"
	if low:
		return "Scorte basse"
	return ""


func _draw_machine_alert(c: CanvasItem, d: Dictionary) -> void:
	var id := String(d["id"])
	var loc: Dictionary = _location_of(id)
	if loc.is_empty() or not bool(loc["unlocked"]) \
			or bool(loc["concessione"]["scaduta"]):
		return
	var machines: Array = _machines_of(loc)
	var text := machine_alert_text(machines)
	if text.is_empty():
		return
	# Guasto/Vuoto rossi, Scorte basse gialle (come il badge storico).
	var accent := Color8(255, 215, 120) if text == "Scorte basse" else Color8(255, 142, 128)

	var font := ThemeDB.fallback_font
	var lot := _tile_rect(d["rect"])
	# Badge ancorato al primo slot (pad del primo slot == pad_for_in per un
	# solo slot: geometria identica al comportamento storico).
	var pads: Array = _slot_pads[id]
	var pad: Rect2 = pads[0] if not pads.is_empty() else _front_pads[id]
	if _layout_wv >= 4:
		# Il testo completo è nel pannello; sul pad un glifo non può
		# sporgere in strada né coprire lo slot adiacente.
		var marker := pad.position + Vector2(2, 2)
		c.draw_rect(Rect2(marker, Vector2(10, 14)), MapData.COL["bg"])
		c.draw_rect(Rect2(marker + Vector2(4, 2), Vector2(2, 6)), accent)
		c.draw_rect(Rect2(marker + Vector2(4, 10), Vector2(2, 2)), accent)
		return
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var badge := machine_alert_rect(pad, lot, text_size)
	c.draw_rect(Rect2(badge.position + Vector2(1, 2), badge.size), Color(0.039, 0.055, 0.086, 0.45))
	c.draw_rect(badge, MapData.COL["bg"])
	c.draw_rect(badge, accent, false, 1.0)
	c.draw_rect(Rect2(badge.position + Vector2(6, 4), Vector2(2, 6)), accent)
	c.draw_rect(Rect2(badge.position + Vector2(6, 11), Vector2(2, 2)), accent)
	c.draw_string(font, badge.position + Vector2(12, 13), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, accent)


func _draw_citizens(c: CanvasItem, view: Rect2) -> void:
	# Densità legata al ritmo città (issue #18): con transito noto ogni
	# passante è visibile con probabilità crowd_visible(seme, quota del suo
	# quartiere); senza dati di transito la folla è tutta visibile (comportamento
	# storico).
	var close := close_detail(camera.zoom.x)
	for ct in _citizens:
		var center: Vector2 = ct["pos"]
		if not view.has_point(center):
			continue
		if _traffic_peak > 0.0:
			var share := float(_traffic_by_id.get(String(ct.get("district", "")), 0)) / _traffic_peak
			if not crowd_visible(float(ct.get("crowd_seed", 0.0)), share):
				continue
		# Issue #66: foglio premium 8 archetipi × 4 fotogrammi di camminata.
		# L'archetipo è fisso per passante (issue #41: niente lampeggio tra
		# celle); il fotogramma deriva dalla distanza percorsa sulla corsia +
		# offset individuale: pura vista, la simulazione non cambia. Ombra e
		# bob sono cotti nel foglio (niente alone disegnato a parte).
		var frame := citizen_walk_frame(float(ct["s"]), float(ct["walk_offset"]))
		var source := Rect2(citizen_cell_origin(int(ct.get("variant", 0)), frame), CITIZEN_CELL_SIZE)
		c.draw_texture_rect_region(CITIZEN_SHEET, Rect2(center - CITIZEN_DRAW_SIZE / 2.0, CITIZEN_DRAW_SIZE), source)
		if _rain_enabled and int(ct["umbrella"]) >= 0:
			_draw_umbrella(c, center.floor(), UMBRELLA_COLORS[int(ct["umbrella"])], close)


func _draw_umbrella(c: CanvasItem, p: Vector2, col: Color, close: bool) -> void:
	if not close:
		c.draw_rect(Rect2(p + Vector2(-4, -7), Vector2(8, 3)), col)
		return
	c.draw_rect(Rect2(p + Vector2(0, -5), Vector2(1, 6)), Color("#263341"))
	c.draw_rect(Rect2(p + Vector2(-5, -6), Vector2(10, 2)), col.darkened(0.20))
	c.draw_rect(Rect2(p + Vector2(-4, -7), Vector2(8, 2)), col)
	c.draw_rect(Rect2(p + Vector2(-2, -8), Vector2(4, 1)), col.lightened(0.22))


# Overlay di stato del quartiere (lucchetto / concessione scaduta): è
# informazione, non etichetta — viene disegnato per ogni lotto in vista a
# QUALSIASI zoom (issue #62: la LOD dei nomi può saltare i cartelli, il
# lucchetto mai). Il parco non ha più un corpo a cui applicare l'overlay
# rettangolare; conserva comunque il lucchetto nel badge.
func _draw_district_status(c: CanvasItem, d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var loc: Dictionary = _location_of(String(d["id"]))
	var locked := loc.is_empty() or not bool(loc["unlocked"])
	var expired := not locked and bool(loc["concessione"]["scaduta"])
	if _layout_wv >= 4:
		var visual: Dictionary = _district_visuals[d["id"]]
		if locked or expired:
			var area: Rect2 = visual["body"]
			c.draw_rect(_fit_building(area), Color8(150, 40, 30, 120) if expired else Color8(26, 30, 40, 56))
			var label: Rect2 = visual["label"]
			_draw_district_marker(c, label.position + Vector2(1, 3), locked)
		return
	if locked and d["id"] != "park":
		# Overlay scuro
		if _layout_wv >= 2:
			c.draw_rect(_fit_building(compact_footprint(lot, String(d["id"]))), Color8(26, 30, 40, 56))
		else:
			c.draw_rect(lot, MapData.COL["locked"])
	elif expired:
		# Concessione scaduta: overlay rosso, distributore sospeso
		c.draw_rect(compact_footprint(lot, String(d["id"])) if _layout_wv >= 2 else lot, Color8(150, 40, 30, 120))


# Nomi dei quartieri con LOD e anti-collisione (issue #62): con 72 lotti la
# vista città non può mostrare tutto senza caos. Sotto la soglia di
# leggibilità restano i soli quartieri SBLOCCATI (i bloccati conservano
# l'overlay scuro di _draw_district_status); a zoom medio e oltre tutti i
# nomi in vista, con placement greedy: i cartelli sovrapposti vengono
# saltati, priorità agli sbloccati e a chi è più vicino alla camera
# (deterministico: a parità, ordine del layout).
const LABEL_LOD_ZOOM := 0.24


# Cartelli v4: un'unica risoluzione di collisione per attività e sedi.
# In panoramica entrano solo le attività aperte, le sedi proprie e il
# lotto puntato. A zoom medio si aggiungono i nomi che stanno sul retro.
func _draw_names_v4(c: CanvasItem, view: Rect2) -> void:
	var candidates: Array[Dictionary] = []
	var zoom := camera.zoom.x
	for d: Dictionary in _layout["districts"]:
		var id := String(d["id"])
		var loc := _location_of(id)
		var active := not loc.is_empty() and bool(loc["unlocked"])
		var anchor: Rect2 = _district_visuals[id]["label"]
		if view.intersects(_tile_rect(d["rect"])):
			candidates.append({"id": id, "name": d["name"], "color": d["color"],
				"anchor": anchor, "active": active, "marker": not active or bool(loc["concessione"]["scaduta"])})
	for site: Dictionary in _layout["hq_sites"]:
		var lot := _tile_rect(site["rect"])
		if view.intersects(lot):
			var id := String(site["id"])
			var owned := _decor_hq_sites.has(id)
			var rear: Rect2 = _decor_hq_sites[id]["rear"] if owned else lot
			candidates.append({"id": id, "name": site["name"], "color": hq_col(id),
				"anchor": Rect2(rear.position + Vector2(3, 3), Vector2(rear.size.x - 6, 40)),
				"active": owned, "marker": false})
	var hovered := String(_hover.get("id", ""))
	var font := ThemeDB.fallback_font
	var zoom_font := clampi(ceili(11.0 / zoom), 12, 72)
	var placed: Array[Rect2] = []
	# Tre passaggi mantengono l'ordine stabile e danno priorità all'hover.
	for priority in range(3):
		for item in candidates:
			var pointed: bool = item["id"] == hovered
			var active: bool = item["active"]
			if (0 if pointed else (1 if active else 2)) != priority or (priority == 2 and zoom < 0.36):
				continue
			var anchor: Rect2 = item["anchor"]
			var expanded := pointed or (active and anchor.size.x * zoom < 46.0)
			var size := zoom_font
			if not expanded:
				while size > 12 and font.get_height(size) + 6.0 > anchor.size.y:
					size -= 1
				if size * zoom < 8.0 or font.get_height(size) + 6.0 > anchor.size.y:
					continue
			var h := font.get_height(size) + 6.0
			var available := minf(160.0 / zoom, view.size.x - 8.0) if expanded else anchor.size.x
			if item["marker"] and not expanded:
				# Il glifo di stato è già sul lotto; il cartello gli lascia spazio.
				anchor.position.x += 14.0
				available -= 14.0
			if not expanded:
				anchor.size.x = available
			var label := String(item["name"])
			var text_w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			if text_w > available - 10.0:
				if not expanded and available * zoom < 30.0:
					continue
				label = _shorten_label(font, label, size, available - 10.0)
				if label.length() < 3 and not expanded:
					continue
				text_w = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			var w := text_w + 10.0
			var bounds := Rect2(Vector2(anchor.get_center().x - w / 2.0, anchor.position.y), Vector2(w, h))
			if expanded:
				var visible := view.intersection(Rect2(0, 0, _layout_world_w(), _layout_world_h())).grow(-3.0)
				if w > visible.size.x or h > visible.size.y:
					continue
				bounds.position = bounds.position.clamp(visible.position, visible.end - bounds.size)
			if placed.any(func(other: Rect2) -> bool: return other.intersects(bounds.grow(3))):
				continue
			placed.append(bounds)
			var ink: Color = item["color"]
			c.draw_rect(bounds, Color("#152131ed"))
			c.draw_rect(bounds, ink.lightened(0.24), false, 1.0)
			c.draw_string(font, bounds.position + Vector2(5.0, 3.0 + font.get_ascent(size)),
					label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, MapData.COL["text"])


static func _shorten_label(font: Font, text: String, size: int, max_width: float) -> String:
	var label := text
	while not label.is_empty() and font.get_string_size(label + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_width:
		label = label.left(-1)
	return label + "…"


func _draw_district_names(c: CanvasItem, view: Rect2) -> void:
	var zoom := camera.zoom.x
	var cands: Array = []
	var idx := 0
	for d in _layout["districts"]:
		var lot := _tile_rect(d["rect"])
		if view.intersects(lot):
			var loc: Dictionary = _location_of(String(d["id"]))
			var unlocked := not loc.is_empty() and bool(loc["unlocked"])
			if zoom >= LABEL_LOD_ZOOM or unlocked:
				cands.append({"d": d, "lot": lot, "pri": 0 if unlocked else 1,
						"dist": lot.get_center().distance_squared_to(camera.position),
						"idx": idx})
		idx += 1
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["pri"]) != int(b["pri"]):
			return int(a["pri"]) < int(b["pri"])
		if float(a["dist"]) != float(b["dist"]):
			return float(a["dist"]) < float(b["dist"])
		return int(a["idx"]) < int(b["idx"]))
	var placed: Array = []
	for entry: Dictionary in cands:
		var lot: Rect2 = entry["lot"]
		# Il cartello resta dentro la larghezza del lotto (il nome viene
		# troncato); la scatola di collisione è più grande per coprire anche
		# insegna, marker e tag canone.
		var plate := Rect2(lot.get_center().x - lot.size.x / 2.0 - 8.0,
				lot.position.y - 6.0, lot.size.x + 16.0, 104.0)
		var collides := false
		for p in placed:
			if plate.intersects(p):
				collides = true
				break
		if collides:
			continue
		placed.append(plate)
		_draw_district_label(c, entry["d"])


func _draw_district_label(c: CanvasItem, d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var id := String(d["id"])
	var loc: Dictionary = _location_of(id)
	var col: Color = d["color"]
	var font: Font = ThemeDB.fallback_font
	var label := str(d["name"])
	var locked := loc.is_empty() or not bool(loc["unlocked"])
	var expired := not locked and bool(loc["concessione"]["scaduta"])
	var label_font := 13
	var show_sign := DISTRICT_SIGN_FRAMES.has(d["id"]) or _layout_wv >= 2
	var sign_width := DISTRICT_SIGN_SIZE.x + 4.0
	var marker_width := 16.0 if locked or expired else 0.0
	if _layout_wv >= 2:
		# Nei lotti più stretti il tetto è già l'icona. Lo spazio dell'insegna
		# viene lasciato al nome e al solo indicatore della concessione.
		show_sign = lot.size.x * camera.zoom.x >= 90.0
		label_font = clampi(ceili(12.0 / camera.zoom.x), 12, 42)
		var max_width := lot.size.x - marker_width - (sign_width if show_sign else 0.0) - 12.0
		if font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, label_font).x > max_width:
			while label.length() > 1 and font.get_string_size(label + "…", HORIZONTAL_ALIGNMENT_CENTER, -1, label_font).x > max_width:
				label = label.substr(0, label.length() - 1)
			label += "…"
	var size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, label_font)
	# Nei lotti sotto il viale il pad occupa il bordo superiore: separa
	# insegna e distributore/slot, senza spostare l'area cliccabile.
	var label_y := lot.position.y
	var front: Rect2 = _front_pads[id]
	if not locked and front.position.y == lot.position.y:
		label_y += 40.0
	var label_baseline := label_y + 22.0 + maxf(float(label_font - 13), 0.0) * 0.45
	var pos := Vector2(lot.get_center().x - (size.x + marker_width) / 2.0, label_baseline)
	if _layout_wv >= 2:
		var badge_w := size.x + marker_width + (sign_width if show_sign else 0.0) + 10.0
		var badge_h := maxf(DISTRICT_SIGN_SIZE.y + 4.0, size.y + 5.0)
		var badge := Rect2(lot.get_center().x - badge_w / 2.0,
				minf(label_y + 2.0, label_baseline - font.get_ascent(label_font) - 2.0),
				badge_w, badge_h)
		c.draw_style_box(_name_plates[col], badge)
	# Insegna del quartiere: sheet per i sei legacy, disegnata in codice per
	# la città espansa (stesso stile: tabellone scuro, bordo
	# colorato, icona a pixel).
	var sign_pos := Vector2.ZERO
	if show_sign:
		pos.x += (DISTRICT_SIGN_SIZE.x + 4.0) / 2.0
		sign_pos = Vector2(pos.x - DISTRICT_SIGN_SIZE.x - 4.0, label_y + 5.0)
		if DISTRICT_SIGN_FRAMES.has(d["id"]):
			var frame: int = DISTRICT_SIGN_FRAMES[d["id"]]
			var source := Rect2(Vector2(frame * DISTRICT_SIGN_CELL_SIZE.x, 0), DISTRICT_SIGN_CELL_SIZE)
			c.draw_texture_rect_region(DISTRICT_SIGN_SHEET, Rect2(sign_pos, DISTRICT_SIGN_SIZE), source)
		else:
			_draw_procedural_sign(c, String(d["id"]), sign_pos, col)
		# Insegna illuminata di notte (issue #18): alone del colore del
		# quartiere sopra la tinta serale, alpha proporzionale alla notte.
		if _sign_lights_enabled and _day_minute > 1000:
			var night := smoothstep(1050.0, 1340.0, float(_day_minute - light_delay(id.hash())))
			if night > 0.01:
				c.draw_rect(Rect2(sign_pos - Vector2(3, 3), DISTRICT_SIGN_SIZE + Vector2(6, 6)),
						Color(col.r, col.g, col.b, 0.22 * night))
	if locked or expired:
		_draw_district_marker(c, (pos + Vector2(0, -11)).floor(), locked)
		pos.x += marker_width
	# ombra del testo
	c.draw_string(font, pos + Vector2(1.0, 1.0), label, HORIZONTAL_ALIGNMENT_CENTER, -1, label_font, Color(0.039, 0.055, 0.086, 0.6))
	c.draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, -1, label_font, MapData.COL["text"])
	# Tratto sotto il nome: non ruba spazio al lucchetto, al canone o ai LED.
	if _prestige_scores.has(d["id"]):
		var mark := Rect2(Vector2(pos.x + size.x - 12.0, label_baseline + 4.0).floor(), Vector2(12, 4))
		c.draw_rect(mark.grow(1), Color8(22, 26, 34))
		c.draw_rect(mark, prestige_tint(float(_prestige_scores[d["id"]])))
	# Tag canone: concessioni pubbliche attive
	if not locked and not expired and String(loc["tipo"]) == "pubblico":
		var tag := "€%.0f/giorno" % float(loc["concessione"]["canone"])
		var tsize: Vector2 = font.get_string_size(tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		var tpos := Vector2(pos.x + (size.x - tsize.x) / 2.0, label_baseline + 16.0)
		c.draw_string(font, tpos + Vector2(1.0, 1.0), tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0.039, 0.055, 0.086, 0.6))
		c.draw_string(font, tpos, tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10, MapData.COL["highlight"])


# Insegna procedurale (v0.8.0): tabellone scuro 24×24 con bordo del colore
# del quartiere e icona a pixel per id — stesso linguaggio visivo di
# insegne.png (che copre solo i sei quartieri legacy).
func _draw_procedural_sign(c: CanvasItem, id: String, p: Vector2, col: Color) -> void:
	c.draw_rect(Rect2(p, DISTRICT_SIGN_SIZE), Color8(24, 30, 44))
	c.draw_rect(Rect2(p, DISTRICT_SIGN_SIZE), col.darkened(0.25), false, 1.0)
	var q := p + Vector2(12, 12)
	var white := Color8(240, 240, 235)
	match id:
		"supermarket":
			# Carrello: cestino + ruote.
			c.draw_rect(Rect2(q + Vector2(-5, -4), Vector2(10, 5)), white, false, 1.0)
			c.draw_rect(Rect2(q + Vector2(-4, -3), Vector2(8, 3)), col.lightened(0.2))
			c.draw_rect(Rect2(q + Vector2(-4, 2), Vector2(2, 2)), white)
			c.draw_rect(Rect2(q + Vector2(2, 2), Vector2(2, 2)), white)
		"stadium":
			# Spazio verde con linea mediana.
			c.draw_rect(Rect2(q + Vector2(-6, -4), Vector2(12, 8)), Color8(58, 140, 90))
			c.draw_rect(Rect2(q + Vector2(-0.5, -4), Vector2(1, 8)), white)
			c.draw_rect(Rect2(q + Vector2(-6, -4), Vector2(12, 8)), white, false, 1.0)
		"university":
			# Berretto da laurea + nappina.
			c.draw_rect(Rect2(q + Vector2(-5, -3), Vector2(10, 3)), white)
			c.draw_rect(Rect2(q + Vector2(-3, 0), Vector2(6, 3)), Color8(200, 200, 205))
			c.draw_rect(Rect2(q + Vector2(4, -1), Vector2(1, 4)), col.lightened(0.3))
		"factory":
			# Ciminiera + fumo.
			c.draw_rect(Rect2(q + Vector2(-2, -5), Vector2(4, 10)), Color8(200, 202, 208))
			c.draw_rect(Rect2(q + Vector2(-2, -5), Vector2(4, 2)), Color8(120, 122, 128))
			c.draw_rect(Rect2(q + Vector2(3, -5), Vector2(2, 2)), Color8(176, 180, 188))
			c.draw_rect(Rect2(q + Vector2(5, -7), Vector2(2, 2)), Color8(176, 180, 188))
		"mall":
			# Borsa della spesa con manico.
			c.draw_rect(Rect2(q + Vector2(-4, -2), Vector2(8, 7)), col.lightened(0.15))
			c.draw_rect(Rect2(q + Vector2(-2, -4), Vector2(4, 2)), white, false, 1.0)
		"bus_terminal":
			# Bus: corpo + finestrone + ruote.
			c.draw_rect(Rect2(q + Vector2(-6, -4), Vector2(12, 7)), white)
			c.draw_rect(Rect2(q + Vector2(-5, -3), Vector2(10, 3)), col.darkened(0.1))
			c.draw_rect(Rect2(q + Vector2(-4, 3), Vector2(2, 2)), Color8(40, 42, 48))
			c.draw_rect(Rect2(q + Vector2(2, 3), Vector2(2, 2)), Color8(40, 42, 48))
		"metro", "harbor", "bike_shop", "tram_depot":
			# Mobilità: due chevron sul corridoio.
			for y in [-4, 2]:
				c.draw_line(q + Vector2(-4, y + 3), q + Vector2(0, y), white, 2)
				c.draw_line(q + Vector2(0, y), q + Vector2(4, y + 3), white, 2)
		# Issue #62 (world v3): svago delle nuove fasce.
		"theater", "gallery", "planetarium", "nightclub", "observatory", "live_club", "arcade", "bowling", "skate_park":
			# Spettacoli e cultura: una stella a pixel.
			c.draw_rect(Rect2(q - Vector2(1, 6), Vector2(2, 12)), white)
			c.draw_rect(Rect2(q - Vector2(6, 1), Vector2(12, 2)), white)
			c.draw_rect(Rect2(q - Vector2(3, 3), Vector2(6, 6)), col.lightened(0.35))
		# Issue #62 (world v3): istituzioni, uffici e cultura delle nuove fasce.
		"council", "academy", "research", "courthouse", "convention", "tech_hub", "community_center", "business_park", "data_center", "media_library", "high_school", "kindergarten", "science_museum":
			# Istituzioni e uffici: facciata con due finestre.
			c.draw_rect(Rect2(q - Vector2(6, 4), Vector2(12, 9)), col.lightened(0.3))
			c.draw_rect(Rect2(q - Vector2(4, 2), Vector2(3, 3)), white)
			c.draw_rect(Rect2(q + Vector2(1, -2), Vector2(3, 3)), white)
		"pharmacy", "florist", "botanical", "spa", "dental_clinic", "veterinary":
			c.draw_rect(Rect2(q - Vector2(1, 5), Vector2(2, 10)), white)
			c.draw_rect(Rect2(q - Vector2(5, 1), Vector2(10, 2)), col.lightened(0.4))
		# Issue #62 (world v3): botteghe e locali delle nuove fasce.
		"pizzeria", "fish_market", "brewery", "lido", "ice_rink", "food_hall", "bookstore", "electronics", "print_shop", "hostel":
			# Locali e svago: insegna a tendone.
			c.draw_rect(Rect2(q - Vector2(6, 4), Vector2(12, 8)), white, false, 1)
			c.draw_rect(Rect2(q - Vector2(6, 4), Vector2(12, 3)), col.lightened(0.35))
		"aquarium", "water_park", "marina":
			# Issue #62 (world v3): acque — due onde.
			for y in [-2, 3]:
				c.draw_line(q + Vector2(-6, y), q + Vector2(-2, y - 2), white, 2)
				c.draw_line(q + Vector2(-2, y - 2), q + Vector2(2, y), white, 2)
				c.draw_line(q + Vector2(2, y), q + Vector2(6, y - 2), white, 2)
		"airport", "logistics_hub", "solar_farm":
			# Issue #62 (world v3): logistica e industriale — container + trave.
			c.draw_rect(Rect2(q - Vector2(6, 0), Vector2(12, 5)), col.lightened(0.3))
			c.draw_rect(Rect2(q - Vector2(6, 0), Vector2(12, 5)), white, false, 1)
			c.draw_line(q + Vector2(-6, -4), q + Vector2(6, -4), white, 2)
			c.draw_line(q + Vector2(0, -4), q + Vector2(0, 0), white, 2)


func _draw_district_marker(c: CanvasItem, p: Vector2, locked: bool) -> void:
	# Glifi disegnati a pixel: non dipendono dalle emoji installate.
	var ink := MapData.COL["highlight"] if locked else Color8(255, 142, 128)
	if locked:
		c.draw_rect(Rect2(p + Vector2(2, 0), Vector2(7, 7)), ink, false, 1.0)
		c.draw_rect(Rect2(p + Vector2(0, 5), Vector2(11, 7)), ink)
		c.draw_rect(Rect2(p + Vector2(5, 7), Vector2(1, 3)), Color8(38, 28, 22))
	else:
		c.draw_rect(Rect2(p + Vector2(1, 0), Vector2(9, 12)), ink, false, 1.0)
		c.draw_rect(Rect2(p + Vector2(5, 2), Vector2(1, 5)), ink)
		c.draw_rect(Rect2(p + Vector2(5, 9), Vector2(1, 1)), ink)


# --- Lotti sede (v2): disponibilità + capannoni -----------------------------

# Geometria statica per lotto; ridisegna il suolo solo per acquisti, vendite,
# trasferimenti e potenziamenti. I furgoni sono sul layer animato.
func _update_hq_details() -> bool:
	var geometry_changed := false
	for site: Dictionary in _layout.get("hq_sites", []):
		var id := String(site["id"])
		var offer: Dictionary = game.hq_offer(id)
		var level := int(offer.get("level", 0))
		if level == 0:
			geometry_changed = _decor_hq_sites.erase(id) or geometry_changed
			continue
		var vans := int(offer["resources"]["vehicles"])
		if _decor_hq_sites.has(id) and _decor_hq_sites[id]["level"] == level:
			_decor_hq_sites[id]["vans"] = vans
			continue
		geometry_changed = true
		var lot := _tile_rect(site["rect"])
		var pad := _tile_rect(MapData.pad_for_in(_layout, site))
		var face := _road_face(lot, pad)
		var parking := PackedVector2Array()
		var side := -1.0 if face == Vector2.LEFT else 1.0
		for i in int(offer["capacity"]["vehicles"]):
			@warning_ignore("integer_division")
			parking.append(Vector2(lot.get_center().x - side * (60.0 - 20.0 * (i / 3)),
				lot.position.y + 45.0 + 14.0 * (i % 3)))
		var rear := lot
		if _layout_wv >= 4:
			rear = _lot_rear(lot, face, 32.0)
			var edge := lot.get_center() + lot.size * face * 0.5
			var along := face.orthogonal()
			for i in range(parking.size()):
				@warning_ignore("integer_division")
				var offset := 25.0 + 17.0 * (i / 2)
				parking[i] = edge - face * 16.0 + along * offset * (-1 if i % 2 == 0 else 1)
		_decor_hq_sites[id] = {"lot": lot, "face": face, "accent": hq_col(id),
			"access": lot.get_center() + lot.size * face * 0.5,
			"parking": parking, "level": level, "vans": vans, "rear": rear}
	return geometry_changed


func _draw_hq_ground(c: CanvasItem) -> void:
	for site: Dictionary in _layout.get("hq_sites", []):
		var lot := _tile_rect(site["rect"])
		var id := String(site["id"])
		var accent: Color = HQ_COLS.get(id, MapData.COL["highlight"])
		if _decor_hq_sites.has(id):
			var decor: Dictionary = _decor_hq_sites[id]
			var face: Vector2 = decor["face"]
			_draw_hq_building(c, decor)
			for p: Vector2 in decor["parking"]:
				var stall_size := Vector2(16, 11) if _layout_wv >= 4 else Vector2(18, 12)
				var stall := Rect2(p - stall_size / 2.0, stall_size)
				c.draw_style_box(_rounded_box(MapData.COL["road_light"], 3, STREET_PAINT.darkened(0.26), 1), stall)
			_draw_hq_fence(c, lot.grow(-5.0), face, accent)
			var sign := _hq_company_sign(lot, face)
			c.draw_style_box(_rounded_box(STREET_METAL, 4), Rect2(sign - Vector2(12, 6), Vector2(24, 12)))
			c.draw_line(sign - Vector2(8, 0), sign + Vector2(8, 0), accent, 4, true)
		else:
			_draw_hq_available(c, lot, accent)


func _draw_hq_fence(c: CanvasItem, r: Rect2, face: Vector2, accent: Color) -> void:
	var center := r.get_center()
	for i in range(4):
		var normal := Vector2.UP.rotated(float(i) * PI * 0.5).round()
		var along := Vector2(-normal.y, normal.x)
		var edge := center + r.size * normal * 0.5
		var half := absf(r.size.dot(along)) * 0.5
		var a := edge - along * half
		var b := edge + along * half
		if normal == face:
			var gate_a := edge - along * 15.0
			var gate_b := edge + along * 15.0
			c.draw_line(a, gate_a, STREET_METAL, 2.5, true)
			c.draw_line(gate_b, b, STREET_METAL, 2.5, true)
			c.draw_circle(gate_a, 3.5, accent, true, -1, true)
			c.draw_circle(gate_b, 3.5, accent, true, -1, true)
			c.draw_line(gate_a, gate_a - normal * 9.0, accent, 2.0, true)
			c.draw_line(gate_b, gate_b - normal * 9.0, accent, 2.0, true)
		else:
			c.draw_line(a, b, STREET_METAL, 2.5, true)
		c.draw_circle(a, 2.75, STREET_METAL, true, -1, true)


func _hq_company_sign(lot: Rect2, face: Vector2) -> Vector2:
	if _layout_wv >= 4:
		var rear := _lot_rear(lot, face, 32.0)
		return Vector2(rear.get_center().x, rear.end.y - 14.0)
	return Vector2(lot.get_center().x, lot.end.y - 14.0) if face != Vector2.DOWN \
			else Vector2(lot.end.x - 27.0, lot.end.y - 14.0)


func _draw_hq_fx(c: CanvasItem) -> void:
	var night := time_tint_alpha(_day_minute) / 0.42
	for id in _decor_hq_sites:
		var decor: Dictionary = _decor_hq_sites[id]
		var parking: PackedVector2Array = decor["parking"]
		var accent: Color = decor["accent"]
		var count := hq_van_count(int(decor["vans"]), parking.size())
		for i in range(count):
			# Issue #61: livery 1 = «furgone città» tintato con l'accento HQ.
			_draw_van(c, parking[i], accent, 0.75 if _layout_wv >= 4 else 0.85, 1)
		if _sign_lights_enabled and night >= 0.08:
			var sign := _hq_company_sign(decor["lot"], decor["face"])
			_draw_warm_light(c, sign - Vector2(20, 0), night)
			_draw_warm_light(c, sign + Vector2(20, 0), night)
			c.draw_line(sign - Vector2(8, 0), sign + Vector2(8, 0), Color(accent.lightened(0.50), night), 4, true)
	if _layout_wv >= 4:
		return
	for site: Dictionary in _layout.get("hq_sites", []):
		var id := String(site["id"])
		var level := int(_decor_hq_sites[id]["level"]) if _decor_hq_sites.has(id) else 0
		_draw_hq_label(c, _tile_rect(site["rect"]), id, level)


# Lotto libero: terreno compatto scuro + bordo tratteggiato giallo (stesso
# linguaggio del pad "piazza qui" dei quartieri) + punteruoli agli angoli +
# cartello 24×24 con furgone, pronto a costruire.
func _draw_hq_available(c: CanvasItem, lot: Rect2, accent: Color) -> void:
	# Piastra di calcestruzzo «pronta a costruire» (guida §1: #A7ADB6) con
	# ombra morbida blu-notte e bordo arrotondato dell'accento del lotto.
	var sh: Color = MapData.COL["shadow"]
	var plate := lot.grow(-4.0) if _layout_wv >= 4 else lot
	c.draw_style_box(_rounded_box(Color8(167, 173, 182).darkened(0.10), 4.0, accent.darkened(0.45), 1,
			4, Color(sh.r, sh.g, sh.b, 0.22)), plate)
	_draw_dashed_border(c, lot.grow(-2.0), MapData.COL["highlight"], 8.0, 6.0, 2.0)
	# Punteruoli 5×5 agli angoli: marcano il lotto come edificabile.
	var stake := MapData.COL["highlight"]
	c.draw_rect(Rect2(lot.position, Vector2(5, 5)), stake)
	c.draw_rect(Rect2(lot.position + Vector2(lot.size.x - 5, 0), Vector2(5, 5)), stake)
	c.draw_rect(Rect2(lot.position + Vector2(0, lot.size.y - 5), Vector2(5, 5)), stake)
	c.draw_rect(Rect2(lot.end - Vector2(5, 5), Vector2(5, 5)), stake)
	# Cartello con furgone al centro del lotto (piatto arrotondato moderno).
	var sign_pos := lot.get_center() + Vector2(-12.0, -18.0)
	c.draw_style_box(_rounded_box(MapData.COL["bg"], 3.0, accent.darkened(0.10), 1,
			3, Color(sh.r, sh.g, sh.b, 0.25)), Rect2(sign_pos, Vector2(24, 24)))
	# Issue #61: livery 1 = «furgone città» tintato con l'accento del lotto.
	_draw_van(c, sign_pos + Vector2(12, 12), accent, 1.0, 1)


static func hq_level_frame(level: int) -> Rect2:
	return Rect2(Vector2(float(clampi(level, 1, GameData.HQ_MAX_LEVEL) - 1) * BUILDING_CELL.x, 0), BUILDING_CELL)


func _draw_hq_building(c: CanvasItem, decor: Dictionary) -> void:
	var lot: Rect2 = decor["lot"]
	var accent: Color = decor["accent"]
	c.draw_style_box(_rounded_box(Color8(167, 173, 182).darkened(0.22), 3.0, accent.darkened(0.40), 1), lot.grow(-2.0))
	var center := lot.get_center() + Vector2(-13.0 if decor["face"] == Vector2.LEFT else 13.0, 6.0)
	var body := Rect2(center - Vector2(36, 36), Vector2(72, 72))
	if _layout_wv >= 4:
		var rear: Rect2 = decor["rear"]
		body = _fit_building(rear.grow(-7), 72)
	_draw_site_yard(c, body, decor["access"])
	c.draw_texture_rect_region(HQ_ATLAS, _fit_building(body), hq_level_frame(int(decor["level"])))


# Etichetta del lotto: nome sopra il lotto (font adattivo allo zoom come le
# insegne dei quartieri) + tag "Disponibile" se il lotto non è posseduto.
func _draw_hq_label(c: CanvasItem, lot: Rect2, sid: String, level: int) -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size := clampi(ceili(12.0 / camera.zoom.x), 12, 42)
	var label := str(_hq_site_name(sid))
	var max_width := lot.size.x - 40.0
	if font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x > max_width:
		while label.length() > 1 and font.get_string_size(label + "…", HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x > max_width:
			label = label.substr(0, label.length() - 1)
		label += "…"
	var label_baseline := lot.position.y + 22.0 + maxf(float(font_size - 13), 0.0) * 0.45
	var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pos := Vector2(lot.get_center().x - label_width / 2.0, label_baseline)
	c.draw_string(font, pos + Vector2(1.0, 1.0), label, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color(0.039, 0.055, 0.086, 0.6))
	c.draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, MapData.COL["text"])
	var tag := "Liv. %d" % level if level > 0 else "Disponibile"
	var tag_size := clampi(font_size - 2, 10, 28) if level > 0 else 10
	var tag_width := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_CENTER, -1, tag_size).x
	var tpos := Vector2(lot.get_center().x - tag_width / 2.0, label_baseline + tag_size + 5.0)
	c.draw_string(font, tpos + Vector2.ONE, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_size, Color(0.039, 0.055, 0.086, 0.8))
	c.draw_string(font, tpos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_size, MapData.COL["highlight"])


# Nome del lotto sede dai cataloghi MapData (nessuna dipendenza dall'economia):
# prima i 8 lotti v2, poi i 4 nuovi di world v3 (issue #62).
func _hq_site_name(sid: String) -> String:
	for site in MapData.HQ_SITES_V2:
		if String(site["id"]) == sid:
			return String(site["name"])
	for site in MapData.HQ_SITES_V3_NEW:
		if String(site["id"]) == sid:
			return String(site["name"])
	return sid


# Bordo tratteggiato 8-bit: segmenti da dash_px con gap di gap_px, spesso
# thick_px (stile insegna/pad: niente tratti morbidi, solo pixel).
func _draw_dashed_border(c: CanvasItem, r: Rect2, col: Color, dash_px: float, gap_px: float, thick_px: float) -> void:
	var x := r.position.x
	while x < r.end.x:
		var seg := minf(dash_px, r.end.x - x)
		c.draw_line(Vector2(x, r.position.y), Vector2(x + seg, r.position.y), col, thick_px)
		c.draw_line(Vector2(x, r.end.y), Vector2(x + seg, r.end.y), col, thick_px)
		x += dash_px + gap_px
	var y := r.position.y
	while y < r.end.y:
		var seg := minf(dash_px, r.end.y - y)
		c.draw_line(Vector2(r.position.x, y), Vector2(r.position.x, y + seg), col, thick_px)
		c.draw_line(Vector2(r.end.x, y), Vector2(r.end.x, y + seg), col, thick_px)
		y += dash_px + gap_px


# Furgone premium (issue #61, punto = centro): cella 48×80 del foglio
# veicoli_premium_esteso.png ruotata di +90° (nel sheet il furgone guarda a NORD,
# qui procede verso DESTRA come il furgone 8-bit storico: cabina a +x).
# Ombra e dettagli cotti nel foglio. `livery`: 0 = cella 5 «furgone consegna
# VT» senza tinta (default: fermata e percorso consegne), 1 = cella 4
# «furgone città» tinta con l'accento del lotto sede (parcheggi HQ e
# cartello 24×24). `scale` ingrandisce il veicolo a zoom basso senza alterare
# i cartelli 24×24 dei lotti sede (che usano il default 1.0).
func _draw_van(c: CanvasItem, p: Vector2, accent: Color, scale: float = 1.0, livery: int = 0, angle := 0.0) -> void:
	var s := maxf(scale, 0.1)
	var cell := 4 if livery == 1 else 5
	var source := Rect2(Vector2(cell * VEHICLE_CELL_SIZE.x, 0), VEHICLE_CELL_SIZE)
	var size := VAN_DRAW_SIZE * s
	var mod: Color = accent if livery == 1 else Color(1.0, 1.0, 1.0)
	c.draw_set_transform(p, PI / 2.0 + angle)
	c.draw_texture_rect_region(VEHICLE_SHEET, Rect2(-size / 2.0, size), source, mod)
	c.draw_set_transform(Vector2.ZERO)
	var night := window_light(_day_minute, true)
	if night > 0.1 and close_detail(camera.zoom.x):
		# Fari e luci stop in spazio mondo (il furgone guarda a destra).
		c.draw_line(p + Vector2(7, 0).rotated(angle) * s, p + Vector2(17, 0).rotated(angle) * s,
			Color(WINDOW_WARM, 0.28 * night), 5.0 * s, true)
		c.draw_line(p + Vector2(-8, -2).rotated(angle) * s, p + Vector2(-8, 2).rotated(angle) * s,
			Color(SIGNAL_RED, night), 1.5 * s, true)


# --- Furgone delle consegne: disegno nel layer fx ----------------------------
# Percorso tratteggiato giallo (tratto già fatto più tenue, resto luminoso con
# contorno scuro) + furgone interpolato lungo la polilinea. Nessuna guard di
# zoom: il percorso resta leggibile anche nella vista città.

func _draw_delivery(c: CanvasItem) -> void:
	if _delivery_points.size() < 2 or _delivery_total_len <= 0.0:
		return
	var done := _delivery_progress * _delivery_total_len
	var zoom := maxf(camera.zoom.x, 0.1) if camera != null else 1.0
	var dash := 8.0
	var gap := 6.0
	var width := clampf(2.4 / zoom, 2.0, 3.2)
	var passed := Color(MapData.COL["highlight"].r, MapData.COL["highlight"].g,
			MapData.COL["highlight"].b, 0.32)
	# Tratto già percorso: giallo tenue.
	_draw_dashed_polyline(c, 0.0, done, passed, dash, gap, width)
	# Tratto restante: ombra scura + giallo vivo, ben distinguibile sull'asfalto.
	if done < _delivery_total_len:
		_draw_dashed_polyline(c, done, _delivery_total_len, Color(0.039, 0.055, 0.086, 0.45),
				dash, gap, width + 2.0)
		_draw_dashed_polyline(c, done, _delivery_total_len, MapData.COL["highlight"],
				dash, gap, width)
	# Furgone: leggermente più grande a zoom basso, accento dalla palette HQ.
	var pos := _delivery_point_at(done)
	var vs := clampf(1.0 / zoom, 1.0, 1.6)
	var accent := _delivery_accent()
	var sh_d: Color = MapData.COL["shadow"]
	c.draw_rect(Rect2(pos + Vector2(2.0, 3.0) * vs, Vector2(16.0, 8.0) * vs),
			Color(sh_d.r, sh_d.g, sh_d.b, 0.42))
	_draw_van(c, pos, accent, vs)


# Accento del furgone: colore del lotto sede posseduto (palette HQ), con
# fallback sull'oro del lotto centrale, coerente con la tratteggiatura gialla.
func _delivery_accent(site_id := "") -> Color:
	return HQ_COLS.get(site_id, HQ_COLS["hq_centro"])


# Tratteggio 8-bit lungo la polilinea, limitato alle distanze cumulative
# [from_dist, to_dist] (px). I dash sono ancorati all'inizio del percorso e
# vengono tagliati agli angoli: il tratto segue sempre le strade reali.
func _draw_dashed_polyline(c: CanvasItem, from_dist: float, to_dist: float,
		col: Color, dash_px: float, gap_px: float, thick: float) -> void:
	if to_dist <= from_dist or _delivery_points.size() < 2:
		return
	var period := dash_px + gap_px
	var seg_start_dist := 0.0
	for i in range(_delivery_points.size() - 1):
		var seg_end_dist: float = _delivery_lengths[i + 1]
		var span := seg_end_dist - seg_start_dist
		if span > 0.0 and seg_end_dist >= from_dist and seg_start_dist <= to_dist:
			var a: Vector2 = _delivery_points[i]
			var b: Vector2 = _delivery_points[i + 1]
			var lo := maxf(from_dist, seg_start_dist)
			var hi := minf(to_dist, seg_end_dist)
			var d := floorf(lo / period) * period
			while d < hi:
				var ds := maxf(d, lo)
				var de := minf(d + dash_px, hi)
				if de > ds:
					var t0 := (ds - seg_start_dist) / span
					var t1 := (de - seg_start_dist) / span
					c.draw_line(a.lerp(b, t0), a.lerp(b, t1), col, thick, true)
				d += period
		seg_start_dist = seg_end_dist
