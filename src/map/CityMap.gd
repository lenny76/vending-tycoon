extends Node2D

# ---------------------------------------------------------------------------
# CityMap: renderizza la città 8-bit vista dall'alto e gestisce l'input.
# È una "vista" su GameState: si ridisegna a ogni game.changed (e ogni frame
# per i cittadini). Il layout ATTIVO (v0.5.0) deriva dal seme di partita:
# MapData.layout_for_seed(game.seed) — seme 0 = layout predefinito/legacy.
# Al cambio di seme (nuova partita / caricamento) corsie, quartieri, pad e
# passanti vengono ricostruiti; gli altri "changed" non toccano la mappa.
# Il click su un quartiere senza concessione valida viene inoltrato a Main
# (bando / accordo / rinnovo).
# I passanti decorativi camminano SOLO sulle strade del layout attivo: corsie
# assiali ricavate dalle strade (estremi + incroci), senza interpolazioni
# fuori strada.
# ---------------------------------------------------------------------------

signal machine_clicked(location_id: String)
signal district_clicked(location_id: String)

var game: Node
var camera: Camera2D

const CITIZEN_COUNT := 60
const ZOOM_MIN := 0.6
const ZOOM_MAX := 4.0
const DRAG_THRESHOLD := 6.0
const SWITCH_CHANCE := 0.4        # probabilità di cambiare strada a un incrocio
const SWITCH_COOLDOWN := 0.6      # s di attesa prima di un altro cambio (niente oscillazioni)
const LANE_MARGIN := 6.0          # i segmenti corsia restano dentro i bordi strada
const LANE_OFF := 9.0             # offset laterale massimo del passante dal centro strada
const MACHINE_SHEET := preload("res://assets/prototipi/distributore_tre_stati.png")
const MACHINE_FRAME_SIZE := Vector2(32, 32)
const DISTRICT_SIGN_SHEET := preload("res://assets/mappa/insegne.png")
const DISTRICT_SIGN_SIZE := Vector2(24, 24)
const DISTRICT_SIGN_FRAMES := {
	"station": 0, "office": 1, "hospital": 2, "park": 3, "school": 4, "gym": 5,
}
const CITIZEN_SHEET := preload("res://assets/mappa/passanti.png")
const CITIZEN_FRAME_SIZE := Vector2(8, 8)

# --- Helper puri di adattamento (v0.6.0) -------------------------------------
# Funzioni STATICHE e PURE (nessuna dipendenza da nodi live): verificabili
# headless con size arbitrari (vedi tools/test_interfaccia.gd). Lo stretch è
# DISABLED (project.godot): il viewport coincide con la size della finestra,
# quindi su un telefono in verticale è portrait (es. 430×930) — mai ASSUMERE
# la size base.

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
	return maxf(vp_size.x / float(MapData.WORLD_W), vp_size.y / float(MapData.WORLD_H))


# Zoom di fit per qualsiasi orientamento: portrait = COVER (la mappa riempie
# tutto il viewport); landscape = INVARIATO (min dei due assi × 0.92), come
# prima della v0.6.0.
static func fit_zoom(vp_size: Vector2) -> float:
	if is_portrait(vp_size):
		return portrait_cover_zoom(vp_size)
	return minf(vp_size.x / float(MapData.WORLD_W), vp_size.y / float(MapData.WORLD_H)) * 0.92


# Limite INFERIORE dello zoom manuale (rotellina): in landscape resta ZOOM_MIN
# (comportamento desktop invariato); in portrait vale il COVER
# (portrait_cover_zoom): lo zoom manuale minimo È il full-screen, quindi non
# si può zoomare OUT sotto il viewport e il vuoto non appare mai. Lo zoom
# manuale può solo salire (esplorazione più ravvicinata della mappa).
static func effective_zoom_min(vp_size: Vector2) -> float:
	if is_portrait(vp_size):
		return portrait_cover_zoom(vp_size)
	return ZOOM_MIN


var _citizens: Array = []
var _lanes: Array = []
var _walk_clock := 0.0
var _hover: Dictionary = {}
var _fit_done := false

# Layout ATTIVO (v0.5.0): MapData.layout_for_seed(game.seed). _layout_seed è
# la sentinella del cambio di layout (-1 = ancora non costruito).
var _layout: Dictionary = {}
var _layout_seed := -1

# pan
var _dragging := false
var _moved := false
var _drag_screen := Vector2.ZERO
var _cam_start := Vector2.ZERO


func _ready() -> void:
	game = get_node("/root/Game")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	game.changed.connect(_on_game_changed)
	# Resize live (desktop) e cambio di orientamento (mobile): il segnale è
	# guidato dal sistema, quindi il rifit non avviene a ogni frame (niente
	# jitter) ma solo quando la size del viewport cambia davvero.
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_rebuild_layout()


