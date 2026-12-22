extends SceneTree

# ---------------------------------------------------------------------------
# gen_sprite_stati.gd — Rifinitura sprite: foglio dei tre stati del
# distributore (Vending Tycoon, milestone v0.5.0 "Varietà e audio", parte 4/5).
#
# Esecuzione (dalla radice del progetto):
#   godot --headless --path . --script tools/gen_sprite_stati.gd
#
# Contratto del foglio (vincolante): PNG 96x32, tre frame 32x32 orizzontali,
# frame 0 = funzionante, 1 = vuoto, 2 = guasto; pixel esatti (nessun
# riscalamento), alpha identico al foglio attuale (sfondo trasparente dove
# lo è). Lo script usa il PNG esistente come STAMPIGLIA di silhouette e
# alpha: il contorno non viene ridisegnato, cambiano solo
#   (a) la rampa cromatica del corpo — canale PRIMARIO di stato;
#   (b) i marcatori dentro sportello/painello inferiore — canale SECONDARIO.
#
# Problema risolto: i tre frame originali avevano lo stesso corpo rosso e la
# stessa silhouette, quindi a 32 px l'unica differenza percepibile era il
# contenuto dello sportello. Ora il corpo porta lo stato da solo:
#   - funzionante: corpo rosso attuale, sportello luminoso con prodotto,
#     spunta verde (frame 0 invariato rispetto all'originale);
#   - vuoto: corpo ocra/ambra desaturato, sportello con ripiani vuoti,
#     triangolo giallo (il trattino originale diventa un triangolo vero);
#   - guasto: corpo grigio spento, sportello "morto" con X rossa grande
#     (2 px di spessore) ed esclamativo.
#
# Deterministico e idempotente: nessuna alea, nessuna dipendenza dal tempo;
# rieseguito sul foglio già rifinito produce lo stesso PNG (le rimappature
# dei colori del corpo diventano no-op e i marcatori vengono ridisegnati
# identici sopra una zona azzerata).
# ---------------------------------------------------------------------------

const SRC := "res://assets/prototipi/distributore_tre_stati.png"
const FRAME_W := 32
const FRAME_H := 32

# Colori di corpo dell'originale, per ruolo:
# [base, luce laterale, luce alta, luce vertice, ombra, accento scuro].
const BODY_OLD := [
	Color8(206, 64, 64),   # ce4040 corpo rosso (MapData.COL["machine"])
	Color8(238, 104, 98),  # ee6862
	Color8(240, 134, 119), # f08677
	Color8(244, 171, 147), # f4ab93
	Color8(132, 38, 38),   # 842626 (MapData.COL["machine_d"])
	Color8(98, 48, 68),    # 623044
]

# Rampa "vuoto": ocra/ambra desaturato, nettamente diverso dal rosso a colpo
# d'occhio (tonalità calda spenta, stessa struttura di luci/ombre del corpo).
const BODY_EMPTY := [
	Color8(188, 132, 56),  # bc8438
	Color8(216, 160, 80),  # d8a050
	Color8(230, 180, 104), # e6b468
	Color8(240, 204, 136), # f0cc88
	Color8(138, 94, 36),   # 8a5e24
	Color8(110, 74, 30),   # 6e4a1e
]

# Rampa "guasto": grigio spento — il corpo diventa scuro e desaturato
# (macchina "morta"), distinto da rosso e ocra per valore E per tonalità.
const BODY_BROKEN := [
	Color8(90, 96, 104),   # 5a6068
	Color8(118, 124, 134), # 767c86
	Color8(134, 140, 150), # 868c96
	Color8(150, 156, 164), # 969ca4
	Color8(60, 64, 72),    # 3c4048
	Color8(46, 50, 58),    # 2e323a
]

# Colori funzionali (usati nei marcatori; non fanno parte delle rimappature).
const COL_PANEL := Color8(22, 26, 34)        # 161a22 vetro/painello scuro
const COL_DEAD_SCREEN := Color8(34, 39, 53)  # 222735 sportello spento
const COL_WARN := Color8(255, 98, 98)        # ff6262 X ed esclamativo
const COL_TRIANGLE := Color8(250, 222, 96)   # fade60 triangolo (highlight)

# Bracci della X grande (2 px di spessore) sullo sportello: per ogni riga
# y9..y17 [inizio braccio sinistro, inizio braccio destro]; si disegnano
# x=inizio e x=inizio+1 per entrambi i bracci. Le righe convergono al centro
# (y13) e divergono verso il basso: una X simmetrica e ben visibile.
const X_ARMS := [
	[9, 19],  # y9
	[10, 18], # y10
	[11, 17], # y11
	[12, 16], # y12
	[13, 15], # y13 (incrocio centrale)
	[12, 16], # y14
	[11, 17], # y15
	[10, 18], # y16
	[9, 19],  # y17
]