# Al cambio di size del viewport (resize finestra, rotazione dispositivo,
# cambio di classe portrait↔landscape) il fit viene ricalcolato da zero:
# zoom e centratura seguono la nuova size, e _clamp_camera resta coerente
# (pan verticale abilitato quando la mappa è più alta della vista).
func _on_viewport_size_changed() -> void:
	_fit_camera()


# Ricostruisce il layout attivo dal seme di partita (v0.5.0): al cambio di
# seme (nuova partita, caricamento) rigenera corsie, quartieri e passanti.
# Gli altri "changed" (mutazioni economiche) escono subito: la mappa non
# cambia con l'economia.
func _rebuild_layout() -> void:
	var s := int(game.seed)
	if s == _layout_seed:
		return
	_layout_seed = s
	_layout = MapData.layout_for_seed(s)
	_build_lanes()
	_seed_citizens()
	queue_redraw()


func _on_game_changed() -> void:
	_rebuild_layout()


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
	for i in range(CITIZEN_COUNT):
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
		_citizens.append(c)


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
	_walk_clock = fmod(_walk_clock + delta, 1.0)
	_move_citizens(delta)
	queue_redraw()


func _fit_camera() -> void:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 0 or vp.y <= 0:
		return
	# Portrait (mobile verticale): la mappa riempie TUTTO il viewport in
	# ENTRAMBE le dimensioni (cover, vedi fit_zoom / portrait_cover_zoom):
	# niente strisce di vuoto sopra/sotto, esplorazione con pan e zoom-in.
	# Landscape: fit invariato (min dei due assi × 0.92).
	var zoom := fit_zoom(vp)
	camera.zoom = Vector2(zoom, zoom)
	camera.position = Vector2(MapData.WORLD_W / 2.0, MapData.WORLD_H / 2.0)
	_fit_done = true


# Mantiene la visuale dentro i bordi della mappa: il pan non si "perde"
# nemmeno con la mappa allargata; se l'intera mappa entra nel viewport,
# la centratura resta quella di _fit_camera. La regola è simmetrica sui due
# assi: in portrait la mappa (1024×640) può essere più alta della vista solo
# con zoom manuale spinto — in quel caso il pan verticale funziona e i bordi
# mappa non si scoprono mai (stessa regola di landscape).
func _clamp_camera() -> void:
	var vp := get_viewport().get_visible_rect().size
	var w := float(MapData.WORLD_W)
	var h := float(MapData.WORLD_H)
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


# --- Coordinate ------------------------------------------------------------

func _tile_rect(r: Rect2) -> Rect2:
	var t := float(MapData.TILE)
	return Rect2(r.position * t, r.size * t)


func _screen_to_world(s: Vector2) -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	var center := vp / 2.0
	return camera.position + (s - center) / camera.zoom.x


# --- Input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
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


func _handle_click(s: Vector2) -> void:
	var w := _screen_to_world(s)
	var d := _district_at(w)
	if d.is_empty():
		return
	var loc: Dictionary = game._location(d["id"])
	var c: Dictionary = loc["concessione"]
	if not loc["unlocked"] or bool(c["scaduta"]):
		# Locazione senza concessione valida: Main apre il modal
		# (bando / accordo diretto / rinnovo).
		district_clicked.emit(d["id"])
	elif loc["machine"] == null:
		game.buy_machine(d["id"])
	else:
		machine_clicked.emit(d["id"])


func _update_hover(s: Vector2) -> void:
	var w := _screen_to_world(s)
	var found := _district_at(w)
	if found != _hover:
		_hover = found
		queue_redraw()


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	var t := float(MapData.TILE)
	# Terreno
	draw_rect(Rect2(0, 0, MapData.WORLD_W, MapData.WORLD_H), MapData.COL["ground"])
	# Quartieri (lotti + edifici) — layout attivo
	for d in _layout.get("districts", []):
		_draw_district(d)
	# Strade — layout attivo
	for r in _layout.get("roads", []):
		_draw_road(r)
	# Pad + distributori
	for d in _layout.get("districts", []):
		_draw_pad_and_machine(d)
	# Cittadini
	_draw_citizens()
	# Nomi dei quartieri + overlay blocco
	for d in _layout.get("districts", []):
		_draw_district_label(d)
	# Avvisi sopra gli overlay dei quartieri, vicino al distributore.
	for d in _layout.get("districts", []):
		_draw_machine_alert(d)
	# Hover
	if not _hover.is_empty():
		draw_rect(_tile_rect(_hover["rect"]), MapData.COL["highlight"], false, 3.0)