func _init() -> void:
	print("=== Rifinitura sprite: distributore tre stati ===")
	var img := Image.load_from_file(SRC)
	if img == null:
		print("ERRORE: impossibile leggere %s" % SRC)
		quit(1)
		return
	if img.get_width() != 96 or img.get_height() != 32:
		print("ERRORE: foglio inatteso %dx%d (atteso 96x32)" \
				% [img.get_width(), img.get_height()])
		quit(1)
		return
	var opaque_before := _count_opaque(img)

	# Rimappatura del corpo per stato: frame 0 invariato (rosso attuale),
	# frame 1 rampa ocra, frame 2 rampa grigia.
	var maps: Array = [
		{},
		_remap_table(BODY_EMPTY),
		_remap_table(BODY_BROKEN),
	]
	for f in 3:
		_remap(img, f * FRAME_W, maps[f])

	# Frame 1 (vuoto): il painello marcatore perde il trattino originale e
	# riceve un triangolo giallo vero (4 righe, base 5 px).
	_clear_marker_zone(img, FRAME_W)
	_draw_triangle(img, FRAME_W)

	# Frame 2 (guasto): sportello uniformemente spento, X grande, esclamativo.
	_dead_door(img, 2 * FRAME_W)
	_draw_x(img, 2 * FRAME_W)
	_clear_marker_zone(img, 2 * FRAME_W)
	_draw_bang(img, 2 * FRAME_W)

	var err := img.save_png(SRC)
	if err != OK:
		print("ERRORE: salvataggio %s fallito (%s)" % [SRC, error_string(err)])
		quit(1)
		return

	# Verifica del contratto: dimensioni e alpha invariati rispetto alla
	# stampiglia (lo script non tocca mai il canale alpha).
	if img.get_width() != 96 or img.get_height() != 32:
		print("ERRORE: dimensioni finali inattese %dx%d" % [img.get_width(), img.get_height()])
		quit(1)
		return
	var opaque_after := _count_opaque(img)
	if opaque_before != opaque_after:
		print("ERRORE: alpha modificato (%d -> %d pixel opachi)" % [opaque_before, opaque_after])
		quit(1)
		return

	print("OK: %s riscritto (96x32, 3 frame 32x32, %d pixel opachi invariati)" \
			% [SRC, opaque_after])
	print("    frame 0 funzionante: corpo rosso, sportello con prodotto, spunta verde")
	print("    frame 1 vuoto: corpo ocra, ripiani vuoti, triangolo giallo")
	print("    frame 2 guasto: corpo grigio spento, X rossa, esclamativo")
	quit(0)


# --- Rimappatura colori ------------------------------------------------------

# Tabella colore-origurale -> colore-nuovo (chiavi impaccate, vedi _pack).
func _remap_table(ramp: Array) -> Dictionary:
	var table := {}
	for i in BODY_OLD.size():
		table[_pack(BODY_OLD[i])] = ramp[i]
	return table


# Rimappa i colori del corpo dentro il frame in offset `ox` (x del foglio).
# I pixel trasparenti non vengono toccati (alpha preservato).
func _remap(img: Image, ox: int, table: Dictionary) -> void:
	for y in FRAME_H:
		for x in FRAME_W:
			var p := img.get_pixel(ox + x, y)
			if p.a < 0.999:
				continue
			var key := _pack(p)
			if table.has(key):
				img.set_pixel(ox + x, y, table[key])


# Chiave intera deterministica RGBA8 per confronto esatto dei colori.
func _pack(c: Color) -> int:
	return (int(round(c.r * 255.0)) << 24) | (int(round(c.g * 255.0)) << 16) \
			| (int(round(c.b * 255.0)) << 8) | int(round(c.a * 255.0))


# --- Marcatori ----------------------------------------------------------------


# Azzera il painello marcatore inferiore (x18..x22, y20..y24) prima di
# ridisegnare il marcatore del frame: così triangolo/esclamativo sono sempre
# disegnati su vetro pulito e il risultato è idempotente.
func _clear_marker_zone(img: Image, ox: int) -> void:
	for y in range(20, 25):
		for x in range(18, 23):
			img.set_pixel(ox + x, y, COL_PANEL)


# Triangolo di avvertimento giallo (4 righe dentro il painello x18..x22):
# 1 px, 3 px, 5 px, 5 px — base piatta, silhouette da pixel art 8-bit.
func _draw_triangle(img: Image, ox: int) -> void:
	var rows: Array = [[20, 20], [19, 21], [18, 22], [18, 22]]
	for i in rows.size():
		var row: Array = rows[i]
		for x in range(int(row[0]), int(row[1]) + 1):
			img.set_pixel(ox + x, 21 + i, COL_TRIANGLE)


# X grande a 2 px di spessore sullo sportello (y9..y17, x9..x20): il marcatore
# primario del guasto, visibile anche a 32 px.
func _draw_x(img: Image, ox: int) -> void:
	for i in X_ARMS.size():
		var arms: Array = X_ARMS[i]
		var y := 9 + i
		for left in [int(arms[0]), int(arms[1])]:
			img.set_pixel(ox + left, y, COL_WARN)
			img.set_pixel(ox + left + 1, y, COL_WARN)


# Esclamativo nel painello inferiore: stelo 1x3 (y20..y22) + punto (y24),
# con lo spazio vuoto a y23 — la "!" classica, in colore di allarme.
func _draw_bang(img: Image, ox: int) -> void:
	for y in range(20, 23):
		img.set_pixel(ox + 20, y, COL_WARN)
	img.set_pixel(ox + 20, 24, COL_WARN)


# Sportello "morto" del guasto: ripiano interno uniforme (x9..x20, y9..y17),
# senza prodotto né ripiani — il vetro è spento.
func _dead_door(img: Image, ox: int) -> void:
	for y in range(9, 18):
		for x in range(9, 21):
			img.set_pixel(ox + x, y, COL_DEAD_SCREEN)


# --- Utilità ------------------------------------------------------------------


# Numero di pixel non trasparenti (verifica che l'alpha non cambi).
func _count_opaque(img: Image) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.5:
				n += 1
	return n