func _draw_district(d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var col: Color = d["color"]
	# Lotto (base scura)
	draw_rect(lot, col.darkened(0.62))
	draw_rect(lot, col.darkened(0.30), false, 2.0)
	# Edificio centrale con griglia di finestre
	var inset := 10.0
	var bld := Rect2(lot.position + Vector2(inset, inset), lot.size - Vector2(inset * 2.0, inset * 2.0))
	draw_rect(bld, col.darkened(0.18))
	draw_rect(bld, col.darkened(0.55), false, 2.0)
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
			draw_rect(Rect2(x, y, 4.0, 4.0), wc)
			x += step
		y += step


func _draw_road(r: Rect2) -> void:
	var rect := _tile_rect(r)
	draw_rect(rect, MapData.COL["road"])
	if rect.size.x > rect.size.y:
		var y := rect.position.y + rect.size.y / 2.0
		var x := rect.position.x + 6.0
		while x < rect.end.x - 12.0:
			draw_rect(Rect2(x, y - 1.0, 12.0, 2.0), MapData.COL["road_line"])
			x += 26.0
	else:
		var x := rect.position.x + rect.size.x / 2.0
		var y := rect.position.y + 6.0
		while y < rect.end.y - 12.0:
			draw_rect(Rect2(x - 1.0, y, 2.0, 12.0), MapData.COL["road_line"])
			y += 26.0


func _draw_pad_and_machine(d: Dictionary) -> void:
	var loc: Dictionary = game._location(d["id"])
	var pad := _tile_rect(MapData.pad_for_in(_layout, d))
	if loc["unlocked"] and loc["machine"] != null:
		_draw_machine(pad, loc["machine"])
	elif loc["unlocked"]:
		# Lotto libero: tratteggiino giallo per suggerire "piazza qui"
		draw_rect(pad, Color(0.08, 0.10, 0.15, 0.80))
		draw_rect(pad, MapData.COL["highlight"], false, 2.0)
		var c := pad.get_center()
		draw_line(c + Vector2(-6, 0), c + Vector2(6, 0), MapData.COL["highlight"], 2.0)
		draw_line(c + Vector2(0, -6), c + Vector2(0, 6), MapData.COL["highlight"], 2.0)


func _draw_machine(pad: Rect2, m: Dictionary) -> void:
	var frame := 0
	if bool(m["broken"]):
		frame = 2
	elif int(m["stock"]) == 0:
		frame = 1
	var top_left := pad.get_center() - MACHINE_FRAME_SIZE / 2.0
	var source := Rect2(Vector2(frame * MACHINE_FRAME_SIZE.x, 0), MACHINE_FRAME_SIZE)
	draw_rect(Rect2(top_left + Vector2(1, 25), Vector2(30, 12)), Color(0.05, 0.08, 0.12, 0.85))
	draw_texture_rect_region(MACHINE_SHEET, Rect2(top_left, MACHINE_FRAME_SIZE), source)

	# Chip di identità prodotto (v0.7.0, audit P2-2): a scala di gioco lo
	# sprite 32×32 non rende distinguibile il prodotto e la barra scorte
	# (4 px) è troppo sottile. Quadrato pieno 6×6 con bordo scuro 1 px
	# (8×8 complessivo) nell'angolo in alto dello sprite: colore
	# MapData.PRODUCT_COL, stile 8-bit top-down. Nessuna modifica a sheet,
	# frame (0/1/2) e logica di scorte/guasti.
	var pcol: Color = MapData.PRODUCT_COL.get(m["product_id"], MapData.COL["machine_g"])
	var chip := Rect2(top_left + Vector2(24.0, 0.0), Vector2(8.0, 8.0))
	draw_rect(chip, Color8(18, 20, 26))
	draw_rect(chip.grow(-1.0), pcol)

	var frac := clampf(float(m["stock"]) / float(GameData.MACHINE_CAPACITY), 0.0, 1.0)
	var bar := Rect2(top_left + Vector2(3, 32), Vector2(26, 4))
	draw_rect(bar, Color8(41, 52, 65))
	if frac > 0.0:
		bar.size.x = maxf(1.0, floorf(bar.size.x * frac))
		draw_rect(bar, pcol.lightened(0.28))


func _draw_machine_alert(d: Dictionary) -> void:
	var loc: Dictionary = game._location(d["id"])
	if not loc["unlocked"] or loc["machine"] == null or bool(loc["concessione"]["scaduta"]):
		return
	var m: Dictionary = loc["machine"]
	var text := ""
	var accent := Color8(255, 142, 128)
	if bool(m["broken"]):
		text = "Guasto"
	elif int(m["stock"]) == 0:
		text = "Vuoto"
	elif int(m["stock"]) <= GameData.MACHINE_CAPACITY / 4.0:
		text = "Scorte basse"
		accent = Color8(255, 215, 120)
	else:
		return

	var font := ThemeDB.fallback_font
	var center := _tile_rect(MapData.pad_for_in(_layout, d)).get_center()
	var text_width := ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
	var badge := Rect2(center + Vector2(48, -9), Vector2(text_width + 19, 19))
	draw_rect(Rect2(badge.position + Vector2(1, 2), badge.size), Color(0, 0, 0, 0.45))
	draw_rect(badge, Color8(24, 30, 43))
	draw_rect(badge, accent, false, 1.0)
	draw_rect(Rect2(badge.position + Vector2(6, 4), Vector2(2, 6)), accent)
	draw_rect(Rect2(badge.position + Vector2(6, 12), Vector2(2, 2)), accent)
	draw_string(font, badge.position + Vector2(13, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, accent)


func _draw_citizens() -> void:
	for c in _citizens:
		var center: Vector2 = c["pos"]
		var frame := int((_walk_clock + float(c["walk_offset"])) * 8.0) % 2
		var source := Rect2(Vector2(frame * CITIZEN_FRAME_SIZE.x, 0), CITIZEN_FRAME_SIZE)
		draw_texture_rect_region(CITIZEN_SHEET, Rect2(center - CITIZEN_FRAME_SIZE / 2.0, CITIZEN_FRAME_SIZE), source)


func _draw_district_label(d: Dictionary) -> void:
	var lot := _tile_rect(d["rect"])
	var loc: Dictionary = game._location(d["id"])
	var c: Dictionary = loc["concessione"]
	var font: Font = ThemeDB.fallback_font
	var label := str(d["name"])
	var locked := not bool(loc["unlocked"])
	var expired := not locked and bool(c["scaduta"])
	if locked:
		# Overlay scuro + lucchetto
		draw_rect(lot, MapData.COL["locked"])
	elif expired:
		# Concessione scaduta: overlay rosso, distributore sospeso
		draw_rect(lot, Color8(150, 40, 30, 120))
	var size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
	# Nei lotti sotto il viale il pad occupa il bordo superiore: separa
	# insegna e distributore/slot, senza spostare l'area cliccabile.
	var label_y := lot.position.y
	if loc["unlocked"] and _tile_rect(MapData.pad_for_in(_layout, d)).position.y == lot.position.y:
		label_y += 40.0
	var marker_width := 16.0 if locked or expired else 0.0
	var pos := Vector2(lot.get_center().x - (size.x + marker_width) / 2.0, label_y + 22.0)
	if DISTRICT_SIGN_FRAMES.has(d["id"]):
		var frame: int = DISTRICT_SIGN_FRAMES[d["id"]]
		var source := Rect2(Vector2(frame * DISTRICT_SIGN_SIZE.x, 0), DISTRICT_SIGN_SIZE)
		pos.x += (DISTRICT_SIGN_SIZE.x + 4.0) / 2.0
		var sign_pos := Vector2(pos.x - DISTRICT_SIGN_SIZE.x - 4.0, label_y + 5.0)
		draw_texture_rect_region(DISTRICT_SIGN_SHEET, Rect2(sign_pos, DISTRICT_SIGN_SIZE), source)
	if locked or expired:
		_draw_district_marker((pos + Vector2(0, -11)).floor(), locked)
		pos.x += marker_width
	# ombra del testo
	draw_string(font, pos + Vector2(1.0, 1.0), label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(0, 0, 0, 0.6))
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, MapData.COL["text"])
	# Tag canone: concessioni pubbliche attive
	if loc["unlocked"] and not bool(c["scaduta"]) and String(loc["tipo"]) == "pubblico":
		var tag := "€%.0f/giorno" % float(c["canone"])
		var tsize: Vector2 = font.get_string_size(tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		var tpos := Vector2(pos.x + (size.x - tsize.x) / 2.0, label_y + 38.0)
		draw_string(font, tpos + Vector2(1.0, 1.0), tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0, 0, 0, 0.6))
		draw_string(font, tpos, tag, HORIZONTAL_ALIGNMENT_CENTER, -1, 10, MapData.COL["highlight"])


func _draw_district_marker(p: Vector2, locked: bool) -> void:
	# Glifi disegnati a pixel: non dipendono dalle emoji installate.
	var ink := MapData.COL["highlight"] if locked else Color8(255, 142, 128)
	if locked:
		draw_rect(Rect2(p + Vector2(2, 0), Vector2(7, 7)), ink, false, 1.0)
		draw_rect(Rect2(p + Vector2(0, 5), Vector2(11, 7)), ink)
		draw_rect(Rect2(p + Vector2(5, 7), Vector2(1, 3)), Color8(38, 28, 22))
	else:
		draw_rect(Rect2(p + Vector2(1, 0), Vector2(9, 12)), ink, false, 1.0)
		draw_rect(Rect2(p + Vector2(5, 2), Vector2(1, 5)), ink)
		draw_rect(Rect2(p + Vector2(5, 9), Vector2(1, 1)), ink)
