class_name MainApp
extends Control

const PRODUCT_ICONS := preload("res://assets/ui/prodotti.png")
const PRODUCT_ICON_SIZE := Vector2(16, 16)
const PRODUCT_ICON_ORDER := ["water", "soda", "coffee", "snack", "energy", "sandwich"]
# Issue #61/#63 (v0.22): icone prodotto premium (6 celle 128×128 in ordine
# PRODUCT_ICON_ORDER) per il riepilogo grande del pannello; il selettore
# OptionButton mantiene le icone 16×16 leggibili nel menu a tendina.
const PRODUCT_ICONS_PREMIUM := preload("res://assets/grafica_premium/prodotti_premium_6.png")
const PRODUCT_ICON_PREMIUM_SIZE := Vector2(128, 128)
# Illustrazioni grandi per tipo di distributore (issue #63): il pannello
# mostra la macchina del prodotto selezionato.
const MACHINE_ILLUSTRATIONS := {
	"coffee": preload("res://assets/grafica_premium/distributore_caffe_premium.png"),
	"snack": preload("res://assets/grafica_premium/distributore_snack_premium.png"),
	"drinks": preload("res://assets/grafica_premium/distributore_bibite_premium.png"),
}
const SPLASH_ART := preload("res://assets/grafica_premium/splash_vending_1280.png")
const SPLASH_ART_PORTRAIT_PATH := "res://assets/grafica_premium/splash_vending_portrait.png"
const HUD_GLYPHS := preload("res://assets/grafica_premium/icone_hud_premium.png")
const HUD_ICON_CELL := 96
const HUD_ICON_SIZE := Vector2(18, 18)
const MENU_LOGO := preload("res://assets/grafica_premium/logo_vending_premium.png")
const MENU_CITY := preload("res://assets/grafica_premium/menu_sfondo_premium.png")
# Pagina della repo per il link del menu (issue #16).
const REPO_URL := "https://github.com/lenny76/vending-tycoon"
# Foglio dei tipi/stati del distributore (stesso asset usato dalla mappa,
# issue #61/#63): 3 righe (caffè/snack/bibite) × 3 colonne (attivo/scorte
# basse/guasto), celle 32×32.
const MACHINE_SHEET := preload("res://assets/grafica_premium/distributori_tipi_mappa.png")
const MACHINE_FRAME_SIZE := Vector2(32, 32)
const CityRhythm := preload("res://src/core/CityRhythm.gd")
const CityActivity := preload("res://src/CityActivity.gd")
const CityMapScript := preload("res://src/map/CityMap.gd")
const Minimap := preload("res://src/map/Minimap.gd")
const Design := preload("res://src/VendingTheme.gd")
const Diagnostics := preload("res://src/core/GameDiagnostics.gd")
const MENU_SHADE := preload("res://assets/ui/menu_vignette.gdshader")
var _design_theme: Theme

# Accenti del pannello (stessa palette 8-bit della mappa).
const COL_WARN := Design.WARN
const COL_ALERT := Design.ALERT
const COL_OK := Design.OK
# Grigio secondario (v0.7.0, audit grafico P1-4): opaco #9AA3AD invece di
# bianco al 60% — ≥ 4.5:1 (WCAG AA) sui fondali scuri del gioco (modal
# #17181C, pannello #1A1F2A, barra top) restando più tenue del bianco
# primario e degli accenti CTA (gerarchia visiva preservata).
const COL_DIM := Design.DIM

# --- Audio (v0.5.0): eventi, pool e impostazioni -----------------------------
# Tre eventi di gioco hanno un suono proprio (WAV PCM già importati in
# assets/suoni/, caricati con preload): MONETE = incassi del giorno
# simulato, EROGAZIONE = rifornimento riuscito, GUASTO = nuovo distributore
# rotto. Nessun cambiamento al core: i trigger sono diff sullo stato
# prima/dopo l'azione (vedi _on_next_day e _on_restock_pressed).
#
# Contratto del file impostazioni (user://vending_settings.json):
#   {"volume_monete": 0..1, "volume_erogazione": 0..1, "volume_guasto": 0..1}
# Caricato all'avvio; riscritto una sola volta a fine drag degli slider del
# menu (debounce v0.6.0: niente scrittura a ogni tick del trascinamento).
# File mancante, JSON corrotto, chiavi mancanti o valori non numerici =>
# DEFAULT_VOLUME per quella chiave (fallback per chiave, senza crash);
# valori numerici fuori [0, 1] sono clampati difensivamente.
const SUONI := {
	"monete": preload("res://assets/suoni/moneta.wav"),
	"erogazione": preload("res://assets/suoni/erogazione.wav"),
	"guasto": preload("res://assets/suoni/guasto.wav"),
}
# Etichette italiane degli slider del menu (ordine = ordine di creazione).
const SUONI_NOMI := {"monete": "Monete", "erogazione": "Erogazione", "guasto": "Guasti"}
# Musica di sottofondo (#52): playlist di 4 brani originali da 5 minuti
# (Ogg Vorbis) che ruota in sequenza a fine brano; volume dedicato "musica"
# separato dagli effetti e persistito nelle impostazioni.
const MUSICA := preload("res://assets/musica/musica_city_pop.ogg")
const MUSICHE := [
	MUSICA,
	preload("res://assets/musica/musica_notte_citta.ogg"),
	preload("res://assets/musica/musica_ora_punta.ogg"),
	preload("res://assets/musica/musica_domenica_piazza.ogg"),
]
const MUSICA_VOLUME_DEFAULT := 0.5
# Player per tipo di suono: due a testa (pool = 6, ≥ 3) così anche due
# attivazioni ravvicinate dello STESSO evento si sovrappongono.
const SUONI_PER_TIPO := 2
const DEFAULT_VOLUME := 0.8
const SETTINGS_PATH_DEFAULT := "user://vending_settings.json"
# Volume 0 => -80 dB (udibile come silenzio): linear_to_db(0) è -infinito.
const _VOLUME_SILENZIO_DB := -80.0

# Percorso del file impostazioni (sovrascrivibile dai test, come
# SaveSystem.save_path: i test isolano così i dati del giocatore).
static var settings_path := SETTINGS_PATH_DEFAULT

# ---------------------------------------------------------------------------
# Main: orchestra la mappa (CityMap), l'HUD e il pannello di dettaglio.
# Tutto costruito in codice. La mappa è la vista principale; il pannello
# (ex card) si apre cliccando un distributore.
# Audio (v0.5.0): tre eventi sonori (incassi, rifornimento, guasto) con
# pool di player, trigger a diff sullo stato e volumi persistiti in
# user://vending_settings.json (slider nel menu principale).
# ---------------------------------------------------------------------------

var game: Node

var city_map: Node2D
# Issue #61 (v0.22): splash animato all'avvio e flash di cambio giorno;
# impulso visivo della cassa. In headless restano spenti (test deterministici).
var splash_layer: CanvasLayer
var splash_root: Control
var _splash_art: TextureRect
var _splash_closing := false
var day_flash: ColorRect
var _day_flash_tween: Tween
var _last_cash_pulse := 0.0
var _cash_pulse_ready := false
var minimap_panel: PanelContainer
var minimap_view: Minimap
var map_zoom_in: Button
var map_zoom_out: Button
var map_zoom_reset: Button
# Tasto «Sede» (issue #15): centra la visuale sulla sede acquistata.
var map_home: Button

# HUD
var cash_label: Label
var forecast_label: Label
var day_label: Label
var rep_label: Label
var seed_label: Label
var log_label: RichTextLabel
var guide_label: Label
var guide_band: PanelContainer
var save_notice: Label
var price_save_timer: Timer
var next_day: Button
var auto_day: Button
var auto_progress: ProgressBar
var city_clock_label: Label
var city_clock_band: PanelContainer
var city_clock_badge: TextureRect
var city_activity_layer: CityActivity
var _city_clock_minute := -1
var _city_phase := -1
var _city_activity_day := -1
var _city_hotspots := ""
const AUTO_DAY_SECONDS := 20.0
var _auto_running := false
var _auto_elapsed := 0.0

# Pannello di dettaglio
var panel_backdrop: ColorRect
var panel: PanelContainer
var selected_loc_id := ""

# Conferma del cambio prodotto: cambiare prodotto svuota le scorte residue
# (GameState.set_product azzera lo stock), quindi lo chiediamo esplicitamente
# per non fare perdere unità al giocatore per un clic accidentale.
var product_confirm: ConfirmationDialog
var _pending_product_id := ""
var _confirm_loc_id := ""
var _confirm_slot := 0
var _prod_opt: OptionButton

# Multi-distributore per locazione (issue #12): lo slot selezionato nel
# pannello (clampato a machine_count-1 a ogni rebuild) e la rimozione
# confermata fuori dal pannello, come il cambio prodotto.
var _selected_slot := 0
var machine_remove_confirm: ConfirmationDialog
var _remove_loc_id := ""
var _remove_slot := -1

# Modal locazione (bando / accordo diretto / rinnovo concessione)
var modal_backdrop: ColorRect
var modal_panel: PanelContainer
var modal_loc_id: String:
	get:
		var key := String(_route.get("key", ""))
		return key.trim_prefix("district:") if key.begins_with("district:") else ""
var btn_gazette: Button
var gazette_badge: Label
var next_day_badge: Label
var data_chips: Array[Button] = []
var data_legend: Label
# Pannello copertura «Rete» (issue #64): vive in hud_notices sotto la striscia
# dei chip. Con l'overlay «distance» elenca le sedi possedute (toccare una riga
# isola la sede sulla mappa) o mostra il dettaglio del focus/anteprima. Nodi
# null finché l'HUD non è costruito: i refresh sono guardati.
var coverage_panel: PanelContainer
var coverage_list_scroll: ScrollContainer
var coverage_list: VBoxContainer
var coverage_detail: VBoxContainer
var _gazette_open: bool:
	get:
		return _route.get("key") == "gazette"
# Vista Rete: gli indici delle prime tre schede restano stabili.
# Azzerato a ogni apertura di _show_network(); il cambio tab ricostruisce il
# contenuto del modal.
var _network_tab := 0
var _network_open: bool:
	get:
		return _route.get("key") == "network"
var _machines_by_client := false
var _modal_portrait := false
# Sezione Commerciale in Rete → Concessioni: selezione della sede per
# l'incarico aziendale unico, feedback locale delle azioni e conferma del
# licenziamento quando c'è un incarico in corso da annullare.
var _commerciale_sede_scelta := ""
var _commerciale_feedback_locale := ""
var _commerciale_feedback_ok := false
var _commerciale_conferma_licenziamento := false
var _bankruptcy_open := false
var _bankruptcy_notice: Label

# La navigazione di gioco ha una sola superficie attiva. Le pagine di ritorno
# sono descrittori (funzione + stato UI), mai nodi o backdrop ancora visibili.
var _route: Dictionary = {}
var _route_history: Array[Dictionary] = []
var _route_follow := false
var _route_rendering := false
var _route_drawn := false
var _route_revision := 0
var _map_focus: WeakRef
var _map_focus_key := ""
var _hud_root: Control
var _native_focus: WeakRef
var _native_dirty := false
var _native_machine: Dictionary = {}
var _native_stock := 0
var _native_product := ""
var _backdrop_press := Vector2.INF
var _swallow_double_release := false
var _swallow_double_touch := -1
var _world_identity := Vector2i.ZERO
var _coverage_return: Dictionary = {}

var menu_root: ColorRect
var _menu_backdrop: TextureRect
var _menu_drift_enabled := false
var _menu_drift_time := 0.0
var menu_resume: Button
var menu_new_game: Button
# Link alla repo nel menu, in basso a sinistra (issue #16).
var repo_link_btn: Button
var menu_status: Label
# Seme di partita (v0.6.0): campo opzionale del menu per una nuova partita
# con layout riproducibile; vuoto o non numerico => seme casuale (il core
# ne genera uno). Il pulsante «Casuale» usa un RandomNumberGenerator dedicato, niente
# randi() globale.
var seed_input: LineEdit
var _seed_rng := RandomNumberGenerator.new()
var restart_confirm: ConfirmationDialog
var playing := false

# Audio: pool di player (tipo -> Array di AudioStreamPlayer), cursore
# round-robin del pool e contatore per evento. I contatori rendono i
# trigger ispezionabili anche headless (vedi tools/test_audio.gd).
var _suoni_players := {}
var _suoni_cursor := {}
var _suoni_contatore := {"monete": 0, "erogazione": 0, "guasto": 0}

# Volumi correnti (0..1) e controlli della sezione "Volume" del menu.
var _volumi := {"monete": DEFAULT_VOLUME, "erogazione": DEFAULT_VOLUME, "guasto": DEFAULT_VOLUME,
		"musica": MUSICA_VOLUME_DEFAULT}
var _volume_sliders := {}
var _volume_labels := {}
# Player della musica di sottofondo (#52) e indice del brano in playlist.
var _player_musica: AudioStreamPlayer
var _musica_indice := 0
var _musica_in_pausa := false
# Interruttori audio (#57): musica ed effetti attivabili/disattivabili dalle
# impostazioni, indipendenti dai volumi (riaccendendo si ritrova il volume).
var _musica_attiva := true
var _suoni_attivi := true
var _musica_toggle: CheckButton
var _suoni_toggle: CheckButton

# Schermo (#74): la preferenza salvata è distinta dallo stato della finestra
# (sul web, in particolare, non si può riapplicare senza un gesto).
var _schermo_intero := false
var _fullscreen_active := false
var _fullscreen_toggle: CheckButton
var _fullscreen_feedback: Label
var _web_fullscreen_available := false

# Riferimenti dell'HUD per il layout responsivo (v0.6.0).
var hud_top_h: HBoxContainer
# Top bar a due righe in portrait (v0.7.0): la banda scura, il VBox delle
# due righe, la riga azioni e la VBox notices. I pulsanti del turno vengono
# ri-parentati tra hud_top_h e hud_top_actions al cambio di orientamento
# (vedi _apply_top_bar_layout: idempotente, niente duplicazione di nodi).
var hud_top_band: PanelContainer
var hud_top_v: VBoxContainer
var hud_top_actions: HBoxContainer
var hud_notices: VBoxContainer
const CITY_EVENT_TINT := Color8(255, 202, 117)
const CITY_CYCLE_TINT := Color8(130, 219, 232)
var city_events_band: PanelContainer
var city_events_label: RichTextLabel
var _city_events_day := -1
var _city_events_seed := 0
var _city_events_active := false
var _city_events_tomorrow := PackedStringArray()
var btn_network: Button
var btn_menu: Button
var log_panel: PanelContainer
var build_label: Label
# Riferimenti del menu per il layout responsivo (v0.6.0).
var menu_scroll: ScrollContainer
var menu_center: CenterContainer
var menu_contents: VBoxContainer
var menu_settings_contents: VBoxContainer
var menu_settings: Button
var menu_settings_back: Button
var _diagnostics_entry: Button
var menu_save_game: Button
var menu_load_manual: Button
var checkpoint_prompt: VBoxContainer
var checkpoint_title: Label
var checkpoint_message: Label
var checkpoint_confirm: Button
var checkpoint_cancel: Button
var _checkpoint_action := ""


# --- Helper puri responsivi (v0.6.0) -----------------------------------------
# Size dell'UI in funzione del viewport REALE. Lo stretch è DISABLED
# (project.godot v0.7.0): il viewport coincide con la size della finestra,
# quindi su un telefono in verticale è portrait (es. 430×930): non si assume
# MAI la risoluzione base. Gli helper sono PURI e statici — verificabili
# headless con size arbitrari (vedi tools/test_interfaccia.gd).

# Portrait = viewport più alto che largo (stessa regola strict di CityMap:
# il quadrato non è portrait).
static func is_portrait_vp(vp_size: Vector2) -> bool:
	return vp_size.y > vp_size.x


# Modal locazione (bando / accordo / rinnovo / rete):
# 500×490 su desktop, clampato al viewport con 16 px di margine complessivo
# (8 per lato). Il contenuto autowrappa già: in portrait stretta le etichette
# si avvolgono invece di uscire dal pannello.
static func responsive_panel_size(vp_size: Vector2) -> Vector2:
	return Vector2(minf(500.0, vp_size.x - 16.0), minf(490.0, vp_size.y - 16.0))


# Pannello distributore: 420×600 di base, clampato al viewport con 16 px di
# margine; lo ScrollContainer interno gestisce il contenuto più alto.
static func responsive_detail_panel_size(vp_size: Vector2) -> Vector2:
	return Vector2(minf(420.0, vp_size.x - 16.0), minf(600.0, vp_size.y - 16.0))


# Su mobile una scheda prende il posto di un popup desktop più piccolo.
static func mobile_sheet_size(vp_size: Vector2) -> Vector2:
	return Vector2(maxf(1.0, vp_size.x - 16.0), maxf(1.0, floorf(vp_size.y * 0.90)))


# Larghezza della card del menu: 280 di base, clampata al viewport con 32 px
# di margine complessivo (16 per lato).
static func responsive_menu_width(vp_size: Vector2) -> float:
	return minf(280.0, vp_size.x - 32.0)


# Dimensioni del testo dei modali (issue #23, #27): titoli, corpo, dettagli
# secondari e CTA. Più contenuti nella stessa altezza 500×490, senza
# overflow e con una gerarchia chiara (titolo > corpo > dettagli). Titolo a
# 16 px (issue #27: prima 17, anche in mobile risultava grande).
const MODAL_TITLE_SIZE := Design.TITLE_SIZE
const MODAL_BODY_SIZE := Design.BODY_SIZE
const MODAL_SMALL_SIZE := Design.DETAIL_SIZE
const MODAL_CTA_SIZE := Design.CTA_SIZE
# Schede della vista Rete (issue #43), nell'ordine dei pulsanti.
const NETWORK_TABS := ["Panoramica", "Concessioni", "Sede", "Distributori", "Contabilità", "Domanda"]
const DATA_CHIPS := ["Nessuno", "Domanda", "Scorte", "Canoni", "Usura", "Rete"]
const DATA_LEGENDS := [
	"Prestigio: verde alto · giallo neutro · rosso basso",
	"Domanda: verde coperta · arancio parziale · rosso scoperta · grigio non analizzata o non applicabile",
	"Scorte: verde ok · arancio basse o vuote · rosso guasto · grigio senza distributori",
	"Canoni: giallo bassi · arancio alti · grigio non applicabile",
	"Usura: verde condizione ≥60 · arancio 30–59 · rosso <30 · grigio senza distributori",
	# Issue #64: il chip «Distanza» diventa «Rete» (l'interno resta "distance"):
	# lotti per efficienza stradale dalla sede + anelli del raggio (R, 1,5R, 2R).
	"Rete: lotti per efficienza stradale dalla sede (verde 100% · verde chiaro 85% · arancio 70% · rosso 55%) · cerchi = raggio stradale (R, 1,5R, 2R) · tocca una sede per isolarla",
]
const CONCESSION_WARNING_DAYS := 3
# Testi fissi della sezione Commerciale: requisiti documentati e avvertenza
# di fallback sulle stime (quando il core fornisce il proprio disclaimer,
# viene mostrato quello).
const COMMERCIALE_REQUISITI := "Requisiti: 1 sede operativa · 3 distributori attivi su 2 concessioni"
const COMMERCIALE_STIME_NOTA := "Stime indicative basate su ipotesi; nessuna garanzia di risultato."
const TRAFFIC_TOOLTIP := "Transito stimato per il prossimo turno: passaggi di base del luogo × ritmo del giorno."
const DEMAND_TOOLTIP := "Domanda al listino = transito × attrattiva del prodotto × fattore reputazione × conversione × bonus preferiti, entro il tetto giornaliero."


# --- Target touch portrait (v0.7.0, audit P1-5; testo #27) -------------------
# In PORTRAIT i controlli interattivi della card menu, dei modal e dei
# pannelli raggiungono un'altezza minima di 44 px (linea guida industry per
# il dito); in LANDSCAPE il look e le size restano INVARIATI (mouse).
# L'altezza si applica scansionando gli alberi live (menu, modal, pannello)
# sia quando il layout viene applicato (resize) sia dopo ogni rebuild, così
# i controlli costruiti DOPO una rotazione ricevono comunque la misura.
# Testo (issue #27): in portrait i minimi sono 12 px per le etichette e
# 14 px per i pulsanti — NON più 15 — così i modali mantengono la gerarchia
# del desktop (titolo 16, corpo 13, dettagli 12, CTA 15) invece di forzare
# tutto a 15 px su schermo mobile.
const TOUCH_MIN_HEIGHT := 44.0
const MOBILE_TEXT_SIZE := 12
const MOBILE_BUTTON_TEXT_SIZE := 14
# BaseButton copre Button; LineEdit/OptionButton/CheckBox/HSlider sono a loro
# volta target touch (il seed input, il selettore prodotto, gli slider).
const TOUCH_CLASSES := ["BaseButton", "LineEdit", "OptionButton", "CheckBox", "HSlider"]


# Il menu mantiene target da 44 px a prescindere dall'orientamento; pannello
# e modale conservano il layout compatto landscape. Nessuna modifica alle larghezze.
func _apply_touch_heights(portrait: bool) -> void:
	for root in [menu_root, modal_panel, panel]:
		if root == null:
			continue
		var h := TOUCH_MIN_HEIGHT if portrait or root == menu_root else 0.0
		for cls in TOUCH_CLASSES:
			for c in root.find_children("*", cls, true, false):
				c.custom_minimum_size.y = maxf(h, float(c.get_meta("desktop_min_height", 0.0)))
		for node in root.find_children("*", "Label", true, false):
			var label := node as Label
			_scale_mobile_text(label, portrait, MOBILE_TEXT_SIZE)
			if label.get_parent() is VBoxContainer:
				if not label.has_meta("desktop_wrap"):
					label.set_meta("desktop_wrap", label.autowrap_mode)
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if portrait else int(label.get_meta("desktop_wrap"))
		for node in root.find_children("*", "Button", true, false):
			_scale_mobile_text(node as Button, portrait, MOBILE_BUTTON_TEXT_SIZE)
		_prepare_touch_scrolls(root)
	for chip in data_chips:
		chip.custom_minimum_size.y = TOUCH_MIN_HEIGHT if portrait else 0.0


# --- Scorrimento touch su liste di pulsanti (issue #59) ----------------------
# Su mobile un Button con mouse_filter STOP (default) intercetta il tocco e
# lo ScrollContainer non riceve il trascinamento: gli elenchi fatti di soli
# pulsanti non scorrono. I pulsanti dentro uno ScrollContainer passano a
# MOUSE_FILTER_PASS (il click resta) e il deadzone distingue tap e scroll;
# quando parte lo scorrimento i pulsanti della lista vengono sospesi per
# evitare click accidentali al rilascio del dito.
const SCROLL_DEADZONE := 12


func _make_scroll_touch_friendly(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	scroll.scroll_deadzone = maxi(scroll.scroll_deadzone, SCROLL_DEADZONE)
	if not bool(scroll.get_meta("touch_scroll_wired", false)):
		scroll.set_meta("touch_scroll_wired", true)
		scroll.scroll_started.connect(_on_scroll_started.bind(scroll))
		scroll.scroll_ended.connect(_on_scroll_ended.bind(scroll))


func _prepare_touch_scrolls(root: Node) -> void:
	if root == null:
		return
	var scrolls: Array = []
	if root is ScrollContainer:
		scrolls.append(root)
	scrolls.append_array(root.find_children("*", "ScrollContainer", true, false))
	for node in scrolls:
		var scroll := node as ScrollContainer
		if scroll == null:
			continue
		_make_scroll_touch_friendly(scroll)
		for child in scroll.find_children("*", "", true, false):
			if child is OptionButton:
				continue
			if child is Button:
				var b := child as Button
				b.mouse_filter = Control.MOUSE_FILTER_PASS
				b.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE


func _on_scroll_started(scroll: ScrollContainer) -> void:
	# Solo trascinamento (touch o mouse premuto), non la rotellina desktop.
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			and not DisplayServer.is_touchscreen_available():
		return
	_scroll_guard_suspend(scroll)


# Sospende i pulsanti della lista mentre si scorre (usata anche dai test).
func _scroll_guard_suspend(scroll: ScrollContainer) -> void:
	var saved: Array = []
	for node in scroll.find_children("*", "", true, false):
		if node is OptionButton:
			continue
		if node is Button:
			var b := node as Button
			if b.visible and not b.disabled:
				saved.append(b)
				b.disabled = true
	scroll.set_meta("scroll_guard_disabled", saved)


func _on_scroll_ended(scroll: ScrollContainer) -> void:
	var saved: Variant = scroll.get_meta("scroll_guard_disabled", [])
	if saved is Array:
		for item in saved:
			if is_instance_valid(item):
				(item as Button).disabled = false
	scroll.set_meta("scroll_guard_disabled", [])


func _scale_mobile_text(control: Control, portrait: bool, minimum: int) -> void:
	if not control.has_meta("desktop_has_font"):
		control.set_meta("desktop_has_font", control.has_theme_font_size_override("font_size"))
		control.set_meta("desktop_font", control.get_theme_font_size("font_size"))
	var original := int(control.get_meta("desktop_font"))
	if portrait:
		control.add_theme_font_size_override("font_size", maxi(minimum, original))
	elif bool(control.get_meta("desktop_has_font")):
		control.add_theme_font_size_override("font_size", original)
	else:
		control.remove_theme_font_size_override("font_size")


# Come sopra ma con la size REALE del viewport: si usa dopo i rebuild di
# modal/pannello, che possono avvenire in qualsiasi momento (game.changed).
func _refresh_touch_heights() -> void:
	_apply_touch_heights(is_portrait_vp(get_viewport().get_visible_rect().size))


# --- Top bar portrait a due righe (v0.7.0) ------------------------------------
# In portrait (es. 430×930) la riga singola trabocca: il CTA viene tagliato
# dal bordo destro e Rete/Menu escono dal viewport (non raggiungibili col
# dito). La banda scura passa a DUE righe — status sopra
# (cassa/giorno/reputazione/seme), azioni sotto (Avanza giorno, Auto, Rete,
# Menu) — con i pulsanti azioni a ≥44 px (P1-5) e il CTA giallo
# invariato. Le righe vivono in hud_top_v dentro la banda; i pulsanti sono
# ri-parentati tra hud_top_h e hud_top_actions SOLO quando serve (guardia
# sul parent: resize ripetuti nella stessa orientazione non duplicano né
# ri-agganciano nodi, gli handler restano collegati una sola volta).
# In landscape struttura e look restano INVARIATI (riga singola, banda 44).
const TOP_ACTIONS_SEP := 4     # separazione tra i pulsanti della riga azioni
const TOP_ROWS_SEP := 4        # separazione tra le due righe della banda
const TOP_NOTICES_GAP := 2.0   # la VBox notices parte 2 px sotto la banda

func _apply_top_bar_layout(portrait: bool) -> void:
	var actions: Array[Control] = [next_day, next_day_badge, auto_day, btn_network, btn_gazette, gazette_badge, btn_menu]
	if portrait:
		if hud_top_actions == null:
			hud_top_actions = HBoxContainer.new()
			hud_top_actions.add_theme_constant_override("separation", TOP_ACTIONS_SEP)
			hud_top_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hud_top_v = VBoxContainer.new()
			hud_top_v.add_theme_constant_override("separation", TOP_ROWS_SEP)
			hud_top_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Ri-parenting idempotente: Godot 4 VIETA add_child su un nodo che ha
		# già un parent, quindi si stacca prima con remove_child; la guardia
		# sul parent fa sì che resize ripetuti nella stessa orientazione non
		# facciano nulla (niente duplicazioni, handler intatti).
		if hud_top_h.get_parent() != hud_top_v:
			if hud_top_h.get_parent() != null:
				hud_top_h.get_parent().remove_child(hud_top_h)
			hud_top_v.add_child(hud_top_h)
		# Ordine fisso delle righe: status SOPRA, azioni SOTTO. Dopo un flip
		# landscape il ri-inserimento di top_h arriverebbe in coda (righe
		# inverse), quindi si forza l'indice 0.
		if hud_top_v.get_child_count() > 1 and hud_top_v.get_child(0) != hud_top_h:
			hud_top_v.move_child(hud_top_h, 0)
		if hud_top_v.get_parent() != hud_top_band:
			if hud_top_v.get_parent() != null:
				hud_top_v.get_parent().remove_child(hud_top_v)
			hud_top_band.add_child(hud_top_v)
		# La riga azioni vive nel VBox, sotto la riga status.
		if hud_top_actions.get_parent() != hud_top_v:
			if hud_top_actions.get_parent() != null:
				hud_top_actions.get_parent().remove_child(hud_top_actions)
			hud_top_v.add_child(hud_top_actions)
		for b in actions:
			if b.get_parent() != hud_top_actions:
				if b.get_parent() != null:
					b.get_parent().remove_child(b)
				hud_top_actions.add_child(b)
			if b is Button:
				b.custom_minimum_size.y = TOUCH_MIN_HEIGHT
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Banda alta ESATTamente le due righe (minimi reali dei contenuti,
		# font già impostati da _layout_responsive PRIMA di questa chiamata):
		# nessuno stretching verticale, i target restano 44 px.
		var rows_h := hud_top_h.get_combined_minimum_size().y \
				+ hud_top_actions.get_combined_minimum_size().y + TOP_ROWS_SEP
		hud_top_band.offset_bottom = 8.0 + rows_h
	else:
		# Landscape invariato: le azioni tornano in hud_top_h (in coda, dopo
		# lo spacer — ordine originale), la banda resta a riga singola.
		for b in actions:
			if b.get_parent() != hud_top_h:
				if b.get_parent() != null:
					b.get_parent().remove_child(b)
				hud_top_h.add_child(b)
			if b is Button:
				b.custom_minimum_size.y = 0.0
				b.size_flags_horizontal = Control.SIZE_FILL
		if hud_top_v != null and hud_top_v.get_parent() != null:
			hud_top_v.remove_child(hud_top_h)      # riga status fuori dal VBox
			hud_top_band.add_child(hud_top_h)
			hud_top_band.remove_child(hud_top_v)   # il VBox resta in memoria
		hud_top_band.offset_bottom = 52.0
	# La VBox notices (hint band + save) parte SEMPRE sotto la banda:
	# y=54 in landscape (52+2), più in basso con la banda a due righe.
	hud_notices.offset_top = hud_top_band.offset_bottom + TOP_NOTICES_GAP


func _ready() -> void:
	_design_theme = Design.build()
	theme = _design_theme
	_sync_web_canvas_scale()
	game = get_node("/root/Game")
	game.save_failed.connect(_on_save_failed)
	price_save_timer = Timer.new()
	price_save_timer.one_shot = true
	price_save_timer.wait_time = 0.3
	price_save_timer.timeout.connect(_save_price)
	add_child(price_save_timer)
	# Audio (v0.5.0): pool, impostazioni salvate e volumi applicati PRIMA
	# del menu, così gli slider partono dai volumi caricati.
	_build_audio()
	_load_impostazioni()
	_applica_volumi()
	_applica_stato_musica()
	# Demo per screenshot/test: vince il bando alla Stazione, piazza e rifornisce.
	if _debug_hooks and not OS.get_environment("VT_DEMO").is_empty():
		# Nessuna sessione di salvataggio: il demo non sovrascrive i progressi.
		game._reset_state()
		# VT_DEMO_SEED permette di confrontare layout procedurali ripetibili,
		# incluso lo 0 (nel menu reale 0 richiede invece un seme casuale).
		var demo_seed := OS.get_environment("VT_DEMO_SEED")
		game.seed = int(demo_seed) if demo_seed.is_valid_int() else 12345
		# Il demo gira sullo stesso mondo di una nuova partita.
		# _reset_state riporta al world dei salvataggi
		# (CURRENT_WORLD), quindi si forza LATEST_WORLD e si reiniziano le
		# locazioni PRIMA di bando/sede/macchina. Solo con VT_DEMO: il flusso
		# normale e i test headless restano invariati.
		game.world_version = GameData.LATEST_WORLD
		game._init_locations()
		game.submit_bid("station", game.rival_bid("station"))
		game.buy_hq("hq_centro")
		game.manage_warehouse("hq_centro", "buy")
		game.buy_machine("station", "hq_centro")
		game.restock("station")
		playing = true
	_build_world()
	_build_hud()
	_build_panel()
	_build_modal()
	_build_menu()
	_setup_fullscreen()
	menu_root.visibility_changed.connect(_sync_navigation_input)
	_world_identity = Vector2i(int(game.world_version), int(game.seed))
	# Layout responsivo (v0.6.0): si applica alla size REALE del viewport e
	# si riapplica a ogni cambio di size (resize desktop, rotazione mobile).
	# Il segnale è guidato dal sistema: niente rifit a ogni frame (niente
	# jitter), solo quando la size cambia davvero.
	get_viewport().size_changed.connect(_apply_responsive_layout)
	if OS.has_feature("web"):
		get_viewport().size_changed.connect(_sync_web_canvas_scale, CONNECT_DEFERRED)
	_apply_responsive_layout()
	game.changed.connect(_on_changed)
	_refresh()
	_sync_city_clock(true)
	# Debug per screenshot/test: apre il modal di una locazione.
	# VT_MODAL=<id> apre il modal; VT_SCADUTA=<id> forza prima la scadenza.
	var vt_modal: String = OS.get_environment("VT_MODAL") if _debug_hooks else ""
	if not vt_modal.is_empty():
		var mloc: Dictionary = game._location(vt_modal)
		if not mloc.is_empty():
			# VT_SCADUTA: sblocca prima e forza la scadenza, per mostrare il modal "rinnovo".
			if OS.get_environment("VT_SCADUTA") == vt_modal:
				if String(mloc["tipo"]) == "pubblico":
					game.submit_bid(vt_modal, game.rival_bid(vt_modal))
				else:
					game.sign_agreement(vt_modal)
				var mc: Dictionary = mloc["concessione"]
				mc["scade_al"] = game.day - 3
				mc["scaduta"] = true
			_on_district_clicked(vt_modal)
	# Debug per screenshot (issue #64): VT_OVERLAY=<mode> seleziona lo strato
	# dati (es. «distance» per l'overlay «Rete» con anelli e pannello) e
	# VT_FOCUS=<site_id> isola la copertura di una sede nel dettaglio HUD.
	var vt_overlay: String = OS.get_environment("VT_OVERLAY") if _debug_hooks else ""
	if not vt_overlay.is_empty() and vt_overlay in CityMapScript.DATA_MODES:
		_select_data_overlay(CityMapScript.DATA_MODES.find(vt_overlay))
	var vt_focus: String = OS.get_environment("VT_FOCUS") if _debug_hooks else ""
	if not vt_focus.is_empty():
		city_map.set_coverage_focus(vt_focus)
		_refresh_coverage_panel()
	if vt_modal.is_empty() and (not _debug_hooks or OS.get_environment("VT_DEMO").is_empty()):
		_show_menu()
	_build_day_flash()
	_build_splash()
	# Smoke test portrait (v0.6.0): con VT_SMOKE_PORTRAIT=1 la finestra viene
	# portata in verticale (430×930; stretch disattivato: viewport = finestra)
	# e il gioco si chiude da solo dopo ~5 s: verifica best-effort che
	# l'adattamento portrait non produca errori di script.
	if _debug_hooks and OS.get_environment("VT_SMOKE_PORTRAIT") == "1":
		get_window().size = Vector2i(430, 930)
		var smoke_timer := get_tree().create_timer(5.0)
		smoke_timer.timeout.connect(get_tree().quit)
	if _debug_hooks and not OS.get_environment("VT_DEMO").is_empty():
		# Inquadratura ravvicinata opzionale per gli screenshot del demo.
		var detail: Dictionary = city_map._district_by_id(OS.get_environment("VT_DEMO_DETAIL"))
		if not detail.is_empty():
			_focus_demo_lot.call_deferred(detail["rect"])


func _focus_demo_lot(lot: Rect2) -> void:
	city_map.camera.zoom = Vector2.ONE * maxf(1.2, city_map.camera.zoom.x)
	city_map.center_camera_on(lot.get_center() * MapData.TILE)


func _exit_tree() -> void:
	if _web_fullscreen_available:
		JavaScriptBridge.eval("window.vendingFullscreen.dispose()", true)
	# Stop pulito della musica (nessun playback pendente all'uscita/test).
	if _player_musica != null and _player_musica.playing:
		_player_musica.stop()
	# In landscape il contenitore portrait è staccato, ma conservato per la
	# prossima rotazione. Se chiudiamo ora non è figlio di Main.
	if is_instance_valid(hud_top_v) and hud_top_v.get_parent() == null:
		hud_top_v.free()


# --- Splash, transizioni e micro-animazioni (issue #61, v0.22) ----------------
# Solo presentazione: in headless (test) e con gli hook screenshot VT_* non
# viene costruito, e con VT_REDUCE_MOTION le animazioni restano minime.

func _build_splash() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _debug_hooks and (not OS.get_environment("VT_SHOT").is_empty() \
			or not OS.get_environment("VT_DEMO").is_empty() \
			or not OS.get_environment("VT_MODAL").is_empty() \
			or not OS.get_environment("VT_SMOKE_PORTRAIT").is_empty()):
		return
	splash_layer = CanvasLayer.new()
	splash_layer.layer = 10
	splash_layer.name = "SplashLayer"
	add_child(splash_layer)
	var root := ColorRect.new()
	root.color = Color(0.039, 0.055, 0.086, 1.0)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	splash_layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	art.texture = SPLASH_ART
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# La schermata iniziale resta finché il giocatore non preme «Inizia»
	# (niente timer automatico: prima spariva troppo in fretta).
	var start := Button.new()
	start.name = "SplashStart"
	start.text = "Inizia"
	start.tooltip_text = "Apri il menu principale"
	start.custom_minimum_size = Vector2(220, 56)
	start.add_theme_font_size_override("font_size", 18)
	_style_top_cta(start)
	start.pressed.connect(_dismiss_splash)
	root.add_child(start)
	start.anchor_left = 0.5
	start.anchor_right = 0.5
	start.anchor_top = 1.0
	start.anchor_bottom = 1.0
	start.offset_left = -110.0
	start.offset_right = 110.0
	start.offset_top = -104.0
	start.offset_bottom = -48.0
	splash_root = root
	start.grab_focus()
	_sync_navigation_input()
	_splash_art = art
	_layout_splash_art()


# Splash responsive (fix mobile v0.24): su portrait usa l'arte verticale
# dedicata in cover se disponibile; in mancanza (o in landscape) mostra il
# 16:9 in contain centrato, mai tagliato ai lati. Il colore di fondo del
# root (#0a0e16) coincide con i bordi bassi dello splash.
func _layout_splash_art() -> void:
	if _splash_art == null or not is_instance_valid(_splash_art):
		return
	var portrait := is_portrait_vp(get_viewport_rect().size)
	if portrait and ResourceLoader.exists(SPLASH_ART_PORTRAIT_PATH):
		var res: Resource = load(SPLASH_ART_PORTRAIT_PATH)
		if res is Texture2D:
			_splash_art.texture = res as Texture2D
			_splash_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			return
	_splash_art.texture = SPLASH_ART
	_splash_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if portrait \
			else TextureRect.STRETCH_KEEP_ASPECT_COVERED


func _dismiss_splash() -> void:
	if splash_root == null or not is_instance_valid(splash_root) or _splash_closing:
		return
	_splash_closing = true
	var root := splash_root
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var start := root.get_node_or_null("SplashStart") as Button
	if start != null:
		start.disabled = true
		start.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layer := splash_layer
	splash_root = null
	_splash_art = null
	_sync_navigation_input()
	if menu_root.visible:
		_focus_menu_entry()
	if layer == null or not is_instance_valid(layer):
		return
	if DisplayServer.get_name() == "headless" or OS.has_environment("VT_REDUCE_MOTION"):
		layer.queue_free()
		return
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "modulate:a", 0.0, 0.32)
	tw.tween_callback(layer.queue_free)


func _build_day_flash() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 3
	layer.name = "DayFlashLayer"
	add_child(layer)
	day_flash = ColorRect.new()
	day_flash.color = Color(0.98, 0.88, 0.60, 0.0)
	day_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(day_flash)
	day_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _flash_day_change() -> void:
	if day_flash == null or DisplayServer.get_name() == "headless" \
			or OS.has_environment("VT_REDUCE_MOTION"):
		return
	if _day_flash_tween != null and _day_flash_tween.is_valid():
		_day_flash_tween.kill()
	day_flash.color = Color(0.98, 0.88, 0.60, 0.16)
	_day_flash_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_day_flash_tween.tween_property(day_flash, "color:a", 0.0, 0.38)


func _pulse_cash_label(up: bool) -> void:
	if cash_label == null or DisplayServer.get_name() == "headless" \
			or OS.has_environment("VT_REDUCE_MOTION"):
		return
	var prev: Tween = cash_label.get_meta("pulse", null) if cash_label.has_meta("pulse") else null
	if prev != null and prev.is_valid():
		prev.kill()
	cash_label.modulate = Color(1.45, 1.45, 1.45, 1.0) if up else Color(1.45, 0.85, 0.80, 1.0)
	var tw := cash_label.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(cash_label, "modulate", Color.WHITE, 0.45)
	cash_label.set_meta("pulse", tw)


# --- Mondo ------------------------------------------------------------------

func _build_world() -> void:
	city_map = CityMapScript.new()
	city_map.machine_clicked.connect(_on_machine_clicked)
	city_map.machine_slot_clicked.connect(_on_machine_clicked)
	city_map.district_clicked.connect(_on_district_clicked)
	city_map.hq_site_clicked.connect(_on_hq_site_clicked)
	add_child(city_map)
	city_activity_layer = CityActivity.new()
	city_activity_layer.z_index = 1
	city_activity_layer.show_activity(false)
	city_map.add_child(city_activity_layer)


# --- HUD --------------------------------------------------------------------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)

	var root := Control.new()
	_hud_root = root
	root.theme = _design_theme
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	# Barra superiore
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", Design.box(Design.INK, Design.EDGE, 12, 5, 0, 5))
	top.anchor_left = 0.0
	top.anchor_top = 0.0
	top.anchor_right = 1.0
	top.anchor_bottom = 0.0
	top.offset_left = 8.0
	top.offset_top = 8.0
	top.offset_right = -8.0
	top.offset_bottom = 52.0
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	hud_top_band = top

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 8)
	top_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_h)
	hud_top_h = top_h

	cash_label = _label("", 20)
	forecast_label = _label("", MODAL_SMALL_SIZE)
	day_label = _label("", 20)
	rep_label = _label("", 20)
	rep_label.tooltip_text = "Reputazione (0–100): più è alta, più vendi e sblocca i bandi pubblici."
	rep_label.mouse_filter = Control.MOUSE_FILTER_PASS
	# Icone disegnate in codice: le emoji non sono nel font predefinito e
	# senza font di sistema (es. Web) restavano vuote (es. «⭐ 75/100»).
	_add_top_stat(top_h, 0, cash_label)
	cash_label.get_parent().add_child(forecast_label)
	forecast_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	forecast_label.custom_minimum_size.x = 108
	_add_top_stat(top_h, 1, day_label)
	_add_top_stat(top_h, 2, rep_label)

	# Seme di partita (v0.5.0): base deterministica dei layout di mappa
	# alternativi. Etichetta discreta, aggiornata in _refresh().
	seed_label = _label("", 13)
	# "Seme: ..." è testo secondario (audit P1-4): grigio opaco COL_DIM,
	# leggibile su qualsiasi fondale della barra top.
	seed_label.modulate = COL_DIM
	top_h.add_child(seed_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_child(spacer)

	next_day = Button.new()
	# «»» è nel font di fallback; «▶» (U+25B6) no (issue #14).
	next_day.text = "Avanza giorno  »"
	next_day.add_theme_font_size_override("font_size", 15)
	# CTA primario del turno (v0.7.0, audit P2-6): accento giallo come i CTA
	# dei modal, testo scuro e varianti hover/pressed; lo stato disabilitato
	# resta leggibile con COL_DIM su grigio scuro — il font_disabled_color di
	# tema stava sotto AA (audit P1-4).
	_style_top_cta(next_day)
	# Handler dedicato (v0.5.0): prima della simulazione salva i flag guasto,
	# dopo confronta per triggerare i suoni di guasto/incassi (vedi _on_next_day).
	_wire_action(next_day, _on_next_day)
	top_h.add_child(next_day)
	next_day_badge = _pending_badge(top_h)
	auto_day = Button.new()
	auto_day.custom_minimum_size.x = 50
	_style_secondary(auto_day)
	_wire_action(auto_day, _toggle_auto_day)
	top_h.add_child(auto_day)

	# Secondari top-right (v0.7.0, audit P2-6): outline tenue e sfondo
	# trasparente per la gerarchia — il CTA del turno resta l'unico accento.
	# Riferimenti di membro: in portrait vivono nella riga azioni della top
	# bar a due righe (ri-parenting in _apply_top_bar_layout).
	btn_network = Button.new()
	btn_network.text = "Rete"
	btn_network.tooltip_text = "Apri il riepilogo della tua rete"
	btn_network.accessibility_name = "Apri il riepilogo della rete"
	_style_secondary(btn_network)
	_wire_action(btn_network, _show_network)
	top_h.add_child(btn_network)

	btn_gazette = Button.new()
	btn_gazette.text = "Gazzetta"
	btn_gazette.accessibility_name = "Apri la Gazzetta del giorno"
	_style_secondary(btn_gazette)
	_wire_action(btn_gazette, _show_gazette)
	top_h.add_child(btn_gazette)
	gazette_badge = _pending_badge(top_h)

	btn_menu = Button.new()
	btn_menu.text = "Menu"
	_style_secondary(btn_menu)
	_wire_action(btn_menu, _show_menu)
	top_h.add_child(btn_menu)

	hud_notices = VBoxContainer.new()
	root.add_child(hud_notices)
	hud_notices.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	hud_notices.offset_left = 12.0
	hud_notices.offset_top = 54.0
	hud_notices.offset_right = -12.0
	hud_notices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_data_chips()
	_build_coverage_panel()
	auto_progress = ProgressBar.new()
	auto_progress.max_value = AUTO_DAY_SECONDS
	auto_progress.step = 0.0
	auto_progress.show_percentage = false
	auto_progress.custom_minimum_size.y = 4.0
	auto_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_progress.hide()
	city_clock_label = _label("", 13)
	city_clock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	city_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	city_clock_band = PanelContainer.new()
	city_clock_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var clock_bg := Design.box(Design.SURFACE, Design.EDGE, 8, 8, 2, 2)
	city_clock_band.add_theme_stylebox_override("panel", clock_bg)
	city_clock_band.hide()
	hud_notices.add_child(city_clock_band)
	var clock_stack := VBoxContainer.new()
	clock_stack.add_theme_constant_override("separation", 2)
	clock_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	city_clock_band.add_child(clock_stack)
	var clock_row := HBoxContainer.new()
	clock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_row.add_theme_constant_override("separation", 6)
	city_clock_badge = _hud_icon(3)
	clock_row.add_child(city_clock_badge)
	city_clock_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clock_row.add_child(city_clock_label)
	clock_stack.add_child(clock_row)
	clock_stack.add_child(auto_progress)
	city_events_band = PanelContainer.new()
	city_events_band.mouse_filter = Control.MOUSE_FILTER_PASS
	var events_bg := Design.box(Design.SURFACE, Color("#6a5a46"), 8, 8, 3, 3)
	city_events_band.add_theme_stylebox_override("panel", events_bg)
	city_events_label = RichTextLabel.new()
	city_events_label.bbcode_enabled = true
	city_events_label.add_theme_font_size_override("normal_font_size", 13)
	city_events_label.fit_content = true
	city_events_label.scroll_active = false
	city_events_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	city_events_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	city_events_band.add_child(city_events_label)
	city_events_band.hide()
	hud_notices.add_child(city_events_band)
	guide_label = _label("", 15)
	save_notice = _label("", 14)
	for notice in [guide_label, save_notice]:
		notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notice.hide()
	save_notice.add_theme_stylebox_override("normal", Design.box(Design.SURFACE, Design.WARN))
	# Hint su banda opaca propria (v0.7.0, audit grafico P1-2): sopra la mappa
	# le etichette dei quartieri trapassano il testo senza sfondo; la banda
	# scura (#14161C, alpha pieno, padding 6×10, angoli leggeri) lo rende
	# leggibile su qualsiasi fondale. Resta subito sotto la barra top (la VBox
	# notices segue l'altezza della banda: y=54 in landscape, più in basso in
	# portrait a due righe — vedi _apply_top_bar_layout); le etichette in
	# mappa NON si toccano (CityMap fuori scope). La visibilità segue la
	# label in _refresh.
	guide_band = PanelContainer.new()
	guide_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_sb := Design.box(Design.SURFACE, Design.EDGE, 8, 10, 4)
	guide_band.add_theme_stylebox_override("panel", band_sb)
	hud_notices.add_child(guide_band)
	guide_band.add_child(guide_label)
	hud_notices.add_child(save_notice)

	# Registro eventi (in basso)
	var log_panel := PanelContainer.new()
	log_panel.anchor_left = 0.0
	log_panel.anchor_top = 1.0
	log_panel.anchor_right = 1.0
	log_panel.anchor_bottom = 1.0
	log_panel.offset_left = 8.0
	log_panel.offset_top = -98.0
	log_panel.offset_right = -8.0
	log_panel.offset_bottom = -28.0
	log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_panel)
	self.log_panel = log_panel

	log_label = RichTextLabel.new()
	log_label.scroll_following = true
	log_label.selection_enabled = false
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_label.add_theme_font_size_override("normal_font_size", 13)
	log_panel.add_child(log_label)
	_build_minimap(root)

	var version: String = ProjectSettings.get_setting("application/config/version")
	var build_timestamp: String = ProjectSettings.get_setting("application/config/build_timestamp")
	var build_layer := CanvasLayer.new()
	build_layer.layer = 5
	add_child(build_layer)
	var build_label := _label("v%s · %s" % [version, build_timestamp], 12)
	build_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_label.add_theme_color_override("font_outline_color", Color.BLACK)
	build_label.add_theme_constant_override("outline_size", 4)
	build_layer.add_child(build_label)
	build_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 8)
	self.build_label = build_label


func _pending_badge(parent: Control) -> Label:
	var badge := _label("", MODAL_SMALL_SIZE)
	var bg := Design.box(COL_ALERT, COL_ALERT.lightened(0.25), 6, 4, 1)
	badge.add_theme_stylebox_override("normal", bg)
	badge.add_theme_color_override("font_color", Color8(20, 22, 28))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.hide()
	parent.add_child(badge)
	return badge


func _build_data_chips() -> void:
	var strip := PanelContainer.new()
	strip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_notices.add_child(strip)
	var contents := VBoxContainer.new()
	contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
	contents.add_theme_constant_override("separation", 2)
	strip.add_child(contents)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 4)
	contents.add_child(row)
	row.add_child(_label("Dati", MODAL_SMALL_SIZE))
	for i in DATA_CHIPS.size():
		var chip := Button.new()
		chip.text = DATA_CHIPS[i]
		chip.toggle_mode = true
		chip.accessibility_name = "Strato dati: " + chip.text
		_wire_action(chip, _select_data_overlay.bind(i))
		row.add_child(chip)
		data_chips.append(chip)
	data_legend = _add_summary_line(contents, "", MODAL_SMALL_SIZE)
	data_legend.modulate = COL_DIM
	_select_data_overlay(0)


func _select_data_overlay(index: int) -> void:
	_coverage_return.clear()
	city_map.set_data_overlay(CityMapScript.DATA_MODES[index])
	for i in data_chips.size():
		var chip := data_chips[i]
		chip.set_pressed_no_signal(i == index)
		Design.style_button(chip, "selected" if i == index else "secondary", 5, 4, MODAL_SMALL_SIZE)
	data_legend.text = DATA_LEGENDS[index]
	# Issue #64: fuori da «Rete» il focus di copertura si azzera (il pannello
	# resta nascosto); ri-selezionando «Rete» il focus precedente resta valido.
	if CityMapScript.DATA_MODES[index] != "distance":
		city_map.set_coverage_focus("")
	_refresh_coverage_panel()


# --- Pannello copertura «Rete» (issue #64) ------------------------------------
# Coppia compatta di pulsanti (issue #64): in Godot 4.x BoxContainer.vertical
# è in sola lettura, quindi la scatola si sceglie in base all'orientamento:
# in portrait si impila (le etichette non si tagliano a 414 px), in landscape
# resta affiancata. Usata dai modal sede e dal dettaglio copertura.
func _pair_box(portrait: bool) -> BoxContainer:
	var box: BoxContainer = VBoxContainer.new() if portrait else HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	return box

# Costruito una sola volta in _build_hud (nascosto): il contenuto viene
# ricostruito a ogni _refresh_coverage_panel (cambio strato, game.changed,
# isolamento/anteprima). Due modalità:
#  - lista (focus vuoto): una riga pulsante per ogni sede posseduta (max 12),
#    tocco = isola la sede sulla mappa;
#  - dettaglio (focus attivo): nome, livello, raggio, squadre, fasce, coperte;
#    in anteprima (potenziamento/acquisto/trasferimento) note su hq_coverage_next
#    e anelli tratteggiati; azioni «Tutte le sedi», «Inquadra», «Scheda sede».
func _build_coverage_panel() -> void:
	coverage_panel = PanelContainer.new()
	coverage_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var frame := Design.box(Design.SURFACE, Design.EDGE, 10, 8, 6, 4)
	coverage_panel.add_theme_stylebox_override("panel", frame)
	coverage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_notices.add_child(coverage_panel)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 4)
	contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coverage_panel.add_child(contents)
	# Lista sedi: scroll verticale con target touch (i pulsanti ricostruiti a
	# ogni refresh ricevono MOUSE_FILTER_PASS in _refresh_coverage_list).
	coverage_list_scroll = ScrollContainer.new()
	coverage_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	coverage_list_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	coverage_list_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_make_scroll_touch_friendly(coverage_list_scroll)
	contents.add_child(coverage_list_scroll)
	coverage_list = VBoxContainer.new()
	coverage_list.add_theme_constant_override("separation", 4)
	coverage_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coverage_list.mouse_filter = Control.MOUSE_FILTER_PASS
	coverage_list_scroll.add_child(coverage_list)
	# Dettaglio focus/anteprima: ricostruito a ogni refresh.
	coverage_detail = VBoxContainer.new()
	coverage_detail.add_theme_constant_override("separation", 3)
	coverage_detail.visible = false
	contents.add_child(coverage_detail)
	coverage_panel.hide()


# Ricalcola visibilità e contenuto del pannello copertura. Chiamato da
# _select_data_overlay, _refresh (game.changed), isolamento/anteprima e dopo
# il layout responsivo. Il focus viene validato contro il core (id fuori dal
# catalogo o sede venduta a livello 0 => focus azzerato anche su CityMap).
func _refresh_coverage_panel() -> void:
	if coverage_panel == null or city_map == null:
		return
	var overlay: String = city_map.data_overlay
	var owner := get_viewport().gui_get_focus_owner()
	var previous_focus := _focus_key(owner) if owner != null and coverage_panel.is_ancestor_of(owner) else ""
	if not _coverage_return.is_empty() and _coverage_return["sites"] != _coverage_sites():
		_coverage_return.clear()
		city_map.set_coverage_focus("")
	var owned: Dictionary = {}
	var focus := ""
	var focus_level := 0
	if overlay == "distance":
		owned = city_map.get_coverage_owned()
		focus = city_map.get_coverage_focus()
		focus_level = city_map.get_coverage_focus_level()
		if not focus.is_empty():
			var cov: Dictionary = game.hq_coverage(focus, focus_level)
			if cov.is_empty() or (focus_level == 0 and not bool(cov["owned"])):
				focus = ""
				focus_level = 0
				city_map.set_coverage_focus("")
	var show := overlay == "distance" and (not owned.is_empty() or not focus.is_empty())
	coverage_panel.visible = show
	if show:
		if focus.is_empty():
			coverage_list_scroll.visible = true
			coverage_detail.visible = false
			_refresh_coverage_list(owned)
		else:
			coverage_list_scroll.visible = false
			coverage_detail.visible = true
			_refresh_coverage_detail(focus, focus_level)
		_apply_coverage_touch_heights(is_portrait_vp(get_viewport().get_visible_rect().size))
	if not previous_focus.is_empty() and _route.is_empty() and not menu_root.visible:
		var next := _find_action(coverage_panel, previous_focus)
		if next == null:
			var choices := _focus_controls(coverage_panel)
			next = choices[0] if not choices.is_empty() else data_chips[CityMapScript.DATA_MODES.find(overlay)]
		_focus_if_possible(next)


# Lista delle sedi possedute (focus vuoto): max COVERAGE_LIST_MAX_ROWS righe
# pulsanti con il riassunto di hq_coverage; il tocco isola la sede (nessun
# centraggio della camera: l'inquadratura resta dove l'ha messa il giocatore).
const COVERAGE_LIST_MAX_ROWS := 12


func _refresh_coverage_list(owned: Dictionary) -> void:
	for child in coverage_list.get_children():
		coverage_list.remove_child(child)
		child.queue_free()
	var ids: Array = game.owned_hq_ids()
	var shown := 0
	for sid: String in ids:
		if shown >= COVERAGE_LIST_MAX_ROWS:
			break
		var cov: Dictionary = owned.get(sid, {})
		if cov.is_empty():
			cov = game.hq_coverage(sid)
		if cov.is_empty():
			continue
		shown += 1
		var bands: Dictionary = cov["bands"]
		var row := Button.new()
		row.text = "%s · L%d · R%d · %d squadre · 100%%: %d · 85%%: %d · 70%%: %d · 55%%: %d" % [
			String(cov["name"]), int(cov["level"]), int(cov["radius"]), int(cov["teams"]),
			int(bands[100]), int(bands[85]), int(bands[70]), int(bands[55])]
		if bool(cov["no_teams"]):
			row.text += " · senza squadre"
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.tooltip_text = "Isola la copertura di %s sulla mappa" % String(cov["name"])
		row.add_theme_font_size_override("font_size", MODAL_SMALL_SIZE)
		Design.style_button(row, "secondary", 8, 4, MODAL_SMALL_SIZE)
		# Ricostruiti a ogni refresh: il wiring di _prepare_touch_scrolls (che
		# _apply_touch_heights non scansiona l'HUD) va riapplicato per riga.
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
		row.set_meta("nav_key", "coverage:" + sid)
		_wire_action(row, _isolate_coverage_site.bind(sid, 0))
		coverage_list.add_child(row)
	if ids.size() > shown:
		var more := _label("+%d altre sedi: gli anelli restano tutti sulla mappa." % (ids.size() - shown), MODAL_SMALL_SIZE)
		more.modulate = COL_DIM
		coverage_list.add_child(more)
	# Altezza del scroll: righe visibili, mai oltre ~210 px (il pannello non
	# deve coprire chip, minimap o barra top su 430×930).
	var row_h := TOUCH_MIN_HEIGHT + 4.0 if is_portrait_vp(get_viewport().get_visible_rect().size) else 34.0
	coverage_list_scroll.custom_minimum_size.y = clampf(maxi(shown, 1) * row_h, row_h, 210.0)


# Dettaglio del focus (sede isolata o anteprima what-if): tutte le cifre di
# hq_coverage + note su hq_coverage_next per il potenziamento.
func _refresh_coverage_detail(focus: String, level: int) -> void:
	for child in coverage_detail.get_children():
		coverage_detail.remove_child(child)
		child.queue_free()
	var cov: Dictionary = game.hq_coverage(focus, level) if level > 0 else game.hq_coverage(focus)
	if cov.is_empty():
		return
	var bands: Dictionary = cov["bands"]
	var preview := level > 0
	var upgrade := preview and bool(cov["owned"]) and int(cov["level"]) > int(cov["base_level"])
	var title := String(cov["name"]) if not preview else "Anteprima · %s" % String(cov["name"])
	coverage_detail.add_child(_label(title, MODAL_BODY_SIZE))
	var level_text := "Liv. %d" % int(cov["level"])
	if upgrade:
		level_text = "Liv. %d → Liv. %d" % [int(cov["base_level"]), int(cov["level"])]
	var line1 := "%s · Raggio %d tile" % [level_text, int(cov["radius"])]
	if preview and not bool(cov["owned"]):
		line1 = "Anteprima acquisto/trasferimento · %s" % line1
	_add_coverage_line(line1, Design.TEXT)
	if bool(cov["no_teams"]):
		_add_coverage_line("Senza squadre: non consegna", COL_ALERT)
	elif bool(cov["owned"]):
		_add_coverage_line("%d squadre operative" % int(cov["teams"]), Design.TEXT)
	_add_coverage_line(
			"100%%: %d · 85%%: %d · 70%%: %d · 55%%: %d" % [
				int(bands[100]), int(bands[85]), int(bands[70]), int(bands[55])], Design.TEXT)
	_add_coverage_line(
			"%d/%d locazioni coperte" % [int(cov["reachable"]), int(cov["locations"])], Design.TEXT)
	if upgrade:
		var nxt: Dictionary = game.hq_coverage_next(focus)
		if not nxt.is_empty():
			_add_coverage_line(
					"Anteprima Liv. %d: migliorano %d locazioni · %d entrano al 100%%" % [
						int(cov["level"]), int(nxt["improved"]), int(nxt["gained_100"])], Design.ACCENT)
			_add_coverage_line("Anelli tratteggiati = livello successivo", COL_DIM)
	var actions := _pair_box(is_portrait_vp(get_viewport().get_visible_rect().size))
	coverage_detail.add_child(actions)
	_hq_button(actions, "Tutte le sedi", _isolate_coverage_site.bind(""))
	_hq_button(actions, "Inquadra", _frame_coverage_site.bind(focus))
	if bool(cov["owned"]):
		var site := _hq_button(actions, "Scheda sede", _show_hq_site.bind(focus))
		site.set_meta("nav_key", "coverage_manage:" + focus)
	if not _coverage_return.is_empty():
		_hq_button(coverage_detail, "Torna alla scheda", _return_from_coverage)


# Riga di dettaglio del pannello copertura (autowrap, dimensione DETAIL): la
# aggiunge direttamente a coverage_detail (_add_summary_line fa l'add_child).
func _add_coverage_line(text: String, col: Color) -> Label:
	var label := _add_summary_line(coverage_detail, text, MODAL_SMALL_SIZE)
	label.modulate = col
	return label


# Isola (focus vuoto = tutte le sedi) una sede sotto l'overlay «Rete»: nessun
# centraggio della camera, solo anelli + pannello.
func _isolate_coverage_site(site_id: String, level := 0) -> void:
	_coverage_return.clear()
	city_map.set_coverage_focus(site_id, level)
	_refresh_coverage_panel()


# Inquadra la camera sul lotto della sede (pulsante «Inquadra» del dettaglio):
# l'overlay «Rete» resta aperto.
func _frame_coverage_site(site_id: String) -> void:
	var center: Vector2 = city_map.hq_site_world_center(site_id)
	if center != Vector2.ZERO:
		city_map.center_camera_on(center)


# Anteprima dalla scheda sede (issue #64): chiude il modal, porta sulla mappa
# l'overlay «Rete», isola la sede al livello indicato (0 = attuale) e inquadra.
func _show_coverage_preview(site_id: String, level_override := 0) -> void:
	if _route.is_empty():
		return
	var origin := _map_focus
	var origin_key := _map_focus_key
	_route["view"] = _capture_view(modal_panel)
	var preview := {
		"route": _route, "history": _route_history.duplicate(), "sites": _coverage_sites(),
		"overlay": _coverage_return.get("overlay", city_map.data_overlay),
		"focus": _coverage_return.get("focus", city_map.get_coverage_focus()),
		"level": _coverage_return.get("level", city_map.get_coverage_focus_level()),
		"opener": origin, "opener_key": origin_key,
	}
	_clear_navigation(false)
	_select_data_overlay(CityMapScript.DATA_MODES.find("distance"))
	_coverage_return = preview
	city_map.set_coverage_focus(site_id, level_override)
	_refresh_coverage_panel()
	_frame_coverage_site(site_id)
	_focus_if_possible(_find_action(coverage_detail, "Torna alla scheda"))


func _coverage_sites() -> Dictionary:
	var levels := {}
	for id in game.owned_hq_ids():
		levels[id] = int(game.hq_offer(id)["level"])
	return levels


func _return_from_coverage() -> void:
	var snapshot := _coverage_return.duplicate()
	if snapshot.is_empty():
		return
	_select_data_overlay(CityMapScript.DATA_MODES.find(snapshot["overlay"]))
	city_map.set_coverage_focus(snapshot["focus"], snapshot["level"])
	_refresh_coverage_panel()
	_route = snapshot["route"]
	_route_history.assign(snapshot["history"])
	_map_focus = snapshot["opener"]
	_map_focus_key = snapshot["opener_key"]
	if not _draw_route():
		_close_surface()


# Righe compatte di copertura per i modal sede (issue #64): raggio, fasce e
# locazioni coperte — stessi numeri dell'HUD e degli anelli sulla mappa.
func _coverage_line(cov: Dictionary, prefix := "") -> String:
	var bands: Dictionary = cov["bands"]
	var body := "R%d tile · 100%%: %d · 85%%: %d · 70%%: %d · 55%%: %d · %d/%d locazioni" % [
		int(cov["radius"]), int(bands[100]), int(bands[85]), int(bands[70]), int(bands[55]),
		int(cov["reachable"]), int(cov["locations"])]
	return (prefix + ": " + body) if not prefix.is_empty() else body


# Pulsante «Mostra raggio sulla mappa» dei modal sede (issue #64): apre
# l'anteprima di copertura al livello indicato (0 = livello attuale).
func _coverage_preview_btn(contents: Container, site_id: String, level_override := 0) -> Button:
	return _hq_button(contents, "Mostra raggio sulla mappa", _show_coverage_preview.bind(site_id, level_override))


# Target touch del pannello copertura: _apply_touch_heights non scansiona
# l'HUD, quindi le righe/pulsanti del pannello prendono 44 px in portrait
# (come il resto dell'UI mobile) e restano compatti in landscape.
func _apply_coverage_touch_heights(portrait: bool) -> void:
	if coverage_panel == null:
		return
	var h := TOUCH_MIN_HEIGHT if portrait else 30.0
	for node in coverage_panel.find_children("*", "Button", true, false):
		var button := node as Button
		button.custom_minimum_size.y = maxf(h, float(button.get_meta("desktop_min_height", 0.0)))


func _build_minimap(hud: Control) -> void:
	minimap_panel = PanelContainer.new()
	minimap_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var frame := Design.box(Design.SURFACE, Color("#557e80"), 12, 5, 5, 5)
	minimap_panel.add_theme_stylebox_override("panel", frame)
	hud.add_child(minimap_panel)

	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 3)
	minimap_panel.add_child(contents)
	minimap_view = Minimap.new()
	minimap_view.city = city_map
	minimap_view.custom_minimum_size = Vector2(145, 84)
	contents.add_child(minimap_view)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 4)
	contents.add_child(controls)
	map_zoom_out = _map_control("−", "Riduci lo zoom", controls, func() -> void: city_map.zoom_step(-1))
	map_zoom_reset = _map_control("Centra", "Ripristina l’inquadratura iniziale", controls,
			func() -> void: city_map.reset_camera_view())
	# Tasto «Sede» (issue #15): visibile solo con una sede acquistata
	# (aggiornato in _refresh), porta l'inquadratura sul lotto della sede.
	map_home = _map_control("Sede", "Centra la vista sulla tua sede", controls,
			func() -> void: _on_map_home_pressed())
	map_home.visible = false
	map_zoom_in = _map_control("+", "Ingrandisci la mappa", controls, func() -> void: city_map.zoom_step(1))


func _map_control(title: String, description: String, parent: Control, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	Design.style_button(button, "secondary", 4, 4, MODAL_SMALL_SIZE)
	button.tooltip_text = description
	button.accessibility_name = description
	button.custom_minimum_size = Vector2(44, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wire_action(button, action)
	parent.add_child(button)
	return button


# Tasto «Sede» (issue #15): riporta la visuale sulla sede. Se la sede non
# risulta più nel layout attivo (mai in pratica) non fa nulla.
func _on_map_home_pressed() -> void:
	var ids: Array = game.owned_hq_ids()
	if ids.size() == 1:
		_focus_hq(String(ids[0]))
	elif ids.size() > 1:
		_show_hq_picker("Inquadra una sede", "Inquadra", game.owned_hq_ids, _focus_hq, Callable())


func _focus_hq(site_id: String) -> void:
	var center: Vector2 = city_map.hq_site_world_center(site_id)
	if center == Vector2.ZERO:
		return
	if modal_panel.visible:
		_hide_modal()
	city_map.center_camera_on(center)


# Link «Codice su GitHub» (issue #16): apre la pagina della repo. Legato al
# click utente così i popup blocker del browser non lo fermano.
func _on_repo_link_pressed() -> void:
	OS.shell_open(REPO_URL)


# --- Menu partita -----------------------------------------------------------

func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)

	menu_root = ColorRect.new()
	menu_root.theme = _design_theme
	layer.add_child(menu_root)
	menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_root.color = Color(0.06, 0.08, 0.12, 0.68)
	menu_root.hide()
	var backdrop := TextureRect.new()
	_menu_backdrop = backdrop
	backdrop.texture = MENU_CITY
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# Il fondale RGB sta sotto la tinta del menu; la vignetta resta sopra.
	backdrop.show_behind_parent = true
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Il quadro eccede di 12 px: il breve ingresso non scopre mai i bordi.
	backdrop.offset_left = -12.0
	backdrop.offset_right = 12.0
	backdrop.offset_top = -12.0
	backdrop.offset_bottom = 12.0
	if DisplayServer.get_name() != "headless" and not OS.has_environment("VT_REDUCE_MOTION"):
		_menu_drift_enabled = not _debug_hooks or (OS.get_environment("VT_SHOT").is_empty()
				and OS.get_environment("VT_SMOKE_PORTRAIT").is_empty())
		menu_root.visibility_changed.connect(func() -> void:
			if not menu_root.visible:
				return
			var last: Tween = backdrop.get_meta("pan") if backdrop.has_meta("pan") else null
			if last != null and last.is_valid():
				last.kill()
			backdrop.offset_top = -21.0
			backdrop.offset_bottom = 3.0
			var pan := backdrop.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			pan.tween_property(backdrop, "offset_top", -12.0, 0.28)
			pan.parallel().tween_property(backdrop, "offset_bottom", 12.0, 0.28)
			backdrop.set_meta("pan", pan)
		)
	var shade := ColorRect.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shade_mat := ShaderMaterial.new()
	shade_mat.shader = MENU_SHADE
	shade.material = shade_mat
	menu_root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Scroll di sicurezza (v0.6.0): la card resta centrata e, se fosse più
	# alta del viewport (non accade con le clamp correnti, ma in modo
	# difensivo), diventa scrollabile verticalmente. In _layout_responsive la
	# size minima del CenterContainer viene alzata alla viewport in ENTRAMBI
	# gli assi (P1-1: senza x la card non si centrava): centratura quando la
	# card è più corta, scroll quando è più alta.
	menu_scroll = ScrollContainer.new()
	_make_scroll_touch_friendly(menu_scroll)
	menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu_root.add_child(menu_scroll)
	menu_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	menu_center = CenterContainer.new()
	menu_scroll.add_child(menu_center)

	# Link alla repo (issue #16): in basso a sinistra, dentro menu_root così
	# appare solo a menu aperto. Testo esplicito, niente emoji (issue #14);
	# altezza 44 px come target minimo touch (stesso standard dei controlli
	# mappa), stile flat per sembrare un link discreto.
	repo_link_btn = Button.new()
	repo_link_btn.text = "Codice su GitHub »"
	repo_link_btn.tooltip_text = "Apri la pagina del progetto su GitHub"
	repo_link_btn.accessibility_name = "Apri il progetto su GitHub"
	repo_link_btn.flat = true
	repo_link_btn.add_theme_font_size_override("font_size", 13)
	repo_link_btn.custom_minimum_size = Vector2(0, 44)
	repo_link_btn.pressed.connect(_on_repo_link_pressed)
	menu_root.add_child(repo_link_btn)
	repo_link_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	repo_link_btn.offset_left = 10.0
	repo_link_btn.offset_top = -54.0
	repo_link_btn.offset_right = 260.0
	repo_link_btn.offset_bottom = -10.0

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Design.box(Design.SURFACE, Color("#63828f"), 18, 19, 16, 13))
	menu_center.add_child(card)
	_connect_reveal(card)
	var contents := VBoxContainer.new()
	contents.custom_minimum_size.x = 280
	contents.add_theme_constant_override("separation", 10)
	card.add_child(contents)
	menu_contents = contents

	var brand := HBoxContainer.new()
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.add_theme_constant_override("separation", 8)
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	contents.add_child(brand)
	var mark := TextureRect.new()
	mark.texture = MENU_LOGO
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mark.custom_minimum_size = Vector2(38, 38)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand.add_child(mark)
	var title := _label("Vending Tycoon", 24)
	title.theme_type_variation = &"VendingHeading"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.add_child(title)
	var eyebrow := _label("GESTIONE URBANA", MODAL_SMALL_SIZE)
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	eyebrow.add_theme_color_override("font_color", Design.FOCUS)
	contents.add_child(eyebrow)
	menu_resume = Button.new()
	# «Continua» disabilitato (nessun salvataggio) leggibile (audit P1-4).
	menu_resume.add_theme_color_override("font_disabled_color", COL_DIM)
	menu_resume.pressed.connect(_resume_game)
	contents.add_child(menu_resume)
	menu_new_game = Button.new()
	menu_new_game.text = "Nuova partita"
	_style_cta(menu_new_game, true)
	menu_new_game.pressed.connect(_request_new_game)
	contents.add_child(menu_new_game)
	# Seme di partita (v0.6.0): riga opzionale sotto «Nuova partita». Campo
	# vuoto o non numerico => seme casuale (lo risolve il core); il pulsante
	# propone un seme casuale da un RNG dedicato (niente randi() globale, per
	# non interferire con nessun altro flusso del gioco).
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 8)
	var seed_title := _label("Seme (opzionale):", 13)
	seed_row.add_child(seed_title)
	seed_input = LineEdit.new()
	seed_input.accessibility_name = "Seme della nuova partita"
	seed_input.placeholder_text = "casuale"
	seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_input.tooltip_text = "Lascia vuoto per un seme casuale: lo stesso seme genera la stessa città."
	seed_row.add_child(seed_input)
	var seed_dice := Button.new()
	# Testo esplicito, niente emoji: il font di fallback non ha i dadi
	# (issue #14) e «🎲» da solo sarebbe un pulsante vuoto sul web.
	seed_dice.text = "Casuale"
	seed_dice.tooltip_text = "Proponi un seme casuale"
	seed_dice.pressed.connect(_on_seed_dice_pressed)
	seed_row.add_child(seed_dice)
	contents.add_child(seed_row)
	menu_save_game = Button.new()
	menu_save_game.text = "Salva partita"
	menu_save_game.pressed.connect(_request_checkpoint.bind("save"))
	contents.add_child(menu_save_game)
	menu_load_manual = Button.new()
	menu_load_manual.text = "Carica salvataggio"
	menu_load_manual.tooltip_text = "Riprendi lo slot manuale, separato dall’autosalvataggio."
	menu_load_manual.pressed.connect(_request_checkpoint.bind("load"))
	contents.add_child(menu_load_manual)
	menu_settings = Button.new()
	menu_settings.text = "Impostazioni"
	menu_settings.pressed.connect(_set_menu_settings.bind(true))
	contents.add_child(menu_settings)
	menu_status = _label("", 13)
	menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(menu_status)
	_build_settings(card)
	_build_checkpoint_prompt(card)

	restart_confirm = ConfirmationDialog.new()
	restart_confirm.title = "Nuova partita"
	restart_confirm.dialog_text = "Iniziare una nuova partita sostituirà il salvataggio attuale."
	restart_confirm.ok_button_text = "Inizia nuova partita"
	restart_confirm.cancel_button_text = "Annulla"
	restart_confirm.confirmed.connect(_start_new_game)
	add_child(restart_confirm)
	_register_native(restart_confirm)


func _build_settings(card: PanelContainer) -> void:
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 4)
	card.add_child(contents)
	menu_settings_contents = contents
	contents.hide()
	var title := _label("Impostazioni", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	contents.add_child(title)
	var screen_title := _label("Schermo", 14)
	screen_title.modulate = MapData.COL["highlight"]
	contents.add_child(screen_title)
	_fullscreen_toggle = CheckButton.new()
	_fullscreen_toggle.text = "Schermo intero"
	if _is_fullscreen_desktop():
		_fullscreen_toggle.tooltip_text = "Passa da finestra a schermo intero e viceversa (F11)."
	_fullscreen_toggle.add_theme_font_size_override("font_size", 13)
	_fullscreen_toggle.toggled.connect(_toggle_fullscreen)
	contents.add_child(_fullscreen_toggle)
	_fullscreen_feedback = _label("", 13)
	_fullscreen_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fullscreen_feedback.hide()
	contents.add_child(_fullscreen_feedback)
	# Interruttori audio (#57): musica ed effetti si possono disattivare
	# completamente, senza perdere i volumi regolati.
	var audio_title := _label("Audio", 14)
	audio_title.modulate = MapData.COL["highlight"]
	contents.add_child(audio_title)
	_musica_toggle = CheckButton.new()
	_musica_toggle.text = "Musica di sottofondo"
	_musica_toggle.tooltip_text = "Attiva o disattiva la musica (il volume resta memorizzato)."
	_musica_toggle.add_theme_font_size_override("font_size", 13)
	_musica_toggle.button_pressed = _musica_attiva
	_musica_toggle.toggled.connect(_on_musica_toggle)
	contents.add_child(_musica_toggle)
	_suoni_toggle = CheckButton.new()
	_suoni_toggle.text = "Effetti sonori"
	_suoni_toggle.tooltip_text = "Attiva o disattiva tutti gli effetti sonori."
	_suoni_toggle.add_theme_font_size_override("font_size", 13)
	_suoni_toggle.button_pressed = _suoni_attivi
	_suoni_toggle.toggled.connect(_on_suoni_toggle)
	contents.add_child(_suoni_toggle)
	# Sezione Volume (v0.5.0): tre slider 0-100%, uno per evento sonoro.
	# Ogni modifica aggiorna in tempo reale player ed etichetta; al rilascio
	# dello slider (drag_ended) si fa sentire un ascolto d'esempio del suono
	# e il file impostazioni viene riscritto UNA sola volta (debounce v0.6.0:
	# niente scrittura a ogni tick del trascinamento).
	var volume_title := _label("Volume", 14)
	volume_title.modulate = MapData.COL["highlight"]
	contents.add_child(volume_title)
	# Musica (#52) + effetti: stesso percorso di slider/persistenza.
	for tipo in ["musica"] + SUONI_NOMI.keys():
		var etichetta := "Musica" if tipo == "musica" else str(SUONI_NOMI[tipo])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var nome := _label(etichetta, 13)
		nome.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nome)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 1.0
		slider.value = float(_volumi[tipo]) * 100.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.tooltip_text = "Volume della musica" if tipo == "musica" \
				else "Volume di %s" % etichetta.to_lower()
		# bind() accoda gli argomenti DOPO quelli del segnale: i parametri
		# dei due handler sono quindi (valore, tipo).
		slider.value_changed.connect(_on_volume_slider.bind(str(tipo)))
		slider.drag_ended.connect(_on_volume_drag_ended.bind(str(tipo)))
		var pct := _label("%d%%" % int(round(float(_volumi[tipo]) * 100.0)), 12)
		row.add_child(pct)
		contents.add_child(row)
		contents.add_child(slider)
		_volume_sliders[tipo] = slider
		_volume_labels[tipo] = pct

	var diagnostics_title := _label("Diagnostica", 14)
	diagnostics_title.modulate = MapData.COL["highlight"]
	contents.add_child(diagnostics_title)
	_diagnostics_entry = _hq_button(contents, "Esporta diagnostica", _open_diagnostics)

	menu_settings_back = Button.new()
	menu_settings_back.text = "Torna al menu"
	menu_settings_back.pressed.connect(_set_menu_settings.bind(false))
	contents.add_child(menu_settings_back)


func _set_menu_settings(open: bool) -> void:
	checkpoint_prompt.hide()
	_checkpoint_action = ""
	menu_settings_contents.visible = open
	menu_contents.visible = not open
	repo_link_btn.visible = not open
	menu_scroll.scroll_vertical = 0
	if open:
		_sync_native_fullscreen()
		menu_settings_back.grab_focus()
	else:
		menu_settings.grab_focus()


func _is_fullscreen_desktop() -> bool:
	return not OS.has_feature("web") and not OS.has_feature("mobile")


func _setup_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		_show_fullscreen_state(_schermo_intero)
	elif OS.has_feature("web"):
		_setup_web_fullscreen()
	else:
		if _is_fullscreen_desktop():
			# Non alterare una finestra già corretta (es. avviata massimizzata).
			_sync_native_fullscreen()
			if _fullscreen_active != _schermo_intero:
				_set_desktop_fullscreen(_schermo_intero)
		else:
			_fullscreen_toggle.disabled = true
			_show_fullscreen_feedback("La modalità finestra non è disponibile nell’app mobile.")
		_sync_native_fullscreen()


func _show_fullscreen_state(active: bool) -> void:
	_fullscreen_active = active
	_fullscreen_toggle.set_pressed_no_signal(active)


func _show_fullscreen_feedback(message: String) -> void:
	_fullscreen_feedback.text = message
	_fullscreen_feedback.visible = not message.is_empty()


func _sync_native_fullscreen() -> void:
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.window_get_mode()
	_show_fullscreen_state(mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
			or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)


func _set_desktop_fullscreen(enabled: bool) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN \
			if enabled else DisplayServer.WINDOW_MODE_WINDOWED)


func _toggle_fullscreen(enabled: bool) -> void:
	if DisplayServer.get_name() == "headless":
		_show_fullscreen_state(enabled)
	elif OS.has_feature("web"):
		# Il CheckButton cambia prima di emettere toggled: lo riportiamo allo
		# stato confermato, finché il browser non emette fullscreenchange.
		_show_fullscreen_state(_fullscreen_active)
		if _web_fullscreen_available:
			_show_fullscreen_feedback("")
			# Non differire: la chiamata deve restare nel gesto dell'utente.
			JavaScriptBridge.eval("window.vendingFullscreen.toggle()", true)
		return
	elif _is_fullscreen_desktop():
		_set_desktop_fullscreen(enabled)
		_sync_native_fullscreen()
	else:
		return
	_schermo_intero = enabled
	_save_impostazioni()


func _setup_web_fullscreen() -> void:
	# Il bridge espone solo l'osservazione dello stato e l'azione richiesta
	# dal tasto. Nessuna richiesta fullscreen durante il caricamento.
	var initial: Variant = JavaScriptBridge.eval("""(() => {
		if (document.fullscreenEnabled === false ||
				typeof document.documentElement.requestFullscreen !== 'function' ||
				typeof document.exitFullscreen !== 'function') return 'unsupported';
		let event = '';
		let pending = false;
		const active = () => Boolean(document.fullscreenElement);
		const changed = () => { event = active() ? 'on' : 'off'; };
		document.addEventListener('fullscreenchange', changed);
		window.vendingFullscreen = {
			takeEvent() {
				const result = event;
				event = '';
				return result;
			},
			toggle() {
				if (pending) return;
				pending = true;
				const failed = () => {
					pending = false;
					event = active() ? 'error-on' : 'error-off';
				};
				try {
					const request = active() ? document.exitFullscreen() :
							document.documentElement.requestFullscreen();
					Promise.resolve(request).then(() => { pending = false; }, failed);
				} catch (_) { failed(); }
			},
			dispose() {
				document.removeEventListener('fullscreenchange', changed);
				delete window.vendingFullscreen;
			}
		};
		return active() ? 'on' : 'off';
	})()""", true)
	_web_fullscreen_available = initial == "on" or initial == "off"
	if not _web_fullscreen_available:
		_fullscreen_toggle.disabled = true
		_show_fullscreen_feedback("Schermo intero non disponibile in questo browser o su questa pagina.")
		return
	_show_fullscreen_state(initial == "on")
	# Il listener JS registra anche l'uscita con Esc mentre il menu è chiuso.
	var events := Timer.new()
	events.wait_time = 0.1
	events.timeout.connect(_read_web_fullscreen_event)
	add_child(events)
	events.start()


func _read_web_fullscreen_event() -> void:
	var event: Variant = JavaScriptBridge.eval("window.vendingFullscreen.takeEvent()", true)
	match event:
		"error-on", "error-off":
			_show_fullscreen_state(event == "error-on")
			_show_fullscreen_feedback("Il browser non ha consentito il cambio di modalità.")
		"on", "off":
			var active: bool = event == "on"
			_show_fullscreen_state(active)
			_show_fullscreen_feedback("")
			if _schermo_intero != active:
				_schermo_intero = active
				_save_impostazioni()


func _open_diagnostics() -> void:
	var report: Dictionary
	var snapshot: Dictionary
	var source := "Partita corrente"
	if playing:
		report = Diagnostics.build_report(game)
		snapshot = game._build_snapshot()
	else:
		# La normale ripresa può riparare l'autosave dal backup. Qui leggiamo
		# soltanto, anche se il primo file non è utilizzabile.
		for path in [SaveSystem.save_path, SaveSystem.manual_save_path]:
			for candidate in [path, SaveSystem._backup_path(path)]:
				var f := FileAccess.open(candidate, FileAccess.READ)
				if f == null:
					continue
				var parser := JSON.new()
				var err := parser.parse(f.get_as_text())
				f.close()
				if err != OK or not parser.data is Dictionary:
					continue
				var saved_report := Diagnostics.report_from_snapshot(parser.data)
				if not saved_report.has("errore"):
					report = saved_report
					snapshot = SaveSystem._normalize_snapshot(parser.data)
					source = "Salvataggio automatico" if path == SaveSystem.save_path else "Salvataggio manuale"
					if candidate != path:
						source += " (copia di riserva)"
					break
			if not snapshot.is_empty():
				break
		if snapshot.is_empty():
			if game.has_saved_game() or game.has_manual_save():
				report = {"errore": "Nessun salvataggio leggibile. Non è stato modificato alcun file."}
			else:
				report = {"errore": "Nessun salvataggio disponibile. Inizia una partita per creare un report."}
	_draw_diagnostics(report, snapshot, source)


func _draw_diagnostics(report: Dictionary, snapshot: Dictionary, source: String) -> void:
	var fallback := func() -> void: _focus_if_possible(_diagnostics_entry)
	if not _begin_route("modal", "diagnostics", _draw_diagnostics.bind(report, snapshot, source), true, fallback):
		return
	var contents := _new_modal_contents(false, false)
	contents.add_child(_label("Esporta diagnostica", MODAL_TITLE_SIZE))
	if report.has("errore"):
		var error_label := _label(report["errore"], 15)
		error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		contents.add_child(error_label)
		_hq_button(contents, "Chiudi", _close_surface)
		_refresh_touch_heights()
		return

	var count := Diagnostics.issue_count(report["avvisi"])
	var outcome := "Nessun problema rilevato" if count == 0 else ("1 avviso" if count == 1 else "%d avvisi" % count)
	var status := _label("%s · %s" % [outcome, source], 15)
	status.modulate = COL_OK if count == 0 else COL_WARN
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(status)

	var scroll := ScrollContainer.new()
	scroll.name = "AnteprimaDiagnostica"
	scroll.accessibility_name = "Anteprima del report"
	scroll.focus_mode = Control.FOCUS_ALL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 110
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_make_scroll_touch_friendly(scroll)
	contents.add_child(scroll)
	var preview := RichTextLabel.new()
	preview.name = "TestoDiagnostica"
	preview.add_theme_font_size_override("normal_font_size", 15)
	preview.fit_content = true
	preview.scroll_active = false
	preview.selection_enabled = not _modal_portrait
	preview.mouse_filter = Control.MOUSE_FILTER_PASS if preview.selection_enabled else Control.MOUSE_FILTER_IGNORE
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(preview)

	var include_save := CheckButton.new()
	include_save.text = "Includi salvataggio completo"
	include_save.button_pressed = bool(_route.get("include_save", false))
	contents.add_child(include_save)
	var privacy := _label("Il salvataggio contiene solo lo stato di gioco. Nulla viene inviato automaticamente.", 13)
	privacy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	privacy.modulate = COL_DIM
	contents.add_child(privacy)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	contents.add_child(actions)
	var copy := _hq_button(actions, "Copia report", Callable(), true)
	var save := _hq_button(actions, "Scarica" if OS.has_feature("web") else "Salva file", Callable())
	_hq_button(actions, "Chiudi", _close_surface)

	var feedback := _label("", 13)
	feedback.name = "FeedbackDiagnostica"
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.accessibility_live = AccessibilityServer.LIVE_POLITE
	contents.add_child(feedback)
	var report_text := Diagnostics.format_text(report)
	var set_preview := func(full: bool) -> void:
		_route["include_save"] = full
		preview.text = Diagnostics.format_json(snapshot) if full else report_text
		scroll.accessibility_name = "Anteprima del salvataggio JSON" if full else "Anteprima del report"
		scroll.scroll_vertical = 0
		copy.text = "Copia JSON" if full else "Copia report"
		feedback.text = "Verrà esportato il salvataggio JSON al posto del report." if full else ""
	include_save.toggled.connect(set_preview)
	set_preview.call(include_save.button_pressed)
	_wire_action(copy, func() -> void:
		if DisplayServer.get_name() == "headless":
			feedback.text = "Appunti non disponibili. Il contenuto resta visibile nell'anteprima."
			return
		DisplayServer.clipboard_set(preview.text)
		feedback.text = "Copia richiesta. Se il browser la blocca, usa Scarica." if OS.has_feature("web") \
				else "Copiato negli appunti."
	)
	_wire_action(save, func() -> void:
		feedback.text = _save_diagnostics_file(preview.text, int(report["giorno"]), include_save.button_pressed)
	)
	_refresh_touch_heights()


func _save_diagnostics_file(text: String, day: int, full: bool) -> String:
	var timestamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var filename := "diagnostica_vending_%d_%s_%s.%s" % [
		day, timestamp, Time.get_ticks_msec(), "json" if full else "txt"]
	if OS.has_feature("web"):
		# Solo ASCII controllato entra nello script; il contenuto è UTF-8
		# in base64. Il download nasce dal clic, senza invii alla rete.
		var payload := Marshalls.raw_to_base64(text.to_utf8_buffer())
		var mime := "application/json" if full else "text/plain;charset=utf-8"
		var started: Variant = JavaScriptBridge.eval("""(() => {
			try {
				const bytes = Uint8Array.from(atob('%s'), c => c.charCodeAt(0));
				const url = URL.createObjectURL(new Blob([bytes], {type: '%s'}));
				const link = document.createElement('a');
				link.href = url;
				link.download = '%s';
				document.body.appendChild(link);
				link.click();
				link.remove();
				setTimeout(() => URL.revokeObjectURL(url), 10000);
				return true;
			} catch (_) { return false; }
		})()""" % [payload, mime, filename])
		if started == true:
			return "Download richiesto: %s" % filename
		return "Download non disponibile. Copia il contenuto dall'anteprima."
	var path := "user://" + filename
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Impossibile salvare il file. Il contenuto resta disponibile nell'anteprima."
	var wrote := f.store_string(text)
	f.flush()
	var err := f.get_error()
	f.close()
	if not wrote or err != OK:
		return "Scrittura non riuscita. Il contenuto resta disponibile nell'anteprima."
	return "File salvato in: %s" % ProjectSettings.globalize_path(path)


func _build_checkpoint_prompt(card: PanelContainer) -> void:
	checkpoint_prompt = VBoxContainer.new()
	checkpoint_prompt.add_theme_constant_override("separation", 10)
	card.add_child(checkpoint_prompt)
	checkpoint_prompt.hide()
	checkpoint_title = _label("", 18)
	checkpoint_prompt.add_child(checkpoint_title)
	checkpoint_message = _label("", 13)
	checkpoint_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	checkpoint_prompt.add_child(checkpoint_message)
	checkpoint_confirm = Button.new()
	checkpoint_confirm.pressed.connect(_confirm_checkpoint)
	checkpoint_prompt.add_child(checkpoint_confirm)
	checkpoint_cancel = Button.new()
	checkpoint_cancel.text = "Annulla"
	checkpoint_cancel.pressed.connect(_close_checkpoint_prompt)
	checkpoint_prompt.add_child(checkpoint_cancel)


func _update_checkpoint_buttons() -> void:
	menu_save_game.visible = playing
	menu_load_manual.disabled = not game.has_manual_save()


func _request_checkpoint(action: String) -> void:
	if not menu_contents.is_visible_in_tree() or _native_dialog() != null:
		return
	if action == "save":
		if not playing:
			return
		if not game.has_manual_save():
			_store_checkpoint()
			return
	elif not game.has_manual_save():
		return
	_checkpoint_action = action
	var saving := action == "save"
	checkpoint_title.text = "Sostituire il salvataggio?" if saving else "Caricare il salvataggio?"
	checkpoint_message.text = "La copia manuale precedente verrà sostituita. L’autosalvataggio resta separato." if saving \
			else "La partita corrente e l’autosalvataggio verranno sostituiti con la copia manuale."
	checkpoint_confirm.text = "Sostituisci copia manuale" if saving else "Carica copia manuale"
	menu_contents.hide()
	menu_settings_contents.hide()
	repo_link_btn.hide()
	checkpoint_prompt.show()
	menu_scroll.scroll_vertical = 0
	checkpoint_cancel.grab_focus()


func _close_checkpoint_prompt() -> void:
	if not checkpoint_prompt.visible:
		return
	var action := _checkpoint_action
	_checkpoint_action = ""
	checkpoint_prompt.hide()
	menu_contents.show()
	repo_link_btn.show()
	if action == "save":
		menu_save_game.grab_focus()
	else:
		menu_load_manual.grab_focus()


func _store_checkpoint() -> void:
	var err: Error = game.save_manual_game()
	menu_status.text = "Partita salvata nella copia manuale." if err == OK \
			else "Impossibile scrivere il salvataggio manuale. Riprova."
	_update_checkpoint_buttons()


func _confirm_checkpoint() -> void:
	var action := _checkpoint_action
	_close_checkpoint_prompt()
	if action == "save":
		_store_checkpoint()
	elif action == "load":
		save_notice.hide()
		if game.load_manual_game() != OK:
			menu_status.text = "Impossibile caricare la copia manuale. La partita corrente non è stata sostituita."
			return
		_auto_elapsed = 0.0
		_enter_loaded_game()
		_set_auto_day(false)


# --- Layout responsivo (v0.6.0) ----------------------------------------------
# Adatta HUD, pannelli e card del menu alla size REALE del viewport: stretch
# disattivato (v0.7.0), il viewport coincide con la finestra — portrait su un
# telefono in verticale (es. 430×930), landscape su desktop. Chiamata
# all'avvio e a ogni cambio di size del viewport (segnale size_changed:
# evento del sistema, niente rifit a ogni frame → niente jitter).

# Mantieni il backing buffer HiDPI per la nitidezza, ma usa le dimensioni
# CSS per HUD, camera e bersagli touch. Vale anche per rotazione/resize.
func _sync_web_canvas_scale() -> void:
	if not OS.has_feature("web"):
		return
	var pixel_ratio: Variant = JavaScriptBridge.eval(
			"(()=>{const c=document.getElementById('canvas');return c&&c.clientWidth?c.width/c.clientWidth:1;})()",
			true)
	if not (pixel_ratio is float or pixel_ratio is int) or not is_finite(float(pixel_ratio)):
		return
	var window := get_tree().root
	var scale := clampf(float(pixel_ratio), 0.5, 8.0)
	if not is_equal_approx(window.content_scale_factor, scale):
		window.content_scale_factor = scale


func _apply_responsive_layout() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var hud_focused := focus != null and _hud_root.is_ancestor_of(focus)
	_layout_responsive(get_viewport().get_visible_rect().size)
	_layout_splash_art()
	# Issue #64: il pannello copertura vive nell'HUD (fuori da _apply_touch_heights):
	# dopo il rifit si riapplica orientamento e contenuti.
	_refresh_coverage_panel()
	if hud_focused and get_viewport().gui_get_focus_owner() == null:
		_focus_if_possible(focus)
	if not _route.is_empty() and bool(_route.get("portrait", false)) != is_portrait_vp(get_viewport_rect().size):
		if _native_dialog() != null:
			_native_dirty = true
		elif _active_option_popup() != null:
			_active_option_popup().hide()
			_refresh_route()
		else:
			_refresh_route()


# Applica il layout a una size data. Deterministica (stessa size ⇒ stesso
# risultato): i test la chiamano anche con size fittizie (vedi
# tools/test_interfaccia.gd) per verificare il clamp senza resize reale.
func _layout_responsive(vp_size: Vector2) -> void:
	var portrait := is_portrait_vp(vp_size)
	# Modal locazione: centrato (anchor 0.5), size clampata al viewport
	# (500×490 di base, 16 px di margine complessivo). Il contenuto autowrappa.
	var ms := mobile_sheet_size(vp_size) if portrait else responsive_panel_size(vp_size)
	modal_panel.offset_left = -ms.x / 2.0
	modal_panel.offset_top = -ms.y / 2.0
	modal_panel.offset_right = ms.x / 2.0
	modal_panel.offset_bottom = ms.y / 2.0

	# Pannello distributore: stessa logica (420×600 di base); lo
	# ScrollContainer interno gestisce il contenuto più alto del pannello.
	var ds := mobile_sheet_size(vp_size) if portrait else responsive_detail_panel_size(vp_size)
	panel.offset_left = -ds.x / 2.0
	panel.offset_top = -ds.y / 2.0
	panel.offset_right = ds.x / 2.0
	panel.offset_bottom = ds.y / 2.0

	# Menu: card clampata in larghezza; il CenterContainer riempie il viewport
	# in ENTRAMBE le dimensioni — dentro lo ScrollContainer non si espande da
	# solo, senza custom_minimum_size.x la card restava incollata a sinistra
	# (v0.7.0, audit grafico P1-1). Altezza al viewport: card centrata quando
	# è più corta, scroll quando è più alta (ScrollContainer esterno).
	menu_contents.custom_minimum_size.x = responsive_menu_width(vp_size)
	menu_settings_contents.custom_minimum_size.x = menu_contents.custom_minimum_size.x
	checkpoint_prompt.custom_minimum_size.x = menu_contents.custom_minimum_size.x
	menu_center.custom_minimum_size.x = vp_size.x
	menu_center.custom_minimum_size.y = vp_size.y

	# --- HUD -------------------------------------------------------------------
	# Barra top: in portrait la label del seme sparisce (il seme è già nel
	# menu) e font/spaziature si riducono; la banda passa poi a DUE righe
	# (status + azioni) così niente viene tagliato e tutto resta raggiungibile
	# col dito (vedi _apply_top_bar_layout). In landscape il look attuale
	# resta invariato (riga singola, font 20, separazione 18).
	seed_label.visible = not portrait and vp_size.x >= 980.0
	next_day.text = "Avanza »" if vp_size.x < 400.0 else "Avanza giorno  »"
	hud_top_h.add_theme_constant_override("separation", 4 if portrait else 8)
	var stat_size := 15 if portrait else 18
	cash_label.add_theme_font_size_override("font_size", stat_size)
	day_label.add_theme_font_size_override("font_size", stat_size)
	rep_label.add_theme_font_size_override("font_size", stat_size)
	for button in [next_day, auto_day, btn_network, btn_gazette, btn_menu]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			if button.has_theme_stylebox_override(state):
				var box: StyleBox = button.get_theme_stylebox(state)
				box.set_content_margin(SIDE_LEFT, 5.0 if portrait else 14.0)
				box.set_content_margin(SIDE_RIGHT, 5.0 if portrait else 14.0)
	# Due righe in portrait / riga singola in landscape: i font sono già
	# impostati, i minimi delle righe sono quelli giusti per la banda.
	_apply_top_bar_layout(portrait)
	data_legend.custom_minimum_size.x = minf(345.0, vp_size.x - 40.0)
	for chip in data_chips:
		chip.custom_minimum_size.y = TOUCH_MIN_HEIGHT if portrait else 0.0
	city_clock_label.add_theme_font_size_override("font_size", 15 if portrait else 13)
	guide_label.add_theme_font_size_override("font_size", 18 if portrait else 15)
	save_notice.add_theme_font_size_override("font_size", 17 if portrait else 14)

	# Registro eventi: in portrait meno righe e font più piccolo (la mappa
	# resta visibile); in landscape invariato (font 13, altezza 70).
	log_label.add_theme_font_size_override("normal_font_size", 15 if portrait else 13)
	log_panel.offset_top = -94.0 if portrait else -98.0
	log_panel.offset_bottom = -24.0 if portrait else -28.0
	minimap_panel.offset_right = -8.0
	# Con il tasto «Sede» (issue #15) la riga dei controlli ha quattro
	# pulsanti da 44 px (188 + separatori): il pannello deve essere largo
	# abbastanza anche in portrait, altrimenti l'ultimo si taglia.
	minimap_panel.offset_left = -206.0 if portrait else -224.0
	minimap_panel.offset_bottom = log_panel.offset_top - 8.0
	minimap_panel.offset_top = minimap_panel.offset_bottom - (146.0 if portrait else 162.0)
	minimap_view.custom_minimum_size.y = 82.0 if portrait else 100.0

	# Build label (versione · build): in portrait si alza sopra il log
	# compatto per non sovrapporsi; in landscape resta l'angolo in basso a
	# destra (preset invariato, margine 8).
	build_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 8.0)
	if portrait:
		build_label.offset_bottom -= 66.0

	# Target touch (v0.7.0, audit P1-5): in portrait card/menu, modal e
	# pannello portati a ≥ 44 px; in landscape azzerati (desktop invariato).
	_apply_touch_heights(portrait)


func _show_menu() -> void:
	if _bankruptcy_open or menu_root.visible or splash_root != null:
		return
	_capture_map_focus()
	_set_auto_day(false)
	_clear_navigation(false)
	var saved: bool = game.has_saved_game()
	menu_resume.text = "Torna alla partita" if playing else "Continua"
	menu_resume.disabled = not playing and not saved
	menu_status.text = "Nessun salvataggio disponibile." if menu_resume.disabled else ""
	_update_checkpoint_buttons()
	menu_root.show()
	_set_menu_settings(false)
	_sync_city_clock(true)
	_focus_menu_entry()


func _focus_menu_entry() -> void:
	if menu_resume.disabled:
		menu_new_game.grab_focus()
	else:
		menu_resume.grab_focus()


func _resume_game() -> void:
	if not playing:
		if game.load_saved_game() != OK:
			menu_status.text = "Impossibile caricare il salvataggio. Puoi provare di nuovo o iniziare una nuova partita."
			return
		_enter_loaded_game()
	else:
		menu_root.hide()
		_restore_map_focus()
		_refresh_clock_buttons()
		_sync_city_clock(true)
		_check_bankruptcy()


func _enter_loaded_game() -> void:
	_reset_session_navigation()
	playing = true
	save_notice.hide()
	menu_root.hide()
	# «Città viva» (issue #18): un caricamento riparte dagli effetti puliti
	# (niente pop-up o furgoni fermata di una partita precedente).
	if city_map != null:
		city_map.clear_effects()
	_refresh_clock_buttons()
	_sync_city_clock(true)
	_check_bankruptcy()


func _request_new_game() -> void:
	if not menu_contents.is_visible_in_tree() or _native_dialog() != null:
		return
	if playing or game.has_saved_game():
		_show_native(restart_confirm, menu_new_game)
	else:
		_start_new_game()


# Il pulsante «Casuale» propone un seme casuale nel campo di testo: usa un
# RandomNumberGenerator dedicato (rng.randomize() + randi_range), niente
# randi() globale, per non interferire con nessun altro flusso deterministico.
func _on_seed_dice_pressed() -> void:
	_seed_rng.randomize()
	seed_input.text = str(_seed_rng.randi_range(1, 2000000000))


func _start_new_game() -> void:
	# Seme opzionale (v0.6.0): campo vuoto o non numerico => 0, il core ne
	# genera uno casuale; numerico => clamp difensivo in [0, 2147483647]
	# (anche uno 0 esplicito richiede un seme casuale al core).
	var seed_value := 0
	var seed_text := seed_input.text.strip_edges() if seed_input != null else ""
	if not seed_text.is_empty() and seed_text.is_valid_int():
		seed_value = clampi(int(seed_text), 0, 2147483647)
	if game.start_new_game(seed_value) != OK:
		menu_status.text = "Impossibile salvare la nuova partita. Riprova."
		if _bankruptcy_open:
			_bankruptcy_notice.text = menu_status.text
			_bankruptcy_notice.show()
		return
	_reset_session_navigation()
	playing = true
	save_notice.hide()
	menu_root.hide()
	# «Città viva» (issue #18): nuova partita => effetti cosmetici azzerati
	# (il rebuild del layout li ripulisce comunque se cambia il seme).
	if city_map != null:
		city_map.clear_effects()
	_auto_elapsed = 0.0
	_set_auto_day(false)


func _on_save_failed(_error: Error) -> void:
	_set_auto_day(false)
	save_notice.text = "Salvataggio non riuscito: gli ultimi progressi potrebbero non essere conservati."
	save_notice.show()


func _save_price() -> void:
	if game.save_game() == OK:
		save_notice.hide()


# --- Pannello di dettaglio --------------------------------------------------

func _build_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)

	panel_backdrop = ColorRect.new()
	panel_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel_backdrop.color = Color(0, 0, 0, 0.5)
	panel_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_backdrop.gui_input.connect(_on_backdrop_input)
	panel_backdrop.visible = false
	layer.add_child(panel_backdrop)

	panel = PanelContainer.new()
	panel.theme = _design_theme
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	# 420×600: ingombro contenuto anche nel viewport 1100×720 di base
	# (stretch disattivato: viewport = finestra): margini verticali ≥ 60 px
	# per lato.
	panel.offset_left = -210.0
	panel.offset_top = -300.0
	panel.offset_right = 210.0
	panel.offset_bottom = 300.0
	var frame := Design.box(Design.SURFACE, Design.EDGE, 14, 16, 12, 12)
	panel.add_theme_stylebox_override("panel", frame)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	layer.add_child(panel)
	_connect_reveal(panel)

	# Conferma cambio prodotto (persistente fuori dal pannello: sopravvive
	# ai rebuild causati da game.changed).
	product_confirm = ConfirmationDialog.new()
	product_confirm.title = "Cambiare prodotto?"
	product_confirm.ok_button_text = "Cambia e svuota"
	product_confirm.cancel_button_text = "Annulla"
	product_confirm.confirmed.connect(_on_product_change_confirmed)
	add_child(product_confirm)
	_register_native(product_confirm)

	# Conferma rimozione distributore (issue #12): stessa logica del cambio
	# prodotto — dialog persistente fuori dal pannello, stato in membri.
	machine_remove_confirm = ConfirmationDialog.new()
	machine_remove_confirm.title = "Rimuovere il distributore?"
	machine_remove_confirm.ok_button_text = "Rimuovi"
	machine_remove_confirm.cancel_button_text = "Annulla"
	machine_remove_confirm.confirmed.connect(_on_machine_remove_confirmed)
	add_child(machine_remove_confirm)
	_register_native(machine_remove_confirm)


func _on_backdrop_input(event: InputEvent) -> void:
	_handle_backdrop(panel_backdrop, event)


func _on_machine_clicked(loc_id: String, slot := 0) -> void:
	if panel.visible and selected_loc_id == loc_id and not _route_rendering:
		if _selected_slot != slot and _native_dialog() == null:
			_on_slot_tab_pressed(slot)
		return
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty() or not bool(loc["unlocked"]):
		return
	if not _begin_route("panel", "machine:" + loc_id, _restore_machine_panel.bind(loc_id)):
		return
	selected_loc_id = loc_id
	_selected_slot = slot
	_rebuild_panel()


func _restore_machine_panel(loc_id: String) -> void:
	_on_machine_clicked(loc_id, int(_route.get("slot", 0)))


func _hide_panel() -> void:
	if panel.visible:
		_clear_navigation()


func _clear_panel() -> void:
	if not price_save_timer.is_stopped():
		price_save_timer.stop()
		_save_price()
	# Chiude anche l'eventuale conferma cambio prodotto pendente.
	_dismiss_native(product_confirm)
	_dismiss_native(machine_remove_confirm)
	_native_dirty = false
	_prod_opt = null
	_selected_slot = 0
	selected_loc_id = ""
	panel_backdrop.visible = false
	panel.visible = false
	_discard_contents(panel)


func _rebuild_panel() -> void:
	var view := _capture_view(panel)
	_discard_contents(panel)
	_prod_opt = null
	var loc: Dictionary = game._location(selected_loc_id)
	if loc.is_empty():
		return
	var lid: String = String(loc["id"])
	# Multi-distributore (issue #12): lo slot selezionato resta valido finché
	# la locazione ha abbastanza macchine; dopo una rimozione si riadatta.
	var k: int = game.machine_count(lid)
	var max_k: int = game.location_max_machines(lid)
	_selected_slot = clampi(_selected_slot, 0, maxi(k - 1, 0))
	_route["slot"] = _selected_slot

	# Scroll di sicurezza: il pannello resta entro il viewport anche se il
	# contenuto cresce (avvisi in più), senza mai tagliare le azioni.
	var scroll := ScrollContainer.new()
	scroll.set_meta("nav_key", "panel_scroll")
	_make_scroll_touch_friendly(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var portrait := is_portrait_vp(get_viewport_rect().size)
	if portrait:
		var sheet := VBoxContainer.new()
		panel.add_child(sheet)
		_add_mobile_sheet_close(sheet, _close_surface)
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sheet.add_child(scroll)
	else:
		panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# Header: icona dello stato della macchina selezionata (come sulla mappa)
	# + nome + chiudi
	var machine: Dictionary = game.machine_at(lid, _selected_slot)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	if not machine.is_empty():
		var mh: Dictionary = machine
		var frame: int = CityMapScript.machine_led_frame(mh)
		var row: int = CityMapScript.machine_type_row(String(mh["product_id"]))
		var frame_atlas := AtlasTexture.new()
		frame_atlas.atlas = MACHINE_SHEET
		frame_atlas.region = Rect2(Vector2(frame * int(MACHINE_FRAME_SIZE.x), row * int(MACHINE_FRAME_SIZE.y)), MACHINE_FRAME_SIZE)
		frame_atlas.filter_clip = true
		var icon := TextureRect.new()
		icon.texture = frame_atlas
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(36, 36)
		header.add_child(icon)
	var title := _label(str(loc["name"]), MODAL_TITLE_SIZE)
	title.theme_type_variation = &"VendingHeading"
	header.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)
	if not portrait:
		var close := Button.new()
		close.text = _close_caption()
		_wire_action(close, _close_surface)
		header.add_child(close)
	var header_card := PanelContainer.new()
	header_card.add_theme_stylebox_override("panel", Design.box(Design.RAISED, Design.EDGE, 8, 8, 3))
	vbox.add_child(header_card)
	header_card.add_child(header)
	_add_prestige_line(vbox, lid)

	# Intestazione multi-distributore (issue #12): potenziale di transito del
	# turno successivo e occupazione degli slot della locazione.
	var traffic_next := int(game.traffic_for_day(lid, int(game.day) + 1))
	var head_stats := _label("Potenziale %d passaggi/giorno · Distributori %d/%d" \
			% [traffic_next, k, max_k], 13)
	head_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head_stats.modulate = MapData.COL["highlight"]
	_explain(head_stats, TRAFFIC_TOOLTIP)
	vbox.add_child(head_stats)

	# Selettore slot (issue #12, UX): una fila di pulsanti — uno per macchina —
	# al posto del dropdown OptionButton (un clic seleziona, nessun popup largo
	# che può uscire dal pannello a destra). Compare solo con più distributori.
	if k > 1:
		_build_slot_tabs(vbox, lid, k)

	# Info locazione + concessione
	var c: Dictionary = loc["concessione"]
	var info_text := _next_traffic_label(loc)
	if loc["unlocked"]:
		var left: int = int(c["scade_al"]) - int(game.day)
		if bool(c["scaduta"]):
			var deadline: int = int(c["scade_al"]) + GameData.GRACE_DAYS
			info_text += "   ·   Concessione scaduta: rinnova entro il giorno %d" % deadline
		elif String(loc["tipo"]) == "pubblico":
			info_text += "   ·   Concessione: %d gg · canone €%.2f/giorno" % [left, float(c["canone"])]
		else:
			info_text += "   ·   Contratto: %d gg" % left
	var info := _label(info_text, 13)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.modulate = Color(1, 1, 1, 0.7)
	_explain(info, TRAFFIC_TOOLTIP)
	vbox.add_child(info)
	_add_hq_service_line(vbox, lid)

	# Concessione scaduta (v0.9): anche con il pannello già aperto il rinnovo
	# deve restare raggiungibile — CTA prominente che apre la stessa finestra
	# del lotto rosso sulla mappa / «Rinnova…» della vista Rete.
	if loc["unlocked"] and bool(c["scaduta"]):
		var renew_btn := Button.new()
		renew_btn.text = "Rinnova concessione…"
		_wire_action(renew_btn, _on_district_clicked.bind(lid), true)
		_style_cta(renew_btn, true)
		vbox.add_child(renew_btn)

	var pref := _label("Preferiti del luogo: %s (+%d%% domanda)" \
			% [_preferred_names(loc), int((GameData.PREFERRED_BONUS - 1.0) * 100.0)], 12)
	pref.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pref.modulate = COL_DIM
	_explain(pref, DEMAND_TOOLTIP)
	vbox.add_child(pref)

	# UI della macchina dello slot selezionato (issue #12)
	if k > 0:
		_build_machine_ui(vbox, loc, game.machine_at(lid, _selected_slot), _selected_slot)
	else:
		vbox.add_child(_label("Nessun distributore in questa locazione.", 14))

	# Domanda del luogo + azioni sugli slot (issue #12): solo con concessione
	# attiva — da concessione sospesa le stime non valgono nulla.
	if not loc["unlocked"]:
		_build_demand_ui(vbox, loc)
	elif not bool(c["scaduta"]):
		_build_demand_ui(vbox, loc)
		_build_slot_actions_ui(vbox, loc, k, max_k)
	# I controlli appena ricostruiti seguono la misura touch corrente (P1-5).
	_refresh_touch_heights()
	if not _route_rendering:
		_restore_view(panel, view)


# Selettore distributore a pulsanti (issue #12, UX): un pulsante per macchina
# installata, invece del dropdown OptionButton — un clic seleziona lo slot e
# ricostruisce il pannello, senza popup largo che può uscire dal pannello a
# destra. Ogni pulsante riassume prodotto e scorte (e «GUASTO» se la macchina
# è rotta); lo slot selezionato ha il bordo d'accento. Con più di 2 macchine i
# pulsanti si spezzano in file da 2 per restare entro la larghezza del
# pannello (420 px di base). I pulsanti hanno la meta «slot_tab» per i test.
func _build_slot_tabs(vbox: VBoxContainer, lid: String, k: int) -> void:
	var per_row := 2 if k > 2 else k
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for i in range(k):
		var sm: Dictionary = game.machine_at(lid, i)
		var sprod := GameData.product_by_id(String(sm["product_id"]))
		var btn := Button.new()
		btn.text = "%s · %d pz" % [String(sprod.get("name", "?")), int(sm["stock"])]
		if bool(sm["broken"]):
			btn.text += " · GUASTO"
			btn.add_theme_color_override("font_color", COL_WARN)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.tooltip_text = "Distributore %d di %d — clicca per selezionarlo" % [i + 1, k]
		btn.set_meta("slot_tab", true)
		btn.set_meta("nav_key", "slot:%d" % i)
		if i == _selected_slot:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(1, 1, 1, 0.08)
			sb.set_border_width_all(2)
			sb.border_color = MapData.COL["highlight"]
			sb.set_corner_radius_all(3)
			sb.content_margin_left = 14.0
			sb.content_margin_right = 14.0
			sb.content_margin_top = 6.0
			sb.content_margin_bottom = 6.0
			btn.add_theme_stylebox_override("normal", sb)
		else:
			_style_secondary(btn)
		# Font DOPO lo stile: i tab restano a 13 px in entrambi gli stati
		# (_style_secondary porta i secondari a 14).
		btn.add_theme_font_size_override("font_size", 13)
		_wire_action(btn, _on_slot_tab_pressed.bind(i))
		row.add_child(btn)
		if i < k - 1 and (i + 1) % per_row == 0:
			vbox.add_child(row)
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
	vbox.add_child(row)


func _on_slot_tab_pressed(slot: int) -> void:
	_selected_slot = slot
	_rebuild_panel()


# Domanda stimata della locazione (issue #12): una riga per prodotto con
# vendite/giorno attese, evidenzia ciò che nessun distributore copre
# («non coperto») e i prodotti preferiti del luogo.
func _build_demand_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = String(loc["id"])
	_section(vbox, "DOMANDA DEL LUOGO")
	if not _show_market_intel(vbox, loc):
		return
	var demands: Dictionary = game.location_product_demands(lid)
	var favs: Array = loc["preferiti"]
	var shown := 0
	for pid in demands:
		var d: Dictionary = demands[pid]
		var sales := int(d["sales"])
		var machines := int(d["machines"])
		if sales <= 0 and machines <= 0:
			continue
		shown += 1
		var tags := PackedStringArray()
		var col := COL_DIM
		if machines == 0:
			tags.append("non coperto")
			col = Color(1.0, 0.55, 0.45)
		if favs.has(pid):
			tags.append("preferito")
			if machines > 0:
				col = Color8(120, 200, 130)
		var line := _label("%s: ~%d vendite/giorno%s" % [
			String(d["name"]), sales,
			"" if tags.is_empty() else " · " + " · ".join(tags)], 12)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.modulate = col
		_explain(line, DEMAND_TOOLTIP)
		vbox.add_child(line)
	if shown == 0:
		var none := _label("Nessuna domanda stimata per il prossimo turno.", 12)
		none.modulate = COL_DIM
		vbox.add_child(none)


# Azioni multi-distributore della locazione (issue #21/#22): l'installazione
# usa SOLO il magazzino della sede — nessun addebito in cassa, l'acquisto dei
# distributori pronti passa dalla Sede → «Magazzino distributori». La
# rimozione riporta il distributore in magazzino (serve un posto libero) e
# non rimborsa nulla in cassa.
func _build_slot_actions_ui(vbox: VBoxContainer, loc: Dictionary, k: int, max_k: int) -> void:
	var lid: String = String(loc["id"])
	_section(vbox, "DISTRIBUTORI DEL LUOGO")
	if k < max_k:
		var hq_stock := _hq_resource_count("machines")
		var install := Button.new()
		if hq_stock > 0:
			# buy_machine consuma la macchina pronta dal magazzino: nessun
			# addebito in cassa (issue #21).
			install.text = "Installa dal magazzino (%d disponibili)" % hq_stock
		else:
			install.text = "Installa dal magazzino (nessuno disponibile)"
		# L'installazione è gratuita: il blocco dipende SOLO dal magazzino,
		# mai dalla cassa (issue #21).
		install.disabled = hq_stock == 0
		_wire_action(install, _install_from_slot.bind(lid))
		_style_cta(install, not install.disabled)
		vbox.add_child(install)
		if hq_stock == 0:
			var hint := _label("Nessun distributore in magazzino: acquistane uno nella Sede → Magazzino distributori (€%.2f)." \
					% GameData.MACHINE_COST, MODAL_SMALL_SIZE)
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint.modulate = COL_DIM
			vbox.add_child(hint)
	if k > 0:
		var space := 0
		for id in game.owned_hq_ids():
			space += int(game.warehouse_space(id))
		var remove := Button.new()
		remove.text = "Rimuovi distributore (torna in magazzino)"
		# La rimozione riporta la macchina in magazzino: serve un posto libero
		# nella sede posseduta (issue #22).
		remove.disabled = space <= 0
		_wire_action(remove, _on_machine_remove_pressed.bind(lid, _selected_slot))
		_style_secondary(remove)
		vbox.add_child(remove)
		if space <= 0:
			var why_text := "Per rimuovere un distributore serve una sede con posto in magazzino."
			if game.has_hq():
				why_text = "Magazzino pieno: vendi un distributore dal magazzino o libera un posto nella sede."
			var why := _label(why_text, MODAL_SMALL_SIZE)
			why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			why.modulate = COL_DIM
			vbox.add_child(why)


func _on_machine_remove_pressed(loc_id: String, slot: int) -> void:
	if not panel.visible or _native_dialog() != null:
		return
	var m: Dictionary = game.machine_at(loc_id, slot)
	if m.is_empty():
		return
	_remove_loc_id = loc_id
	_remove_slot = slot
	_remember_native_machine(m)
	machine_remove_confirm.dialog_text = \
			"Il distributore dello slot %d verrà rimosso: le sue %d unità andranno perse.\nTorna in magazzino (nessun rimborso in cassa)." \
			% [slot + 1, int(m["stock"])]
	_show_native(machine_remove_confirm, _find_action(panel, "Rimuovi distributore (torna in magazzino)"))


func _install_from_slot(loc_id: String) -> void:
	var stocked := _stocked_sites()
	if stocked.size() == 1:
		game.buy_machine(loc_id, stocked[0])
	elif stocked.size() > 1:
		_follow(_show_hq_picker.bind("Da quale magazzino vuoi installare?", "Usa", _stocked_sites_for.bind(loc_id),
			_install_from_hq_picker.bind(loc_id), Callable()))


func _stocked_sites() -> Array:
	return game.owned_hq_ids().filter(func(id: String) -> bool:
		return int(game.hq_offer(id)["resources"]["machines"]) > 0)


func _stocked_sites_for(loc_id: String) -> Array:
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty() or not bool(loc["unlocked"]) or bool(loc["concessione"]["scaduta"]) \
			or game.machine_count(loc_id) >= game.location_max_machines(loc_id):
		return []
	return _stocked_sites()


func _install_from_hq_picker(site_id: String, loc_id: String) -> void:
	if game.buy_machine(loc_id, site_id):
		_close_surface()


func _on_machine_remove_confirmed() -> void:
	var lid := _remove_loc_id
	var slot := _remove_slot
	var valid := _same_native_machine(lid, slot)
	_clear_native_pending(machine_remove_confirm)
	if not valid:
		return
	game.remove_machine(lid, slot)


# --- UI del distributore (pannello v0.4.1) ----------------------------------
# Gerarchia in sezioni riconoscibili: PRODOTTO (passo 1) → SCORTE (passo 2,
# con CTA «Compra scorte») → Prezzo → Stato. L'acquisto resta a riempimento
# completo (nessun inventario separato): il pannello mostra presenti/mancanti,
# costo unitario e totale, e spiega perché l'acquisto è bloccato (pieno,
# guasto, fondi insufficienti).

# Scheda grande del distributore nel pannello macchina (issue #61/#63):
# illustrazione premium per tipo di prodotto, icona prodotto ad alta qualità
# e stato (guasto/scorte basse/esaurite). Nessun effetto sul core: pura UI.
func _build_machine_hero(vbox: VBoxContainer, m: Dictionary, prod: Dictionary, stock: int) -> void:
	var mtype := GameData.machine_type_for_product(String(m["product_id"]))
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Design.box(Design.RAISED, Design.EDGE, 10, 10, 8, 4))
	vbox.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var art := TextureRect.new()
	art.texture = MACHINE_ILLUSTRATIONS.get(mtype, MACHINE_ILLUSTRATIONS["drinks"])
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	art.custom_minimum_size = Vector2(72, 108)
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_meta("machine_type", mtype)
	row.add_child(art)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)
	var captions := {"coffee": "Distributore caffè", "snack": "Distributore snack", "drinks": "Distributore bibite"}
	var title := _label(str(captions.get(mtype, "Distributore")), 15)
	title.theme_type_variation = &"VendingHeading"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(title)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 6)
	info.add_child(prow)
	var idx := PRODUCT_ICON_ORDER.find(String(prod.get("id", "")))
	if idx >= 0:
		var atlas := AtlasTexture.new()
		atlas.atlas = PRODUCT_ICONS_PREMIUM
		atlas.region = Rect2(Vector2(idx * int(PRODUCT_ICON_PREMIUM_SIZE.x), 0), PRODUCT_ICON_PREMIUM_SIZE)
		atlas.filter_clip = true
		var picon := TextureRect.new()
		picon.texture = atlas
		picon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		picon.custom_minimum_size = Vector2(44, 44)
		picon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		prow.add_child(picon)
	var prod_lbl := _label("Prodotto: %s" % str(prod.get("name", "")), 13)
	prod_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prod_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prod_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prow.add_child(prod_lbl)
	var low_threshold := int(GameData.MACHINE_CAPACITY / 4.0)
	var state_txt := "Scorte %d/%d" % [stock, GameData.MACHINE_CAPACITY]
	var state_col: Color = COL_DIM
	if bool(m["broken"]):
		state_txt = "Guasto — ripara il distributore"
		state_col = COL_WARN
	elif stock == 0:
		state_txt = "Vendita ferma: scorte esaurite"
		state_col = COL_ALERT
	elif stock <= low_threshold:
		state_txt = "Scorte basse (%d/%d)" % [stock, GameData.MACHINE_CAPACITY]
		state_col = COL_ALERT
	var state_lbl := _label(state_txt, 12)
	state_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	state_lbl.modulate = state_col
	info.add_child(state_lbl)


func _build_machine_ui(vbox: VBoxContainer, loc: Dictionary, m: Dictionary, slot := 0) -> void:
	var lid: String = loc["id"]
	var prod := GameData.product_by_id(m["product_id"])
	# Le azioni della macchina sono collegate alla locazione E ALLO SLOT
	# (issue #12), non al Dictionary temporaneo dei controlli: il rebuild le
	# dealloca subito. Lo stato si rilegge dal core al momento del rebuild.
	var stock := int(game.machine_at(lid, slot).get("stock", 0))
	var missing := GameData.MACHINE_CAPACITY - stock
	var unit_cost: float = game.stock_unit_cost(prod, game.day)
	var total: float = game.stock_purchase_cost(prod, missing, game.day)

	# Issue #61/#63 (v0.22): scheda illustrata della macchina (tipo caffè/
	# snack/bibite) con icona prodotto premium e stato in evidenza.
	_build_machine_hero(vbox, m, prod, stock)

	# --- Passo 1: prodotto ---------------------------------------------------
	_section(vbox, "PRODOTTO · passo 1")

	var prod_row := HBoxContainer.new()
	prod_row.add_theme_constant_override("separation", 8)
	prod_row.add_child(_label("Vende:", 14))
	var prod_opt := _product_option(lid, String(m["product_id"]), slot)
	prod_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prod_row.add_child(prod_opt)
	vbox.add_child(prod_row)
	_prod_opt = prod_opt

	var prod_hint := _label("Scegli il prodotto prima di comprare le scorte: le scorte si comprano per quello che vendi.", 12)
	prod_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prod_hint.modulate = COL_DIM
	vbox.add_child(prod_hint)

	if stock > 0:
		var warn := _label("Con %d unità a bordo, cambiare prodotto le fa perdere: il distributore riparte con le scorte vuote." % stock, 12)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.modulate = COL_ALERT
		vbox.add_child(warn)

	# --- Passo 2: scorte -------------------------------------------------------
	_section(vbox, "SCORTE · passo 2")

	var stock_row := HBoxContainer.new()
	stock_row.add_theme_constant_override("separation", 8)
	var stock_bar := ProgressBar.new()
	stock_bar.min_value = 0
	stock_bar.max_value = GameData.MACHINE_CAPACITY
	stock_bar.value = stock
	stock_bar.show_percentage = false
	stock_bar.custom_minimum_size = Vector2(200, 16)
	stock_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Barra colorata come il prodotto, come sui distributori in mappa.
	var stock_fill := StyleBoxFlat.new()
	var pcol: Color = MapData.PRODUCT_COL.get(String(m["product_id"]), MapData.COL["machine_g"])
	stock_fill.bg_color = pcol.lightened(0.28)
	var stock_track := StyleBoxFlat.new()
	stock_track.bg_color = Color8(48, 59, 75)
	stock_bar.add_theme_stylebox_override("background", stock_track)
	stock_bar.add_theme_stylebox_override("fill", stock_fill)
	stock_row.add_child(stock_bar)
	stock_row.add_child(_label("%d/%d unità" % [stock, GameData.MACHINE_CAPACITY], 13))
	vbox.add_child(stock_row)

	var units_txt := "Presenti: %d" % stock
	if missing > 0:
		units_txt += " · da comprare: %d" % missing
	else:
		units_txt += " · pieno, niente da comprare"
	var units_label := _label(units_txt, 13)
	units_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(units_label)

	var cost_txt := "Costo unitario €%.2f" % unit_cost
	if missing > 0:
		cost_txt += " · totale €%.2f" % total
	else:
		cost_txt += " · nessuna unità da comprare"
	var cost_label := _label(cost_txt, 13)
	cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(cost_label)

	# CTA prominente: acquisto a riempimento completo.
	var restock_btn := Button.new()
	if missing > 0:
		restock_btn.text = "Compra scorte — €%.2f" % total
	else:
		restock_btn.text = "Scorte piene (%d/%d)" % [GameData.MACHINE_CAPACITY, GameData.MACHINE_CAPACITY]
	var blocked_broken: bool = bool(m["broken"])
	var blocked_cash: bool = float(game.cash) < total
	restock_btn.disabled = missing <= 0 or blocked_broken or blocked_cash
	_style_cta(restock_btn, not restock_btn.disabled)
	if missing > 0:
		_wire_action(restock_btn, _on_restock_pressed.bind(lid, slot))
	vbox.add_child(restock_btn)

	var explain := _label(_restock_explanation(blocked_broken, missing, total), 12)
	explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explain.modulate = _restock_explanation_color(blocked_broken, missing, total)
	vbox.add_child(explain)

	# --- Prezzo di vendita (slider live, senza rebuild) ------------------------
	_section(vbox, "PREZZO DI VENDITA")

	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 8)
	var price_title := _label("Prezzo:", 14)
	var price_tooltip := "Fattore prezzo della domanda: (listino / prezzo) ^ %s, entro i limiti della curva. Incasso = unità vendute × prezzo." \
			% str(GameData.ELASTICITY).replace(".", ",")
	_explain(price_title, price_tooltip)
	price_row.add_child(price_title)
	var base_price := float(prod["price"])
	var slider := HSlider.new()
	slider.min_value = base_price * 0.5
	slider.set_meta("nav_key", "price")
	slider.accessibility_name = "Prezzo di vendita"
	slider.max_value = base_price * 2.5
	slider.step = 0.05
	slider.value = float(m["price"])
	slider.custom_minimum_size = Vector2(200, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var price_txt := _label("€%.2f" % float(m["price"]), 13)
	_explain(price_txt, price_tooltip)
	slider.tooltip_text = price_tooltip
	slider.value_changed.connect(func(v: float) -> void:
		game.set_price(lid, v, slot)
		price_txt.text = "€%.2f" % v
		_refresh_forecast()
		price_save_timer.start()
	)
	slider.drag_ended.connect(func(value_changed: bool) -> void:
		if value_changed:
			price_save_timer.stop()
			_save_price()
	)
	price_row.add_child(slider)
	price_row.add_child(price_txt)
	vbox.add_child(price_row)

	# --- Stato macchina --------------------------------------------------------
	_section(vbox, "STATO MACCHINA")

	var cond_row := HBoxContainer.new()
	cond_row.add_theme_constant_override("separation", 8)
	cond_row.add_child(_label("Stato:", 14))
	var cond_bar := ProgressBar.new()
	cond_bar.min_value = 0
	cond_bar.max_value = 100
	cond_bar.value = float(m["condition"])
	cond_bar.show_percentage = false
	cond_bar.custom_minimum_size = Vector2(200, 16)
	cond_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cond_fill := StyleBoxFlat.new()
	cond_fill.bg_color = COL_WARN if blocked_broken else Color8(120, 200, 130)
	cond_bar.add_theme_stylebox_override("fill", cond_fill)
	cond_row.add_child(cond_bar)
	var cond_txt := _label("", 13)
	if blocked_broken:
		cond_txt.text = "GUASTA"
		cond_txt.modulate = COL_WARN
	else:
		cond_txt.text = "%d%%" % int(m["condition"])
	cond_row.add_child(cond_txt)
	vbox.add_child(cond_row)

	if blocked_broken:
		var broken_note := _label("Nessuna vendita finché la macchina non è riparata.", 12)
		broken_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		broken_note.modulate = COL_WARN
		vbox.add_child(broken_note)
		if _hq_resource_count("technicians") > 0:
			# Issue #25: con un tecnico in forza la riparazione automatica
			# arriva a fine giornata; resta possibile riparare a mano subito.
			var tech_note := _label("Tecnico in forza: riparazione automatica al prossimo giorno (€%.2f)." % GameData.REPAIR_COST, 12)
			tech_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			tech_note.modulate = COL_OK
			vbox.add_child(tech_note)
	elif float(m["condition"]) < GameData.BREAKDOWN_SAFE_CONDITION:
		# Issue #24: il rischio di guasto cresce al calare della condizione
		# sotto la soglia di sicurezza (50%): l'avviso accompagna tutta la
		# fascia a rischio, non solo la soglia storica del 30%.
		var wear_note := _label("Usura elevata: rischio guasto, valuta una riparazione.", 12)
		wear_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wear_note.modulate = COL_ALERT
		vbox.add_child(wear_note)

	if blocked_broken or float(m["condition"]) < 60.0:
		var repair_btn := Button.new()
		repair_btn.text = "Ripara (€%.2f)" % GameData.REPAIR_COST
		repair_btn.disabled = game.cash < GameData.REPAIR_COST
		_wire_action(repair_btn, game.repair.bind(lid, slot))
		vbox.add_child(repair_btn)

	if game.has_hq() and not bool(loc["concessione"]["scaduta"]):
		_section(vbox, "CONSEGNE AUTOMATICHE")
		var priority := OptionButton.new()
		priority.set_meta("nav_key", "priority")
		priority.accessibility_name = "Priorità di consegna"
		_register_choice_popup(priority)
		priority.tooltip_text = "A parità di priorità, viene servito prima chi ha meno scorte."
		var ids := ["high", "normal", "low"]
		for title in ["Priorità alta", "Priorità normale", "Priorità bassa"]:
			priority.add_item(title)
		priority.select(maxi(0, ids.find(game.delivery_priority(lid))))
		priority.item_selected.connect(func(index: int) -> void:
			game.set_delivery_priority(lid, ids[index])
		)
		vbox.add_child(priority)


# Titolo di sezione: linea divisoria + etichetta in colore d'accento.
func _section(vbox: VBoxContainer, title: String) -> void:
	var sep := ColorRect.new()
	sep.color = Color(0.98, 0.87, 0.38, 0.30)
	sep.custom_minimum_size = Vector2(0, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sep)
	var t := _label(title, MODAL_SMALL_SIZE)
	t.modulate = MapData.COL["highlight"]
	vbox.add_child(t)


# Selettore prodotto con icone (16×16 dall'atlante prodotti). Lo slot
# (issue #12) identifica la macchina su cui agisce il selettore.
func _product_option(loc_id: String, product_id: String, slot := 0) -> OptionButton:
	var prod_opt := OptionButton.new()
	prod_opt.set_meta("nav_key", "product")
	prod_opt.accessibility_name = "Prodotto in vendita"
	_register_choice_popup(prod_opt)
	prod_opt.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for i in range(GameData.PRODUCTS.size()):
		var product: Dictionary = GameData.PRODUCTS[i]
		var icon_index := PRODUCT_ICON_ORDER.find(product["id"])
		if icon_index < 0:
			prod_opt.add_item(product["name"], i)
			continue
		var icon := AtlasTexture.new()
		icon.atlas = PRODUCT_ICONS
		icon.region = Rect2(Vector2(icon_index * PRODUCT_ICON_SIZE.x, 0), PRODUCT_ICON_SIZE)
		prod_opt.add_icon_item(icon, product["name"], i)
	prod_opt.select(_product_index(product_id))
	prod_opt.item_selected.connect(func(idx: int) -> void:
		_on_product_selected(loc_id, idx, slot)
	)
	return prod_opt


# Selezione prodotto dall'OptionButton. Con scorte residue il cambio le
# perderebbe (GameState.set_product azzera lo stock): chiediamo conferma e
# riportiamo la selezione al prodotto attuale fino alla risposta del giocatore.
func _on_product_selected(loc_id: String, idx: int, slot := 0) -> void:
	if not panel.visible or _native_dialog() != null:
		return
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty():
		return
	var m: Dictionary = game.machine_at(loc_id, slot)
	if m.is_empty():
		return
	var pid: String = String(GameData.PRODUCTS[idx]["id"])
	if String(m["product_id"]) == pid:
		return
	var stock := int(m["stock"])
	if stock > 0:
		if _prod_opt != null:
			_prod_opt.select(_product_index(String(m["product_id"])))
		_pending_product_id = pid
		_confirm_loc_id = loc_id
		_confirm_slot = slot
		_remember_native_machine(m)
		var old_prod := GameData.product_by_id(String(m["product_id"]))
		var new_prod := GameData.product_by_id(pid)
		product_confirm.dialog_text = \
				"Cambi da %s a %s.\nLe %d unità rimaste andranno perse.\nIl prezzo di vendita torna a €%.2f." \
				% [old_prod["name"], new_prod["name"], stock, float(new_prod["price"])]
		_show_native(product_confirm, _prod_opt)
	else:
		game.set_product(loc_id, pid, slot)


func _on_restock_pressed(loc_id: String, slot := 0) -> void:
	# Rileggere lo stato al momento del click, non da un Dictionary
	# temporaneo dei controlli: il rebuild lo dealloca subito.
	# Diff dello stock (v0.5.0): se il rifornimento è riuscito lo stock è
	# cresciuto — un solo suono per azione, non per unità acquistate.
	# Rifornimenti falliti (fondi, macchina rotta, pieno) non cambiano lo
	# stock e restano silenziosi.
	var prima := _stock_di(loc_id, slot)
	game.restock(loc_id, slot)
	if _stock_di(loc_id, slot) > prima:
		_play_suono("erogazione")


# Stock corrente di una locazione/slot (-1 se non c'è distributore): serve al
# diff prima/dopo del rifornimento.
func _stock_di(loc_id: String, slot := 0) -> int:
	var m: Dictionary = game.machine_at(loc_id, slot)
	if m.is_empty():
		return -1
	return int(m["stock"])


func _on_product_change_confirmed() -> void:
	var lid := _confirm_loc_id
	var pid := _pending_product_id
	var slot := _confirm_slot
	var valid := not pid.is_empty() and _same_native_machine(lid, slot)
	_clear_native_pending(product_confirm)
	if not valid:
		return
	game.set_product(lid, pid, slot)


# Stile "8-bit" del pulsante d'azione principale: piatto, bordo scuro con
# lato inferiore più spesso (effetto "profondità"), niente angoli arrotondati.
func _style_cta(btn: Button, enabled: bool) -> void:
	Design.style_button(btn, "primary" if enabled else "secondary", 16, 7, MODAL_CTA_SIZE)


# Stile del CTA del turno («Avanza giorno», v0.7.0 audit P2-6): stesso
# accento giallo dei CTA dei modal (_style_cta / MapData.COL["highlight"]),
# testo scuro e varianti hover/pressed. Lo stylebox DISABILITATO viene
# impostato insieme agli altri (a differenza di _style_cta), così lo stato
# disabilitato resta leggibile — COL_DIM su grigio scuro.
func _style_top_cta(btn: Button) -> void:
	Design.style_button(btn, "primary", 14, 6, MODAL_CTA_SIZE)


# Stile dei pulsanti SECONDARI (v0.7.0, audit P2-5/P2-6): outline tenue,
# sfondo trasparente, testo di default — gerarchia chiara sotto il CTA
# primario giallo. Niente giallo qui: il giallo resta l'accento del CTA
# primario altrove (bando, rifornimento, «Avanza giorno»).
func _style_secondary(btn: Button) -> void:
	Design.style_button(btn, "secondary", 14, 6, Design.SECONDARY_SIZE)


# Spiegazione del motivo per cui l'acquisto è possibile o bloccato.
func _restock_explanation(broken: bool, missing: int, total: float) -> String:
	if broken:
		return "Macchina rotta: prima ripara, poi compra le scorte."
	if missing <= 0:
		return "Scorte al massimo (%d/%d): vendi per liberare spazio." \
				% [GameData.MACHINE_CAPACITY, GameData.MACHINE_CAPACITY]
	if float(game.cash) < total:
		return "Fondi insufficienti: servono €%.2f, in cassa €%.2f." % [total, float(game.cash)]
	return "L'acquisto riempie il distributore fino a %d/%d unità." \
			% [GameData.MACHINE_CAPACITY, GameData.MACHINE_CAPACITY]


func _restock_explanation_color(broken: bool, missing: int, total: float) -> Color:
	if broken:
		return COL_WARN
	if missing <= 0:
		return COL_OK
	if float(game.cash) < total:
		return COL_ALERT
	return COL_DIM


# --- Modal locazione: bando / accordo diretto / rinnovo ---------------------

func _build_modal() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)

	modal_backdrop = ColorRect.new()
	modal_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Backdrop leggermente più scuro (v0.7.0, audit P1-3): 0.55 → 0.65 per un
	# fondale più omogeneo dietro il pannello opaco.
	modal_backdrop.color = Color(0, 0, 0, 0.65)
	modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_backdrop.gui_input.connect(_on_modal_backdrop_input)
	modal_backdrop.visible = false
	layer.add_child(modal_backdrop)

	modal_panel = PanelContainer.new()
	modal_panel.theme = _design_theme
	modal_panel.anchor_left = 0.5
	modal_panel.anchor_top = 0.5
	modal_panel.anchor_right = 0.5
	modal_panel.anchor_bottom = 0.5
	# 500×490 (v0.6.0): il modal del bando a offerta libera (range + slider +
	# regola + stima di domanda) richiede ~459 px di contenuto misurati con
	# il layout reale; 490 px lasciano margine e restano comodi nel viewport
	# 1100×720 (≥ 115 px liberi per lato).
	modal_panel.offset_left = -250.0
	modal_panel.offset_top = -245.0
	modal_panel.offset_right = 250.0
	modal_panel.offset_bottom = 245.0
	# Pannello OPACO (v0.7.0, audit grafico P1-3): il stylebox di tema è
	# semitrasparente e faceva trapassare mappa e tratteggi; bg scuro pieno
	# #17181C, bordo sottile coerente col pannello distributore, angoli
	# leggeri. Margini contenenti: il contenuto del bando (~459 px) resta
	# entro i 490 px di altezza (490−24−2 di bordo = 464).
	var msb := Design.box(Design.SURFACE, Design.EDGE.lightened(0.10), 14, 14, 10, 12)
	modal_panel.add_theme_stylebox_override("panel", msb)
	modal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_panel.visible = false
	layer.add_child(modal_panel)
	_connect_reveal(modal_panel)


func _on_modal_backdrop_input(event: InputEvent) -> void:
	_handle_backdrop(modal_backdrop, event)


func _on_district_clicked(loc_id: String) -> void:
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty() or (bool(loc["unlocked"]) and not bool(loc["concessione"]["scaduta"])):
		return
	var renewal := bool(loc["unlocked"])
	if _route_rendering and renewal != bool(_route.get("renewal", false)):
		return
	if not _begin_route("modal", "district:" + loc_id, _on_district_clicked.bind(loc_id)):
		return
	_route["renewal"] = renewal
	var vbox := _new_modal_contents()

	if not loc["unlocked"]:
		if String(loc["tipo"]) == "pubblico":
			_build_bando_ui(vbox, loc)
		else:
			_build_accordo_ui(vbox, loc)
	elif bool(loc["concessione"]["scaduta"]):
		_build_rinnovo_ui(vbox, loc)
	# Il modal appena costruito riceve la misura touch della size corrente (P1-5).
	_refresh_touch_heights()


func _new_modal_contents(dismissible := true, scroll_sheet := true, dismiss_caption := "") -> VBoxContainer:
	_discard_contents(modal_panel)
	var contents := VBoxContainer.new()
	contents.child_entered_tree.connect(_dress_modal_title)
	# Separazione compatta (issue #7): 8 px tra le righe del modal; in
	# portrait 6 px (issue #27) per alleggerire la scheda mobile.
	var portrait_modal := is_portrait_vp(get_viewport_rect().size)
	_modal_portrait = portrait_modal
	contents.add_theme_constant_override("separation", 6 if portrait_modal else 8)
	if portrait_modal and scroll_sheet:
		var sheet := VBoxContainer.new()
		sheet.add_theme_constant_override("separation", 6)
		modal_panel.add_child(sheet)
		if dismissible:
			_add_mobile_sheet_close(sheet, _close_surface, dismiss_caption)
		var scroll := ScrollContainer.new()
		scroll.set_meta("nav_key", "sheet_scroll")
		_make_scroll_touch_friendly(scroll)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		contents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sheet.add_child(scroll)
		scroll.add_child(contents)
	else:
		modal_panel.add_child(contents)
	return contents


func _dress_modal_title(node: Node) -> void:
	if not node is Label or node.get_theme_font_size("font_size") != MODAL_TITLE_SIZE:
		return
	var title := node as Label
	title.theme_type_variation = &"VendingHeading"
	var background := Design.box(Design.RAISED, Design.EDGE, 8, 8, 3)
	background.set_content_margin(SIDE_LEFT, 33)
	title.add_theme_stylebox_override("normal", background)
	var icon := _hud_icon(1)
	title.add_child(icon)
	icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_MINSIZE)
	icon.position.x = 8.0


# Solo compositing: a ogni apertura hitbox, focus e layout sono già definitivi.
# Headless non crea Tween né stati visivi intermedi.
func _connect_reveal(surface: Control) -> void:
	if DisplayServer.get_name() == "headless":
		return
	surface.visibility_changed.connect(func() -> void:
		var active: Tween = surface.get_meta("reveal", null) if surface.has_meta("reveal") else null
		if active != null and active.is_valid():
			active.kill()
		surface.modulate.a = 1.0
		if surface.is_visible_in_tree() and not OS.has_environment("VT_REDUCE_MOTION"):
			_fade_in(surface)
	)


static func _fade_in(surface: Control) -> void:
	# Issue #61 (v0.22): ingresso più deciso - dissolvenza da trasparente e
	# leggero scale-in dal centro; solo compositing (hitbox/focus/layout già
	# definitivi), quindi i test headless non sono toccati.
	surface.modulate.a = 0.0
	surface.pivot_offset = surface.size * 0.5
	surface.scale = Vector2(0.985, 0.985)
	var reveal := surface.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_parallel(true)
	reveal.tween_property(surface, "modulate:a", 1.0, 0.16)
	reveal.tween_property(surface, "scale", Vector2.ONE, 0.16)
	surface.set_meta("reveal", reveal)


func _add_mobile_sheet_close(sheet: VBoxContainer, action: Callable, caption := "") -> void:
	var close := Button.new()
	close.text = caption if not caption.is_empty() else _close_caption()
	close.tooltip_text = close.text
	close.accessibility_name = close.text
	close.custom_minimum_size = Vector2(44, 44)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	_wire_action(close, action)
	sheet.add_child(close)


# Aggiunge un blocco di righe al modal SENZA ScrollContainer interno nei casi
# tipici (issue #7). Solo quando il blocco è davvero lungo (wrap = true) lo
# racchiude in uno scroll di sicurezza con altezza minima ridotta: in portrait
# resta comunque lo scroll esterno della scheda come rete di sicurezza.
func _add_rows_block(contents: VBoxContainer, rows: VBoxContainer, wrap: bool, min_height: float) -> void:
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not wrap:
		contents.add_child(rows)
		return
	var scroll := ScrollContainer.new()
	_make_scroll_touch_friendly(scroll)
	scroll.custom_minimum_size.y = min_height
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	contents.add_child(scroll)
	scroll.add_child(rows)


func _show_gazette() -> void:
	if not _begin_route("modal", "gazette", _show_gazette):
		return
	var contents := _new_modal_contents()
	contents.add_child(_label("Gazzetta del giorno", MODAL_TITLE_SIZE))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 3)
	var briefing: Dictionary = game.daily_briefing()
	var pending: Array = game.pending_decisions()
	_add_gazette_events(rows, "Oggi in città", _city_events_today(), true)
	_add_gazette_events(rows, "Domani", game.upcoming_events(), false)
	if briefing["available"]:
		_gazette_heading(rows, "Riepilogo · giorno %d" % int(briefing["day"]))
		_add_summary_line(rows, "Incassi €%.2f · Scorte €%.2f · Canoni €%.2f" % [
			briefing["revenue"], briefing["stock_cost"], briefing["rent"]])
		_add_summary_line(rows, "Riparazioni €%.2f · Sede €%.2f" % [briefing["maintenance"], briefing["hq_cost"]])
		_add_net_line(rows, "Margine", float(briefing["net"]))
		for entry in [["best", "Cliente migliore"], ["weakest", "Da migliorare"]]:
			var client: Dictionary = briefing[entry[0]]
			if not client.is_empty():
				_add_row_link(rows, "%s: %s (€%.2f)" % [entry[1], client["name"], client["revenue"]],
					_open_network_machine.bind(String(client["loc_id"]), 0))
	else:
		_add_summary_line(rows, "La gazzetta arriva dopo il primo giorno di attività.")

	_gazette_heading(rows, "Consiglio del giorno")
	_add_gazette_advice(rows, pending)
	_gazette_heading(rows, "Pendenti prima del turno")
	if pending.is_empty():
		_add_summary_line(rows, "Nessuna decisione pendente.", MODAL_SMALL_SIZE)
	for decision in pending.slice(0, 6):
		var link := _add_row_link(rows, decision["text"], _open_gazette_decision.bind(decision))
		link.set_meta("pending_kind", decision["kind"])
		link.set_meta("pending_loc", decision["loc_id"])
	if pending.size() > 6:
		_add_row_link(rows, "Altre decisioni: %d · Apri Rete" % (pending.size() - 6), _show_network)

	# Il core può riportare gli stessi avvisi nelle note e nei pendenti.
	# Mostra le note rimanenti una sola volta, dopo le azioni.
	var extra_notes: Array = briefing["notes"].duplicate()
	for decision in pending.slice(0, 6):
		extra_notes.erase(decision["text"])
	if not extra_notes.is_empty():
		_gazette_heading(rows, "Note")
		for note in extra_notes:
			_add_summary_line(rows, note, MODAL_SMALL_SIZE).modulate = COL_DIM
	_gazette_heading(rows, "Ultime notizie")
	for line in game.log_lines.slice(-5):
		_add_summary_line(rows, line, MODAL_SMALL_SIZE).modulate = COL_DIM
	_add_rows_block(contents, rows, not _modal_portrait, 100.0)
	if not _modal_portrait:
		_add_row_link(contents, _close_caption(), _close_surface).alignment = HORIZONTAL_ALIGNMENT_CENTER
	_refresh_touch_heights()


func _gazette_heading(parent: VBoxContainer, text: String) -> void:
	var title := _add_summary_line(parent, text, MODAL_BODY_SIZE)
	title.theme_type_variation = &"VendingHeading"
	title.add_theme_color_override("font_color", Design.ACCENT)
	title.add_theme_stylebox_override("normal", Design.box(Design.RAISED, Design.EDGE, 6, 6, 2))


func _city_event_title(entry: Dictionary, active: bool) -> String:
	var title := String(entry["name"])
	if active and entry["kind"] == "cycle":
		title += " · ancora %d gg" % int(entry["days_left"])
	return title


func _city_event_tint(entry: Dictionary) -> Color:
	match entry["kind"]:
		"surprise":
			return COL_OK if entry["lucky"] else COL_WARN
		"cycle":
			return CITY_CYCLE_TINT
		_:
			return CITY_EVENT_TINT


func _city_event_caption(entry: Dictionary) -> String:
	match entry["kind"]:
		"surprise":
			return "Imprevisto fortunato" if entry["lucky"] else "Imprevisto sfortunato"
		"cycle":
			return "Ciclo"
		_:
			return "Evento"


func _city_events_today() -> Array:
	# Metti l'unico imprevisto per primo, senza cambiare l'ordine del calendario.
	var entries: Array = game.active_events()
	for i in range(entries.size()):
		if entries[i]["kind"] == "surprise":
			entries.push_front(entries.pop_at(i))
			break
	return entries


func _add_gazette_events(rows: VBoxContainer, heading: String, entries: Array, active: bool) -> void:
	if entries.is_empty():
		return
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 3)
	rows.add_child(section)
	_gazette_heading(section, heading)
	for entry: Dictionary in entries:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		section.add_child(line)
		var tint := _city_event_tint(entry)
		var chip := _label(_city_event_caption(entry), MODAL_SMALL_SIZE)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.add_theme_color_override("font_color", tint)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(tint, 0.13)
		box.content_margin_left = 4
		box.content_margin_right = 4
		box.set_corner_radius_all(2)
		chip.add_theme_stylebox_override("normal", box)
		line.add_child(chip)
		var title := _label(_city_event_title(entry, active), MODAL_BODY_SIZE)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(title)
		_add_summary_line(section, entry["description"], MODAL_SMALL_SIZE).modulate = COL_DIM


func _add_net_line(parent: VBoxContainer, title: String, net: float) -> void:
	_add_summary_line(parent, "%s: %+.2f €" % [title, net]).modulate = COL_OK if net >= 0.0 else COL_ALERT


func _add_row_link(parent: VBoxContainer, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_secondary(button)
	button.add_theme_font_size_override("font_size", MODAL_BODY_SIZE)
	parent.add_child(button)
	_wire_action(button, action, true)
	return button


func _add_gazette_advice(rows: VBoxContainer, pending: Array) -> void:
	for loc in game.locations:
		if not loc["unlocked"] or loc["concessione"]["scaduta"]:
			continue
		var lid := String(loc["id"])
		for slot in game.machine_count(lid):
			var advice: Dictionary = game.price_advice(lid, slot)
			if advice["too_high"]:
				var link := _add_row_link(rows, advice["text"], _open_network_machine.bind(lid, slot))
				link.set_meta("price_advice_slot", slot)
				return
	if not pending.is_empty():
		_add_row_link(rows, pending[0]["text"], _open_gazette_decision.bind(pending[0]))
	else:
		_add_summary_line(rows, "Nessuna urgenza: avanza il giorno e amplia la rete.")


func _open_gazette_decision(decision: Dictionary) -> void:
	var lid := String(decision["loc_id"])
	if decision["kind"] == "warehouse":
		var sites := _stocked_sites()
		if sites.size() == 1:
			_show_machine_warehouse(String(sites[0]))
		elif sites.size() > 1:
			_show_hq_picker("Scegli un magazzino", "Apri", _stocked_sites, _show_machine_warehouse, Callable())
	elif not lid.is_empty():
		_open_network_machine(lid, 0)
	else:
		_show_network()


func _on_hq_site_clicked(site_id: String) -> void:
	if game.is_bankrupt():
		return
	# Issue #64: sotto l'overlay «Rete» il tocco di una sede posseduta ISOLA
	# la sua copertura (il secondo tocco sulla stessa sede torna a tutte le
	# sedi). Nessun modal e nessun centraggio: gli anelli e il pannello si
	# aggiornano, la vista resta dove il giocatore l'ha messa.
	if city_map.data_overlay == "distance" and game.owned_hq_ids().has(site_id):
		if city_map.get_coverage_focus() == site_id and city_map.get_coverage_focus_level() == 0:
			city_map.set_coverage_focus("")
		else:
			city_map.set_coverage_focus(site_id, 0)
		_refresh_coverage_panel()
		return
	_show_hq_site(site_id)


func _hq_button(parent: Container, title: String, action: Callable, primary := false, disabled := false, follow := false) -> Button:
	var button := Button.new()
	button.text = title
	button.disabled = disabled
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if action.is_valid():
		_wire_action(button, action, follow)
	if primary:
		_style_top_cta(button)
	else:
		_style_secondary(button)
	parent.add_child(button)
	return button


func _hq_modal(title: String) -> VBoxContainer:
	var contents := _new_modal_contents(false)
	_add_summary_line(contents, title, MODAL_TITLE_SIZE)
	return contents


func _hq_level(level: int) -> String:
	return "Liv. %d %s" % [level, "★".repeat(level)]


func _hq_capacity_line(cap: Dictionary) -> String:
	return "Furgoni %d · Operatori %d · Tecnici %d · Magazzino %d" % [
		cap["vehicles"], cap["staff"], cap["technicians"], cap["storage"]]


func _hq_used_line(res: Dictionary, cap: Dictionary) -> String:
	return "Furgoni %d/%d · Operatori %d/%d · Tecnici %d/%d · Magazzino %d/%d" % [
		res["vehicles"], cap["vehicles"], res["staff"], cap["staff"],
		res["technicians"], cap["technicians"], res["machines"], cap["storage"]]


func _hq_shortfall(contents: VBoxContainer, price: float, purpose: String) -> void:
	if game.cash < price:
		_add_summary_line(contents, "Ti mancano €%.2f %s." % [price - game.cash, purpose],
			MODAL_SMALL_SIZE).modulate = COL_ALERT


func _show_hq_site(site_id: String, confirm_sale := false, confirm_upgrade := false) -> void:
	var offer: Dictionary = game.hq_offer(site_id)
	if offer.is_empty():
		return
	var mode := "sale" if confirm_sale else ("upgrade" if confirm_upgrade else "site")
	if mode != "site" and not bool(offer["owned"]):
		return
	if confirm_upgrade and int(offer["level"]) >= int(offer["max_level"]):
		return
	if not _begin_route("modal", "hq:%s:%s" % [mode, site_id],
			_show_hq_site.bind(site_id, confirm_sale, confirm_upgrade),
			mode == "site", _show_hq_site.bind(site_id) if mode != "site" else Callable()):
		return
	var contents := _hq_modal(String(offer["name"]))
	var level := int(offer["level"])
	var resources: Dictionary = offer["resources"]
	if not bool(offer["owned"]):
		var cap := GameData.hq_capacity(1)
		_add_summary_line(contents, "Lotto edificabile · 10×6")
		_add_summary_line(contents, "Anteprima Liv. 1 · Raggio %d tile · Utenza €%.2f/giorno" % [
			cap["radius"], GameData.hq_upkeep(1)])
		_add_summary_line(contents, "Posti: " + _hq_capacity_line(cap))
		_hq_shortfall(contents, float(offer["price"]), "per acquistare questo lotto")
		# Issue #64: l'acquisto si può anteprima sulla mappa (aneli tratteggiati
		# al Liv. 1 del lotto libero) senza comprare: coppia compatta di pulsanti
		# (in portrait impilati: le etichette non si tagliano a 414 px).
		var buy_row := _pair_box(_modal_portrait)
		contents.add_child(buy_row)
		_hq_button(buy_row, "Acquista sede · €%.2f" % offer["price"], func() -> void:
			if game.buy_hq(site_id):
				_refresh_route()
		, true, not bool(offer["can_buy"]))
		_coverage_preview_btn(buy_row, site_id, 1)
		if game.has_hq():
			_hq_button(contents, "Trasferisci una sede qui…", _choose_hq_transfer.bind(site_id), false, false, true)
	elif confirm_sale:
		var vans := int(resources["vehicles"]) * GameData.VEHICLE_RESALE
		var stock := int(resources["machines"]) * GameData.MACHINE_WAREHOUSE_RESALE
		_add_summary_line(contents, "Ricavi €%.2f" % offer["resale"])
		_add_summary_line(contents, "Lotto e potenziamenti (70%%): €%.2f · Furgoni: €%.2f · Magazzino: €%.2f" % [
			float(offer["resale"]) - vans - stock, vans, stock])
		_add_summary_line(contents, "Operatori e tecnici congedati. Distributori installati e contratti restano tuoi.")
		if game.owned_hq_ids().size() == 1:
			_add_summary_line(contents, "È l’ultima sede: senza una sede non puoi installare o rimuovere distributori.").modulate = COL_ALERT
		_hq_button(contents, "Conferma vendita", func() -> void:
			if game.sell_hq(site_id):
				_finish_hq_change(site_id)
		, true)
	elif confirm_upgrade and level < int(offer["max_level"]):
		var next := GameData.hq_capacity(level + 1)
		_add_summary_line(contents, "Anteprima: Liv. %d → Liv. %d" % [level, level + 1])
		_add_summary_line(contents, "Prima: " + _hq_capacity_line(offer["capacity"]))
		_add_summary_line(contents, "Dopo: " + _hq_capacity_line(next))
		_add_summary_line(contents, "Raggio %d → %d tile · Utenza €%.2f → €%.2f/giorno" % [
			offer["radius"], next["radius"], offer["upkeep"], GameData.hq_upkeep(level + 1)])
		# Issue #64: anteprima della rete del potenziamento (core hq_coverage_next):
		# quante locazioni migliorano fascia e quante entrano al 100%.
		var nxt: Dictionary = game.hq_coverage_next(site_id)
		if not nxt.is_empty():
			_add_summary_line(contents, "Anteprima Liv. %d: migliorano %d locazioni · %d entrano al 100%%" % [
				level + 1, int(nxt["improved"]), int(nxt["gained_100"])], MODAL_SMALL_SIZE)
			_add_summary_line(contents, "Anelli tratteggiati = livello successivo", MODAL_SMALL_SIZE)
		_hq_shortfall(contents, float(offer["upgrade_cost"]), "per potenziare la sede")
		var upgrade_row := _pair_box(_modal_portrait)
		contents.add_child(upgrade_row)
		_hq_button(upgrade_row, "Conferma potenziamento · €%.2f" % offer["upgrade_cost"], func() -> void:
			if game.upgrade_hq(site_id):
				_finish_hq_change(site_id)
		, true, not bool(offer["can_upgrade"]))
		_coverage_preview_btn(upgrade_row, site_id, level + 1)
	else:
		_add_summary_line(contents, "%s · Raggio %d tile" % [_hq_level(level), offer["radius"]])
		_add_summary_line(contents, _hq_used_line(resources, offer["capacity"]))
		var shortage: String = game.hq_team_shortage(site_id)
		if not shortage.is_empty():
			_add_summary_line(contents, "Squadre a 0: %s." % shortage, MODAL_SMALL_SIZE).modulate = COL_WARN
		_add_summary_line(contents, "Squadre attive %d · Costo €%.2f/giorno" % [offer["teams"], offer["daily_cost"]])
		# Issue #64: riassunto compatto della rete (stessi numeri di HUD e anelli).
		var cov: Dictionary = game.hq_coverage(site_id)
		if not cov.is_empty():
			_add_summary_line(contents, _coverage_line(cov, "Rete"), MODAL_SMALL_SIZE)
		# Coppie compatte (issue #64): il modal sede resta leggibile senza
		# scorrere in portrait e entro 490 px su desktop (in portrait le coppie
		# si impilano: le etichette non si tagliano a 414 px).
		var actions_row := _pair_box(_modal_portrait)
		contents.add_child(actions_row)
		_hq_button(actions_row, "Squadra e capacità consegne", _show_delivery_team.bind(site_id), false, false, true)
		_hq_button(actions_row, "Magazzino distributori", _show_machine_warehouse.bind(site_id), false, false, true)
		if level < int(offer["max_level"]):
			_hq_shortfall(contents, float(offer["upgrade_cost"]), "per potenziare la sede")
			var upgrade_pair := _pair_box(_modal_portrait)
			contents.add_child(upgrade_pair)
			_hq_button(upgrade_pair, "Potenzia sede · €%.2f" % offer["upgrade_cost"],
				_show_hq_site.bind(site_id, false, true), true, not bool(offer["can_upgrade"]), true)
			_coverage_preview_btn(upgrade_pair, site_id, 0)
		else:
			_coverage_preview_btn(contents, site_id, 0)
		if game.owned_hq_ids().size() > 1:
			_hq_button(contents, "Sposta risorse…", _choose_hq_move.bind(site_id), false, false, true)
		_hq_button(contents, "Vendi sede…", _show_hq_site.bind(site_id, true), false, false, true)
	if confirm_sale or confirm_upgrade:
		_hq_button(contents, "Annulla", _close_surface)
	else:
		_hq_button(contents, _close_caption(), _close_surface)
	_refresh_touch_heights()


func _choose_hq_transfer(to_id: String) -> void:
	var ids: Array = game.owned_hq_ids()
	if ids.size() == 1:
		_preview_hq_transfer(String(ids[0]), to_id)
	elif ids.size() > 1:
		_show_hq_picker("Quale sede vuoi trasferire?", "Trasferisci", _transfer_sources.bind(to_id),
			func(from_id: String) -> void: _preview_hq_transfer(from_id, to_id), _show_hq_site.bind(to_id))


func _transfer_sources(to_id: String) -> Array:
	var offer: Dictionary = game.hq_offer(to_id)
	return [] if offer.is_empty() or bool(offer["owned"]) else game.owned_hq_ids()


func _preview_hq_transfer(from_id: String, to_id: String) -> void:
	var origin: Dictionary = game.hq_offer(from_id)
	var target: Dictionary = game.hq_offer(to_id)
	if not bool(origin.get("owned", false)) or target.is_empty() or bool(target["owned"]):
		return
	if not _begin_route("modal", "hq:transfer:%s:%s" % [from_id, to_id],
			_preview_hq_transfer.bind(from_id, to_id), false, _show_hq_site.bind(to_id)):
		return
	var contents := _hq_modal("Conferma trasferimento sede")
	var trade_in := GameData.HQ_LOT_PRICE * GameData.HQ_RESALE_FRACTION
	var due := GameData.HQ_LOT_PRICE - trade_in
	_add_summary_line(contents, "%s → %s · %s" % [origin["name"], target["name"], _hq_level(origin["level"])])
	_add_summary_line(contents, "Permuta del lotto (70%%): €%.2f · Nuovo lotto: €%.2f" % [trade_in, target["price"]])
	_add_summary_line(contents, "Conguaglio da pagare: €%.2f" % due)
	_add_summary_line(contents, "Sposti livello e risorse senza congedi. Il lotto di origine torna libero; i distributori installati restano dove sono.")
	# Issue #64: copertura sul lotto di destinazione AL LIVELLO D'ORIGINE
	# (il trasferimento porta livello e risorse, non il raggio attuale).
	var cov: Dictionary = game.hq_coverage(to_id, int(origin["level"]))
	if not cov.is_empty():
		_add_summary_line(contents, "Copertura dopo il trasferimento (Liv. %d): %s" % [
			int(origin["level"]), _coverage_line(cov)], MODAL_SMALL_SIZE)
	_hq_shortfall(contents, due, "per il conguaglio")
	var confirm_row := _pair_box(_modal_portrait)
	contents.add_child(confirm_row)
	_hq_button(confirm_row, "Conferma trasferimento", func() -> void:
		if game.transfer_hq(from_id, to_id):
			_finish_hq_change(to_id)
	, true, game.cash < due)
	_coverage_preview_btn(confirm_row, to_id, int(origin["level"]))
	_hq_button(contents, "Annulla", _close_surface)
	_refresh_touch_heights()


func _show_hq_picker(title: String, action: String, choices: Callable, selected: Callable, back: Callable) -> void:
	var ids: Array = choices.call()
	if ids.is_empty():
		return
	if not _begin_route("modal", "picker:" + title,
			_show_hq_picker.bind(title, action, choices, selected, back), true, back):
		return
	var contents := _hq_modal(title)
	var rows := VBoxContainer.new()
	for id: String in ids:
		var offer: Dictionary = game.hq_offer(id)
		_hq_button(rows, "%s · %s · Liv. %d" % [action, offer["name"], offer["level"]],
			selected.bind(id), false, false, action in ["Scegli", "Trasferisci", "Apri"])
	_add_rows_block(contents, rows, ids.size() > 5 and not _modal_portrait, 220.0)
	_hq_button(contents, "Annulla", _close_surface)
	_refresh_touch_heights()


func _choose_hq_move(from_id: String) -> void:
	var targets := func() -> Array:
		var ids: Array = game.owned_hq_ids()
		return ids.filter(func(id: String) -> bool: return id != from_id) if ids.has(from_id) else []
	_show_hq_picker("Sposta risorse · scegli la destinazione", "Scegli", targets,
		func(to_id: String) -> void: _show_hq_move(from_id, to_id), _show_hq_site.bind(from_id))


func _show_hq_move(from_id: String, to_id: String) -> void:
	var origin: Dictionary = game.hq_offer(from_id)
	var target: Dictionary = game.hq_offer(to_id)
	if not bool(origin.get("owned", false)) or not bool(target.get("owned", false)):
		return
	if not _begin_route("modal", "hq:move:%s:%s" % [from_id, to_id],
			_show_hq_move.bind(from_id, to_id), true, _show_hq_site.bind(from_id)):
		return
	var contents := _hq_modal("Sposta risorse")
	_add_summary_line(contents, "%s → %s" % [origin["name"], target["name"]])
	var cap: Dictionary = target["capacity"]
	var incoming := {}
	var amounts: Dictionary = _route.get("amounts", {})
	_route["amounts"] = amounts
	var preview := _label("", MODAL_SMALL_SIZE)
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var confirm := Button.new()
	var refresh := func() -> void:
		var total := 0
		for key in GameData.HQ_RESOURCE_KEYS:
			incoming[key] = int(target["resources"][key]) + int(amounts[key])
			total += int(amounts[key])
		preview.text = "Destinazione: %s\nSquadre: origine %d → %d · destinazione %d → %d" % [
			_hq_used_line(incoming, cap), origin["teams"],
			mini(int(origin["resources"]["vehicles"]) - int(amounts["vehicles"]),
				int(origin["resources"]["staff"]) - int(amounts["staff"])),
			target["teams"], mini(int(incoming["vehicles"]), int(incoming["staff"]))]
		confirm.disabled = total == 0 or not game.move_hq_resources(from_id, to_id, amounts, true)
	for pair in [["vehicles", "Furgoni"], ["staff", "Operatori"], ["technicians", "Tecnici"], ["machines", "Distributori"]]:
		var key := String(pair[0])
		var limit := int(cap["storage" if key == "machines" else key]) - int(target["resources"][key])
		var available := maxi(0, mini(limit, int(origin["resources"][key])))
		amounts[key] = clampi(int(amounts.get(key, 0)), 0, available)
		var row := HBoxContainer.new()
		contents.add_child(row)
		var label := _label(String(pair[1]), MODAL_BODY_SIZE)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var counter := _label("%d/%d" % [amounts[key], available], MODAL_BODY_SIZE)
		counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counter.custom_minimum_size.x = 40
		var minus := _hq_button(row, "−", Callable(), false, int(amounts[key]) == 0)
		row.add_child(counter)
		var plus := _hq_button(row, "+", Callable(), false, int(amounts[key]) == available)
		for button in [minus, plus]:
			button.custom_minimum_size.x = 44
			button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		minus.accessibility_name = "Sposta meno " + String(pair[1]).to_lower()
		plus.accessibility_name = "Sposta più " + String(pair[1]).to_lower()
		var adjust := func(delta: int) -> void:
			var amount := clampi(int(amounts[key]) + delta, 0, available)
			amounts[key] = amount
			counter.text = "%d/%d" % [amount, available]
			minus.disabled = amount == 0
			plus.disabled = amount == available
			refresh.call()
		minus.pressed.connect(adjust.bind(-1))
		plus.pressed.connect(adjust.bind(1))
	contents.add_child(preview)
	_add_summary_line(contents, "Spostamento gratuito. Nessun congedo.", MODAL_SMALL_SIZE)
	confirm.text = "Conferma spostamento"
	_style_top_cta(confirm)
	_wire_action(confirm, func() -> void:
		if game.move_hq_resources(from_id, to_id, amounts):
			_finish_hq_change(to_id)
	)
	contents.add_child(confirm)
	_hq_button(contents, "Annulla", _close_surface)
	refresh.call()
	_refresh_touch_heights()


func _show_delivery_team(site_id: String) -> void:
	var offer: Dictionary = game.hq_offer(site_id)
	if not bool(offer.get("owned", false)):
		return
	if not _begin_route("modal", "hq:team:" + site_id, _show_delivery_team.bind(site_id),
			true, _show_hq_site.bind(site_id)):
		return
	var res: Dictionary = offer["resources"]
	var cap: Dictionary = offer["capacity"]
	var tomorrow := int(game.day) + 1
	var report: Dictionary = game.delivery_capacity(tomorrow)
	var site_plan: Dictionary = report["sites"].get(site_id, {})
	var contents := _new_modal_contents(false)
	contents.add_child(_label("Squadra · %s" % offer["name"], MODAL_TITLE_SIZE))
	# Sintesi compatta fuori da scroll (issue #7/#23): righe unite e
	# separazione ridotta (2) per lasciare posto ai pulsanti tecnici (issue
	# #25) e restare entro i 490 px del modal anche con registro consegne.
	var summary_box := VBoxContainer.new()
	summary_box.add_theme_constant_override("separation", 2)
	contents.add_child(summary_box)
	# La componente tecnici compare SOLO con tecnici in forza (issue #25):
	# a 0 il testo resta compatto; i costi si riferiscono a questo lotto.
	var cost_line := "€%.2f/giorno: sede €%.2f + flotta €%.2f + stipendi €%.2f" % [
		offer["daily_cost"], offer["upkeep"], int(res["vehicles"]) * GameData.VEHICLE_UPKEEP,
		int(res["staff"]) * GameData.STAFF_WAGE]
	if int(res["technicians"]) > 0:
		cost_line += " + tecnici €%.2f" % (int(res["technicians"]) * GameData.TECHNICIAN_WAGE)
	var lines := PackedStringArray([
		"Furgoni %d/%d · Operatori %d/%d · Tecnici %d/%d · Squadre attive %d" % [
			res["vehicles"], cap["vehicles"], res["staff"], cap["staff"],
			res["technicians"], cap["technicians"], offer["teams"]],
		cost_line,
		"Rete · Giorno %d · %d/%d clienti coperti · %d/%d unità richieste" % [tomorrow,
			int(report["requested"]) - report["missed"].size(), report["requested"], report["units"], report["needed"]],
		"Questa sede: %d/%d fermate · %d/%d unità · scorte €%.2f%s" % [
			site_plan.get("stops", []).size(), site_plan.get("max_stops", 0), site_plan.get("units", 0),
			site_plan.get("max_units", 0), site_plan.get("stock_cost", 0.0),
			_transport_suffix(float(site_plan.get("transport_cost", 0.0)))],
	])
	if int(res["technicians"]) > 0:
		# Issue #25: la riparazione automatica è spiegata SOLO con un tecnico
		# in forza: con 0 tecnici la riga è rumore e il modal resta compatto
		# (issue #23) anche quando il registro consegne è lungo.
		lines.append("Ogni tecnico ripara una macchina guasta al giorno (€%.2f a riparazione)." % GameData.REPAIR_COST)
	# Issue #48: motivo esplicito se l'assunzione è bloccata dall'assenza di un
	# furgone libero (non dal limite della sede).
	if int(res["staff"]) < int(cap["staff"]) and int(res["staff"]) >= int(res["vehicles"]):
		lines.append("Per assumere un altro operatore serve prima un furgone.")
	var team_issue: String = game.hq_team_issue(site_id)
	if not team_issue.is_empty():
		lines.append(team_issue)
	if int(report["requested"]) == 0:
		lines.append("Nessun distributore da rifornire.")
	elif int(report["teams"]) == 0:
		if team_issue.is_empty():
			lines.append("Per partire servono almeno un furgone e un operatore.")
	elif game.cash < float(report["cost"]):
		lines.append("Cassa insufficiente per scorte e trasporti previsti.")
	if not report["missed"].is_empty() and int(report["teams"]) > 0:
		if int(res["vehicles"]) < int(res["staff"]):
			lines.append("Il limite sono i furgoni.")
		elif int(res["staff"]) < int(res["vehicles"]):
			lines.append("Il limite sono gli operatori.")
		else:
			lines.append("La squadra è al limite di carico o fermate.")
		if int(offer["teams"]) >= int(cap["vehicles"]) and int(offer["level"]) < int(offer["max_level"]):
			lines.append("Potenzia questa sede per aggiungere una squadra.")
	for customer in report["missed"].slice(0, 1):
		lines.append("%s · %d unità non coperte" % [customer["name"], customer["units"]])
	if report["missed"].size() > 1:
		lines.append("Altri clienti non coperti: %d." % (report["missed"].size() - 1))
	for line in lines:
		var row := _label(line, 13)
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		summary_box.add_child(row)
	# Coppie di azioni per risorsa; una griglia lascia spazio al consuntivo
	# anche quando l'anteprima di rete ha più clienti scoperti.
	var actions := GridContainer.new()
	actions.columns = 2 if not _modal_portrait else 1
	actions.add_theme_constant_override("v_separation", 2)
	actions.add_theme_constant_override("h_separation", 6)
	contents.add_child(actions)
	for choice in [
		["buy_van", "Compra furgone · €%.2f" % GameData.VEHICLE_PRICE],
		["sell_van", "Vendi furgone · +€%.2f" % GameData.VEHICLE_RESALE],
		["hire", "Assumi operatore · €%.2f" % GameData.STAFF_HIRE_COST],
		["dismiss", "Congeda operatore"],
		# Issue #25: tecnici per le riparazioni automatiche (stesso pattern
		# degli operatori: preview per lo stato dei pulsanti, limite del lotto).
		["hire_tech", "Assumi tecnico · €%.2f" % GameData.TECHNICIAN_HIRE_COST],
		["dismiss_tech", "Congeda tecnico"],
	]:
		var button := Button.new()
		button.text = choice[1]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.disabled = not game.manage_hq(site_id, choice[0], true)
		_wire_action(button, _manage_delivery_team.bind(String(choice[0]), site_id))
		_style_secondary(button)
		actions.add_child(button)
	var actual: Dictionary = game.last_delivery_report
	if not actual.is_empty():
		var report_rows := VBoxContainer.new()
		report_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		report_rows.add_theme_constant_override("separation", 3)
		_section(report_rows, "ULTIME CONSEGNE · GIORNO %d" % actual["day"])
		var actual_site: Dictionary = actual["sites"].get(site_id, {})
		_add_summary_line(report_rows, "Questa sede: %d fermate · Scorte addebitate: €%.2f%s" % [
			actual_site.get("stops", []).size(), actual_site.get("stock_cost", 0.0),
			_transport_suffix(float(actual_site.get("transport_cost", 0.0)))], 13)
		for stop in actual["stops"]:
			if String(stop.get("site_id", "")) == site_id:
				_add_summary_line(report_rows, "%s · Consegnate %d unità" % [stop["name"], stop["units"]], 13)
		for missed in actual["missed"]:
			var reason := _label("%s · Mancano %d unità: %s" % [
				missed["name"], missed["units"], missed["reason"]], 13)
			reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			reason.modulate = COL_ALERT
			report_rows.add_child(reason)
		# Registro tipico (1 cliente) senza scroll; scroll solo se molto lungo.
		_add_rows_block(contents, report_rows, report_rows.get_child_count() > 4 and not _modal_portrait, 85.0)
	var back := Button.new()
	back.text = _close_caption("Torna alla sede")
	_wire_action(back, _close_surface)
	_style_secondary(back)
	contents.add_child(back)
	_refresh_touch_heights()


func _manage_delivery_team(action: String, site_id: String) -> void:
	if game.manage_hq(site_id, action):
		_refresh_route()


func _show_machine_warehouse(site_id: String) -> void:
	var offer: Dictionary = game.hq_offer(site_id)
	if not bool(offer.get("owned", false)):
		return
	if not _begin_route("modal", "hq:warehouse:" + site_id, _show_machine_warehouse.bind(site_id),
			true, _show_hq_site.bind(site_id)):
		return
	var stock := int(offer["resources"]["machines"])
	var contents := _new_modal_contents(false)
	contents.add_child(_label("Magazzino distributori", MODAL_TITLE_SIZE))
	var status := _label("%s · %d/%d distributori pronti · installa da qui o da uno slot libero sulla mappa." % [
		offer["name"], stock, stock + int(game.warehouse_space(site_id))], MODAL_BODY_SIZE)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(status)
	var buy := Button.new()
	buy.text = "Compra distributore · €%.2f" % GameData.MACHINE_COST
	buy.disabled = not game.manage_warehouse(site_id, "buy", true)
	_wire_action(buy, _manage_machine_warehouse.bind("buy", site_id))
	contents.add_child(buy)
	var sell := Button.new()
	sell.text = "Vendi dal magazzino · +€%.2f" % GameData.MACHINE_WAREHOUSE_RESALE
	sell.disabled = not game.manage_warehouse(site_id, "sell", true)
	_wire_action(sell, _manage_machine_warehouse.bind("sell", site_id))
	contents.add_child(sell)
	# Elenco slot liberi diretto nel modal nei casi tipici (0-2 locazioni);
	# scroll di sicurezza solo se l'elenco è davvero lungo (issue #7).
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	for loc in game.locations:
		var wid: String = String(loc["id"])
		if not bool(loc["unlocked"]) or bool(loc["concessione"]["scaduta"]):
			continue
		# Issue #12: uno slot è libero finché k < max_machines, non solo
		# quando la locazione è completamente vuota.
		if game.machine_count(wid) >= game.location_max_machines(wid):
			continue
		var place := Button.new()
		place.text = "Installa: %s" % loc["name"]
		place.disabled = stock == 0
		_wire_action(place, _install_warehouse_machine.bind(String(loc["id"]), site_id))
		rows.add_child(place)
	if rows.get_child_count() == 0:
		var empty := _label("Nessuna concessione attiva con uno slot libero.", 13)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(empty)
	_add_rows_block(contents, rows, rows.get_child_count() > 4 and not _modal_portrait, 110.0)
	var back := Button.new()
	back.text = _close_caption("Torna alla sede")
	_wire_action(back, _close_surface)
	contents.add_child(back)
	_refresh_touch_heights()


func _manage_machine_warehouse(action: String, site_id: String) -> void:
	if game.manage_warehouse(site_id, action):
		_refresh_route()


func _install_warehouse_machine(loc_id: String, site_id: String) -> void:
	if bool(game.hq_offer(site_id).get("owned", false)) and game.buy_machine(loc_id, site_id):
		_refresh_route()


func _show_network() -> void:
	if not _begin_route("modal", "network", _show_network):
		return
	# Un ingresso nuovo parte dalla Panoramica; ritorni e refresh ripristinano.
	_network_tab = int(_route.get("tab", 0))
	_machines_by_client = bool(_route.get("by_client", false))
	if not _route_rendering:
		_commerciale_feedback_locale = ""
		_commerciale_feedback_ok = false
		_commerciale_conferma_licenziamento = false
	_render_network()


# Ricostruisce la vista Rete sul tab attivo (usata all'apertura e al cambio
# scheda). Riusa _new_modal_contents(), che svuota e ricrea il contenuto del
# modal lasciandolo visibile e riapplica i target
# touch come gli altri builder.
func _render_network() -> void:
	var contents := _new_modal_contents()
	var title := "La tua rete · ultimi 7 giorni"
	if _network_tab == 3:
		title = "La tua rete · Distributori"
	elif _network_tab == 4:
		title = "La tua rete · Contabilità"
	elif _network_tab == 5:
		title = "Domanda della città"
	contents.add_child(_label(title, MODAL_TITLE_SIZE))
	_build_network_tabs(contents)
	match _network_tab:
		1:
			_build_network_concessions(contents)
		2:
			_build_network_hq(contents)
		3:
			_build_network_machines(contents)
		4:
			_build_network_accounting(contents)
		5:
			_build_network_demand(contents)
		_:
			_build_network_overview(contents)
	if not _modal_portrait:
		var close := Button.new()
		close.text = _close_caption()
		_wire_action(close, _close_surface)
		_style_secondary(close)
		contents.add_child(close)
	_refresh_touch_heights()


# Due file da tre pulsanti, senza abbreviare le schede.
func _build_network_tabs(contents: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	contents.add_child(row)
	for i in range(NETWORK_TABS.size()):
		if i == 3:
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			contents.add_child(row)
		var btn := Button.new()
		btn.text = String(NETWORK_TABS[i])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.tooltip_text = "Scheda %s" % NETWORK_TABS[i]
		btn.set_meta("network_tab", i)
		if i == _network_tab:
			_style_network_tab_active(btn)
		else:
			_style_secondary(btn)
			btn.add_theme_font_size_override("font_size", MODAL_BODY_SIZE)
		for state in ["normal", "hover", "pressed", "focus"]:
			if btn.has_theme_stylebox_override(state):
				var box := btn.get_theme_stylebox(state)
				box.set_content_margin(SIDE_LEFT, 8)
				box.set_content_margin(SIDE_RIGHT, 8)
		_wire_action(btn, _on_network_tab_pressed.bind(i))
		row.add_child(btn)


# Scheda attiva evidenziata: bordo e testo nel giallo d'accento, sfondo tenue.
func _style_network_tab_active(btn: Button) -> void:
	Design.style_button(btn, "selected", 14, 6, MODAL_BODY_SIZE)


func _on_network_tab_pressed(tab: int) -> void:
	if not _network_open or _network_tab == tab:
		return
	_route["tab"] = clampi(tab, 0, NETWORK_TABS.size() - 1)
	_refresh_route()


# Urgenza: guasti, scadute (prima i rinnovi più prossimi), scadenze
# imminenti, vuote, scorte basse, non coperte, attive, magazzino.
# A parità (o in modalità cliente): nome, poi slot; il magazzino resta in fondo.
func _build_network_machines(contents: VBoxContainer) -> void:
	# Issue #47: rinnovi sempre visibili in cima, fuori dallo scroll delle righe.
	_build_network_renewals(contents, false)
	var order := Button.new()
	order.text = "Ordine: per cliente" if _machines_by_client else "Ordine: per urgenza"
	order.tooltip_text = "Cambia ordine. Per cliente: nome e slot; per urgenza: guasti, scadenze, scorte e copertura. Magazzino in fondo."
	order.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_style_secondary(order)
	order.add_theme_font_size_override("font_size", MODAL_BODY_SIZE)
	order.set_meta("nav_key", "network_order")
	_wire_action(order, func() -> void:
		_route["by_client"] = not _machines_by_client
		_refresh_route()
	)
	contents.add_child(order)

	var entries: Array[Dictionary] = []
	for loc in game.locations:
		if not bool(loc["unlocked"]):
			continue
		var lid := String(loc["id"])
		var count: int = game.machine_count(lid)
		var net := float(game.location_finances(lid)["net"])
		var demands: Dictionary = game.location_product_demands(lid)
		for slot in range(maxi(count, 1)):
			var machine: Dictionary = game.machine_at(lid, slot)
			entries.append(_network_machine_entry(loc, slot, count, machine, demands, net))
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not _machines_by_client:
			if a["rank"] != b["rank"]:
				return a["rank"] < b["rank"]
			if a["priority"] != b["priority"]:
				return a["priority"] < b["priority"]
		var by_name := String(a["client"]).naturalnocasecmp_to(String(b["client"]))
		return by_name < 0 if by_name != 0 else a["slot"] < b["slot"]
	)
	for id in game.owned_hq_ids():
		var offer: Dictionary = game.hq_offer(id)
		var stock := int(offer["resources"]["machines"])
		if stock == 0:
			continue
		entries.append({
			"lid": "", "slot": -1, "site_id": id, "name": "Magazzino distributori",
			"detail": "%s · Distributori disponibili: %d" % [offer["name"], stock],
			"chips": [["In magazzino (%d)" % stock, COL_DIM]],
			"tip": "Apri la gestione della sede.",
		})

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	for entry in entries:
		_add_network_machine_row(rows, entry)
	if entries.is_empty():
		rows.add_child(_label("Nessun distributore o concessione da gestire.", MODAL_BODY_SIZE))
	# In portrait basta lo scroll esterno; su desktop serve solo per reti lunghe.
	_add_rows_block(contents, rows, not _modal_portrait and entries.size() > 6, 200.0)


func _network_machine_entry(loc: Dictionary, slot: int, count: int, machine: Dictionary, demands: Dictionary, net: float) -> Dictionary:
	var concession: Dictionary = loc["concessione"]
	var left := int(concession["scade_al"]) - int(game.day)
	var expired := bool(concession["scaduta"])
	var stock := int(machine.get("stock", 0))
	var chips: Array = []
	var rank := 6
	var priority := 0
	if machine.is_empty():
		chips.append(["Non coperto", COL_ALERT])
		rank = 5
	else:
		match CityMapScript.machine_led_frame(machine):
			2:
				chips.append(["Guasto", COL_WARN])
				rank = 0
			1:
				chips.append(["Vuoto" if stock == 0 else "Scorte basse", COL_ALERT])
				rank = 3 if stock == 0 else 4
				priority = stock
			_:
				if not expired and left > CONCESSION_WARNING_DAYS:
					chips.append(["Attivo", COL_OK])
	var lid := String(loc["id"])
	var tip := "Margine della locazione negli ultimi 7 giorni. " + DEMAND_TOOLTIP
	if expired:
		chips.push_front(["Concessione scaduta", COL_WARN])
		if rank != 0:
			rank = 1
		priority = left
		tip = "Rinnova entro il giorno %d · Costo €%.2f" % [
			int(concession["scade_al"]) + GameData.GRACE_DAYS, game.renew_cost(lid)]
	elif left <= CONCESSION_WARNING_DAYS:
		chips.push_front(["Scade tra %d gg" % maxi(left, 0), COL_ALERT])
		if rank != 0:
			rank = 2
		priority = left

	var name_text := String(loc["name"])
	var detail := "Nessun distributore · Marg. 7 gg %+.2f €" % net
	if not machine.is_empty():
		var demand: Dictionary = demands.get(String(machine["product_id"]), {})
		if count > 1:
			name_text += " #%d" % (slot + 1)
		# Percentuale di stato (condizione della macchina) come chip colorato
		# nella prima riga, così resta visibile su schermi stretti senza
		# accorciare il dettaglio (issue #47/#50): verde ≥60%, arancio 30–59%,
		# rosso <30% (stesse soglie dell'overlay Usura).
		var cond_pct := clampi(int(float(machine.get("condition", 100.0))), 0, 100)
		var cond_col := COL_OK
		if cond_pct < 30:
			cond_col = COL_ALERT
		elif cond_pct < 60:
			cond_col = COL_WARN
		chips.append(["Stato %d%%" % cond_pct, cond_col])
		detail = "%s %d/%d · Marg. 7 gg %+.2f € · Dom. ~%d/gg · €%.2f" % [
			demand.get("name", "Prodotto"), stock, GameData.MACHINE_CAPACITY,
			net, int(demand.get("sales", 0)), float(machine["price"])]
		tip += " · Stato (condizione) %d%%: sotto il %d%% cresce il rischio di guasto." % [
			cond_pct, int(GameData.BREAKDOWN_SAFE_CONDITION)]
	return {"lid": lid, "slot": slot, "client": loc["name"], "name": name_text,
		"detail": detail, "chips": chips, "rank": rank, "priority": priority, "tip": tip}


func _add_network_machine_row(parent: VBoxContainer, entry: Dictionary) -> void:
	var btn := Button.new()
	_style_secondary(btn)
	btn.set_meta("desktop_min_height", 42.0)
	btn.custom_minimum_size.y = 42.0
	btn.set_meta("machine_loc", entry["lid"])
	btn.set_meta("machine_slot", entry["slot"])
	btn.set_meta("machine_site", entry.get("site_id", ""))
	_wire_action(btn, _open_network_machine.bind(String(entry["lid"]), int(entry["slot"]), String(entry.get("site_id", ""))), true)
	parent.add_child(btn)

	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(lines)
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.offset_left = 8
	lines.offset_right = -8
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.add_theme_constant_override("separation", 0)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 4)
	lines.add_child(top)
	var name_line := _label(entry["name"], MODAL_BODY_SIZE)
	name_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_line)
	var status := PackedStringArray()
	for chip in entry["chips"]:
		status.append(String(chip[0]))
		var color: Color = chip[1]
		var box := Design.box(Design.SURFACE.lerp(color, 0.13), Design.SURFACE.lerp(color, 0.36),
			6, 4, 1)
		var label := _label(chip[0], MODAL_SMALL_SIZE)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_color", color)
		label.add_theme_stylebox_override("normal", box)
		top.add_child(label)

	var detail := _label(entry["detail"], MODAL_SMALL_SIZE)
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail.modulate = COL_DIM
	lines.add_child(detail)
	btn.tooltip_text = "%s · %s\n%s\n%s" % [entry["name"], " · ".join(status),
		entry["detail"], entry["tip"]]
	btn.accessibility_name = "%s · %s · %s" % [entry["name"], " · ".join(status), entry["detail"]]


func _open_network_machine(lid: String, slot: int, site_id := "") -> void:
	if game.is_bankrupt():
		return
	if lid.is_empty():
		_show_hq_site(site_id)
		return
	var loc: Dictionary = game._location(lid)
	if loc.is_empty() or not bool(loc["unlocked"]):
		return
	if bool(loc["concessione"]["scaduta"]):
		_on_district_clicked(lid)
	else:
		_on_machine_clicked(lid, slot)


func _build_network_accounting(contents: VBoxContainer) -> void:
	var weekly: Dictionary = game.weekly_balance()
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 3)
	contents.add_child(block)
	_gazette_heading(block, "Bilancio ultimi 7 giorni")
	_add_summary_line(block, "Entrate €%.2f · Costi fissi €%.2f · Costi variabili €%.2f" % [
		weekly["revenue"], weekly["fixed"], weekly["variable"]], MODAL_SMALL_SIZE)
	if float(weekly["logistics"]) > 0.0:
		_add_summary_line(block, "Costi variabili: di cui Trasporti €%.2f" % weekly["logistics"], MODAL_SMALL_SIZE)
	_add_net_line(block, "Netto settimanale", float(weekly["net"]))
	var chart := WeeklyChart.new()
	chart.name = "WeeklyBalanceChart"
	chart.days = weekly["days"]
	chart.custom_minimum_size.y = 100
	block.add_child(chart)
	var summary: Dictionary = game.accounting_summary()
	var totals := VBoxContainer.new()
	totals.add_theme_constant_override("separation", 3)
	_add_accounting_totals(totals, summary)
	_add_summary_line(totals, "Cassa attuale: €%.2f" % summary["cash"])
	_add_summary_line(totals, "Picco di cassa: €%.2f" % summary["peak_cash"])
	_add_summary_line(totals, "Media giornaliera · Entrate €%.2f · Uscite €%.2f" % [
		summary["avg_income"], summary["avg_expenses"]])
	_add_rows_block(contents, totals, not _modal_portrait, 100.0)


# Rettangoli per un grafico divergente: lo zero rimane al centro e la
# scala è comune a entrate e perdite, compresa la settimana tutta a zero.
static func weekly_bar_rects(values: Array, plot: Rect2) -> Array[Rect2]:
	var result: Array[Rect2] = []
	if values.is_empty():
		return result
	var peak := 0.0
	for value in values:
		peak = maxf(peak, absf(float(value)))
	var col := plot.size.x / values.size()
	var baseline := plot.get_center().y
	for i in values.size():
		var value := float(values[i])
		var h := 0.0 if peak == 0.0 else absf(value) / peak * plot.size.y * 0.5
		result.append(Rect2(plot.position.x + col * (i + 0.19), baseline - h if value > 0 else baseline,
			col * 0.62, h))
	return result


class WeeklyChart extends Control:
	var days: Array = []
	var _bars: Array[Rect2] = []
	var _values: Array[float] = []
	var _dates := PackedStringArray()
	var _amounts := PackedStringArray()
	var _plot := Rect2()
	var _face := Design.box(Design.INK, Design.EDGE, 8, 0, 0)
	static var _up: StyleBoxTexture
	static var _down: StyleBoxTexture

	static func _bar_face(tint: Color) -> StyleBoxTexture:
		var im := Image.create_empty(10, 32, false, Image.FORMAT_RGBA8)
		for y in range(im.get_height()):
			var shade := tint.lightened(0.33).lerp(tint.darkened(0.24), float(y) / 31.0)
			for x in range(im.get_width()):
				var dx := maxf(2.5 - x, x - 6.5)
				var dy := maxf(2.5 - y, y - 28.5)
				var alpha := 1.0 - smoothstep(2.0, 3.2, Vector2(maxf(dx, 0), maxf(dy, 0)).length())
				im.set_pixel(x, y, Color(shade, alpha))
		var face := StyleBoxTexture.new()
		face.texture = ImageTexture.create_from_image(im)
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			face.set_texture_margin(side, 3)
		return face

	func _ready() -> void:
		if _up == null:
			_up = _bar_face(COL_OK)
			_down = _bar_face(COL_WARN)
		for row in days:
			# Il netto del core include anche i trasporti, una volta sola.
			_values.append(float(row["net"]))
			_dates.append("G %d" % int(row["day"]) if int(row["day"]) > 0 else "-")
		tooltip_text = "Netto giornaliero dopo i costi fissi e variabili."
		resized.connect(_cache_plot)
		_cache_plot()
		if DisplayServer.get_name() != "headless" and not OS.has_environment("VT_REDUCE_MOTION"):
			MainApp._fade_in(self)

	func _cache_plot() -> void:
		_plot = Rect2(7, 7, maxf(size.x - 14, 0), maxf(size.y - 42, 0))
		_bars = MainApp.weekly_bar_rects(_values, _plot)
		_amounts.clear()
		var font := get_theme_default_font()
		var col := _plot.size.x / maxf(_values.size(), 1)
		for value in _values:
			var amount := "%+.2f" % value
			if font.get_string_size(amount, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > col - 2.0:
				amount = "%+.0f" % value
			_amounts.append(amount)
		queue_redraw()

	func _get_tooltip(at_position: Vector2) -> String:
		if days.is_empty() or _plot.size.x <= 0.0:
			return tooltip_text
		var index := clampi(floori((at_position.x - _plot.position.x) * days.size() / _plot.size.x),
			0, days.size() - 1)
		var row: Dictionary = days[index]
		if int(row["day"]) <= 0:
			return "Nessun movimento."
		var line := "Giorno %d · Netto %+.2f €" % [row["day"], row["net"]]
		if float(row.get("logistics", 0.0)) > 0.0:
			line += "\nTrasporti inclusi nei costi variabili: €%.2f" % row["logistics"]
		return line

	func _draw() -> void:
		var font := get_theme_default_font()
		draw_style_box(_face, Rect2(Vector2.ZERO, size))
		for i in range(5):
			var y := _plot.position.y + _plot.size.y * float(i) / 4.0
			draw_line(Vector2(_plot.position.x, y), Vector2(_plot.end.x, y),
				Design.EDGE.lightened(0.24) if i == 2 else Design.EDGE.darkened(0.32))
		if _bars.is_empty():
			return
		var col := _plot.size.x / _bars.size()
		for i in _bars.size():
			var bar := _bars[i]
			var positive := _values[i] >= 0.0
			var tint := COL_OK if positive else COL_WARN
			if bar.size.y >= 6.0:
				draw_style_box(_up if positive else _down, bar)
			elif bar.has_area():
				draw_rect(bar, tint)
			var x := _plot.position.x + i * col
			draw_string(font, Vector2(x, size.y - 19), _dates[i], HORIZONTAL_ALIGNMENT_CENTER, col, 12, COL_DIM)
			draw_string(font, Vector2(x, size.y - 5), _amounts[i], HORIZONTAL_ALIGNMENT_CENTER, col, 12, tint)


func _build_network_demand(contents: VBoxContainer) -> void:
	var board: Dictionary = game.city_demand_board()
	var products := VBoxContainer.new()
	products.add_theme_constant_override("separation", 2)
	contents.add_child(products)
	_add_summary_line(products, "Potenziale %d · Coperto %d · Scoperto %d · %d lotti non analizzati" % [
		board["potential"], board["covered"], board["uncovered"], board["hidden_count"]], MODAL_SMALL_SIZE)
	for id in board["products"]:
		var product: Dictionary = board["products"][id]
		var row := HBoxContainer.new()
		products.add_child(row)
		row.set_meta("demand_product", id)
		var bar := Control.new()
		bar.custom_minimum_size = Vector2(56, 8)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.draw.connect(_draw_demand_bar.bind(bar, int(product["potential"]), int(product["covered"])))
		row.add_child(bar)
		var text := "%s · potenziale %d · coperto %d · scoperto %d" % [
			product["name"], product["potential"], product["covered"], product["uncovered"]]
		if int(product["hidden_locations"]) > 0:
			text += " (%d lotti non analizzati)" % product["hidden_locations"]
		var label := _label(text, MODAL_SMALL_SIZE)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
	_gazette_heading(contents, "Domanda per luogo")
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 3)
	for lid in board["locations"]:
		var lot: Dictionary = board["locations"][lid]
		var data := "Potenziale %d · Coperto %d · Scoperto %d" % [
			lot["total_potential"], lot["covered"], lot["uncovered"]] if lot["known"] else "Domanda: ? · non analizzata"
		var link := _add_row_link(rows, "%s · %s\n%s" % [lot["name"], lot["tipo"].capitalize(), data],
			_open_demand_location.bind(String(lid), bool(lot["unlocked"])))
		link.set_meta("demand_location", lid)
	_add_rows_block(contents, rows, not _modal_portrait, 100.0)


func _draw_demand_bar(bar: Control, potential: int, covered: int) -> void:
	bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color8(20, 25, 33))
	if potential <= 0:
		return
	var filled := roundf(bar.size.x * clampf(float(covered) / potential, 0.0, 1.0))
	bar.draw_rect(Rect2(Vector2.ZERO, bar.size), CityMapScript.DATA_ALERT)
	if filled > 0.0:
		bar.draw_rect(Rect2(0, 0, filled, bar.size.y), COL_OK)


func _open_demand_location(lid: String, unlocked: bool) -> void:
	if unlocked:
		_open_network_machine(lid, 0)
	else:
		_on_district_clicked(lid)


# Stessi importi, dettaglio e colori nel bilancio corrente e a fine partita.
func _add_accounting_totals(contents: VBoxContainer, summary: Dictionary, final_report := false) -> void:
	var totals := VBoxContainer.new()
	totals.add_theme_constant_override("separation", 3)
	contents.add_child(totals)
	var income_caption := "Incassi totali" if final_report else "Entrate totali"
	var expense_caption := "Spese totali" if final_report else "Uscite totali"
	_add_summary_line(totals, "%s: €%.2f" % [income_caption, summary["income_total"]])
	_add_accounting_detail(totals, summary, [["revenue", "Vendite"], ["resale", "Rivendite/rimborsi"]])
	_add_summary_line(totals, "%s: €%.2f" % [expense_caption, summary["expenses_total"]])
	_add_accounting_detail(totals, summary, [
		["stock_cost", "Scorte"], ["rent", "Canoni"], ["maintenance", "Riparazioni/manutenzione"],
		["logistics", "Trasporti"],
		["hq_cost", "Sede, flotta e stipendi (tecnici inclusi)"], ["market_survey", "Indagini di mercato"],
		["other_expenses", "Imprevisti"], ["investments", "Investimenti una tantum"],
	])
	_add_accounting_detail(totals, summary["invest_detail"], [
		["invest_machine", "Distributori"], ["invest_hq", "Sede"], ["invest_vehicles", "Furgoni"],
		["invest_staff", "Operatori"], ["invest_techs", "Tecnici"], ["invest_contracts", "Patti/offerte/rinnovi"],
	], "Di cui: ")
	var result := float(summary["result"])
	var label := _add_summary_line(totals, "Risultato dell'impresa: %+.2f €" % result)
	label.modulate = COL_ALERT if result < 0.0 else COL_OK


func _add_accounting_detail(parent: VBoxContainer, values: Dictionary, categories: Array, prefix := "") -> void:
	var parts := PackedStringArray()
	for category in categories:
		var amount := float(values[category[0]])
		if not is_zero_approx(amount):
			parts.append("%s €%.2f" % [category[1], amount])
	if not parts.is_empty():
		var label := _add_summary_line(parent, prefix + " · ".join(parts), MODAL_SMALL_SIZE)
		label.modulate = COL_DIM


func _add_summary_line(parent: VBoxContainer, text: String, font_size := MODAL_BODY_SIZE) -> Label:
	var label := _label(text, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


# Aggregati degli ultimi 7 giorni per la Panoramica (issue #43): stesse fonti
# della vista (location_finances + hq_cost_7d), così i numeri coincidono con le
# righe delle Concessioni e della Sede. Concessione attiva = sbloccata e non
# scaduta (stessa definizione di stall_indicator).
func _network_totals() -> Dictionary:
	var total_machines := 0
	var active := 0
	var revenue := 0.0
	var expenses := 0.0
	for loc in game.locations:
		var lid := String(loc["id"])
		# Conteggio totale della flotta (issue #12): somma degli slot occupati
		# su tutte le locazioni, non delle sole macchine «principali».
		total_machines += game.machine_count(lid)
		if not bool(loc["unlocked"]):
			continue
		if not bool(loc["concessione"]["scaduta"]):
			active += 1
		var finances: Dictionary = game.location_finances(lid)
		revenue += float(finances["revenue"])
		expenses += float(finances["stock_cost"]) + float(finances["rent"]) \
				+ float(finances["maintenance"])
	return {
		"machines": total_machines,
		"active": active,
		"revenue": revenue,
		"expenses": expenses,
		"margin": revenue - expenses,
		"upkeep": float(game.hq_cost_7d()),
	}


func _build_network_overview(contents: VBoxContainer) -> void:
	# Descrizione breve (issue #7) con linguaggio esplicito (issue #43).
	var description := _label("Margine = incassi − spese (scorte, canoni, riparazioni); la sede è a parte.", MODAL_BODY_SIZE)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(description)
	# Avvisi in cima alla Panoramica: concessioni scadute (con «Rinnova…»
	# raggiungibile) e stallo.
	_build_network_alerts(contents)
	var totals: Dictionary = _network_totals()
	var kpi := VBoxContainer.new()
	kpi.add_theme_constant_override("separation", 2)
	contents.add_child(kpi)
	# Numeri chiave in evidenza (14 px, sotto il titolo 16 e sopra il corpo 13).
	kpi.add_child(_label("Distributori totali: %d" % int(totals["machines"]), 14))
	kpi.add_child(_label("Concessioni attive: %d" % int(totals["active"]), 14))
	kpi.add_child(_label("Incassi (7 gg): €%.2f" % float(totals["revenue"]), 14))
	kpi.add_child(_label("Spese (7 gg): €%.2f" % float(totals["expenses"]), 14))
	var margin := float(totals["margin"])
	var margin_label := _label("Margine = incassi − spese: %+.2f €" % margin, 14)
	margin_label.modulate = COL_ALERT if margin < 0.0 else COL_OK
	kpi.add_child(margin_label)
	var upkeep := float(totals["upkeep"])
	if game.has_hq() or upkeep > 0.0:
		var upkeep_label := _label("Sedi, flotta e stipendi (7 gg): €%.2f" % upkeep, 14)
		upkeep_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		kpi.add_child(upkeep_label)


# Blocco rinnovi (issue #47): ogni concessione scaduta con il pulsante
# «Rinnova…» resta SEMPRE in cima alla scheda, fuori dagli elenchi con scroll
# (prima in Concessioni, con molte locazioni, il pulsante finiva in fondo allo
# scroll e non si vedeva più). Stesso flusso del lotto rosso sulla mappa; il
# testo «Rinnova…» è distinto dal «Rinnova (€...)» del modal di rinnovo.
func _build_network_renewals(contents: VBoxContainer, with_hint := true) -> void:
	var expired_locs: Array = []
	for loc in game.locations:
		if bool(loc["unlocked"]) and bool(loc["concessione"]["scaduta"]):
			expired_locs.append(loc)
	if expired_locs.is_empty():
		return
	if with_hint:
		var expired_hint := _label("Concessioni scadute: premi «Rinnova…» sulla riga o tocca il suo lotto sulla mappa.", MODAL_BODY_SIZE)
		expired_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		expired_hint.modulate = COL_ALERT
		contents.add_child(expired_hint)
	for loc in expired_locs:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var expired_name := _label("Scaduta: %s" % String(loc["name"]), MODAL_BODY_SIZE)
		expired_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		expired_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		expired_name.modulate = COL_ALERT
		row.add_child(expired_name)
		var renew_btn := Button.new()
		renew_btn.text = "Rinnova…"
		renew_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		var lid: String = String(loc["id"])
		renew_btn.set_meta("nav_key", "renew:" + lid)
		_wire_action(renew_btn, _on_district_clicked.bind(lid), true)
		# Stile d'accento (giallo, testo scuro): sul modal scuro lo stile
		# secondario sembrava nero e poco visibile (issue #47). Qui il colore
		# pieno rende il rinnovo riconoscibile anche tra molte righe.
		_style_top_cta(renew_btn)
		renew_btn.add_theme_stylebox_override("normal", Design.box(Design.ACCENT,
			Design.ACCENT.darkened(0.28), Design.RADIUS, 14, 6, 2, true))
		row.add_child(renew_btn)
		contents.add_child(row)


# Avvisi comuni (Panoramica): rinnovi in cima e avviso stallo.
func _build_network_alerts(contents: VBoxContainer) -> void:
	_build_network_renewals(contents)
	var stall: Dictionary = game.stall_indicator()
	if stall["stuck"]:
		var warning := _label("Nelle concessioni attive nessun distributore può vendere: servono almeno %.2f € per ripartire." % stall["needed"], MODAL_BODY_SIZE)
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warning.modulate = COL_ALERT
		contents.add_child(warning)


# Scheda Concessioni: una riga per locazione con margine 7 gg colorato
# (verde = positivo, rosso/avviso = negativo), dettaglio delle voci non nulle
# (issue #7), avvisi (_network_alerts) e «Rinnova…» per le scadute.
func _build_network_concessions(contents: VBoxContainer) -> void:
	var intro := _label("Margine per concessione: incassi − scorte − canoni − riparazioni (7 gg).", MODAL_BODY_SIZE)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(intro)
	# Issue #47: le scadute hanno il blocco «Rinnova…» in cima, fuori dallo
	# scroll, e compaiono per prime anche nell'elenco (evidenza).
	_build_network_renewals(contents)
	# Commerciale: blocco compatto dopo i rinnovi (che restano sempre in cima).
	_build_network_commerciale(contents)
	# Righe direttamente nel modal nei casi tipici (0-2 concessioni attive);
	# scroll di sicurezza solo con molte locazioni sbloccate (issue #7).
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	var unlocked_count := 0
	var has_locations := false
	for scadute_prima in [true, false]:
		for loc in game.locations:
			if not bool(loc["unlocked"]):
				continue
			if bool(loc["concessione"]["scaduta"]) != scadute_prima:
				continue
			has_locations = true
			unlocked_count += 1
			var finances: Dictionary = game.location_finances(loc["id"])
			var net := float(finances["net"])
			var margin_line := _label("%s · Margine %+.2f €" % [loc["name"], net], MODAL_BODY_SIZE)
			margin_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			margin_line.modulate = COL_ALERT if net < 0.0 else COL_OK
			rows.add_child(margin_line)
			# Dettaglio compatto: solo le voci non nulle (issue #7).
			var parts := PackedStringArray()
			if not is_zero_approx(float(finances["revenue"])):
				parts.append("Incassi €%.2f" % float(finances["revenue"]))
			if not is_zero_approx(float(finances["stock_cost"])):
				parts.append("Scorte €%.2f" % float(finances["stock_cost"]))
			if not is_zero_approx(float(finances["rent"])):
				parts.append("Canoni €%.2f" % float(finances["rent"]))
			if not is_zero_approx(float(finances["maintenance"])):
				parts.append("Riparazioni €%.2f" % float(finances["maintenance"]))
			var breakdown_text := " · ".join(parts) if not parts.is_empty() else "Nessun movimento nel periodo."
			var breakdown := _label(breakdown_text, MODAL_SMALL_SIZE)
			breakdown.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rows.add_child(breakdown)
			var alerts := _network_alerts(loc)
			if not alerts.is_empty():
				var alert := _label(alerts, MODAL_SMALL_SIZE)
				alert.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				alert.modulate = COL_ALERT
				rows.add_child(alert)
	if not has_locations:
		rows.add_child(_label("Nessuna concessione attiva o da rinnovare.", MODAL_BODY_SIZE))
	_add_rows_block(contents, rows, unlocked_count > 3, 190.0)


# --- Commerciale (Rete → Concessioni) ---------------------------------------
# Sezione compatta nella scheda Concessioni, dopo i rinnovi (sempre in cima):
# riepilogo dello stato (bloccato / pronto / assunto / incarico / report) e
# azioni. Il confronto tra le due opportunità vive nella route dedicata
# «commercial_report», aperta dal CTA «Apri confronto»: così la sezione non
# allunga il modal e non spinge concessioni o rinnovi fuori posto.
func _commerciale_chip(parent: Control, text: String, color: Color) -> Label:
	var chip := _label(text, MODAL_SMALL_SIZE)
	chip.theme_type_variation = &"VendingHeading"
	chip.add_theme_color_override("font_color", color)
	var fill := Color(color.r, color.g, color.b, 0.12)
	var edge := Color(color.r, color.g, color.b, 0.55)
	chip.add_theme_stylebox_override("normal", Design.box(fill, edge, 6, 6, 1))
	parent.add_child(chip)
	return chip


func _commerciale_heading_label() -> Label:
	var title := _label("Commerciale", MODAL_BODY_SIZE)
	title.theme_type_variation = &"VendingHeading"
	title.add_theme_color_override("font_color", Design.ACCENT)
	title.add_theme_stylebox_override("normal", Design.box(Design.RAISED, Design.EDGE, 6, 6, 2))
	return title


func _commerciale_spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


func _commerciale_requisiti_linea(requirements: Dictionary) -> String:
	return "Sedi operative %d · Distributori attivi %d/%d · Concessioni attive %d/%d" % [
		int(requirements.get("operational_hq_count", 0)),
		int(requirements.get("active_machines", 0)), int(requirements.get("machines_required", 0)),
		int(requirements.get("active_concessions", 0)), int(requirements.get("concessions_required", 0))]


# Traduce eventuali identificatori tecnici presenti nelle ipotesi (anche di
# report salvati con versioni precedenti del core) in italiano leggibile.
func _commerciale_testo_italiano(text: String) -> String:
	var out := text
	out = out.replace("stock_unit_cost", "costo unitario delle scorte")
	out = out.replace("entry_cost", "costo d'ingresso")
	out = out.replace("canone_base", "canone base")
	out = out.replace("daily_rent", "canone giornaliero")
	out = out.replace("transport_cost", "costo di trasporto")
	out = out.replace("unit_margin", "margine unitario")
	out = out.replace("break_even_units", "unità di pareggio")
	out = out.replace("daily_fixed", "costi fissi giornalieri")
	return out


func _commerciale_ipotesi_testo(assumptions: Dictionary) -> String:
	if assumptions.is_empty():
		return ""
	var day := int(assumptions.get("day", 0))
	var short_basis := {
		"prezzo di listino del prodotto, macchina nuova, senza sconti":
			"prezzo di listino, macchina nuova, senza sconti",
		"costo di acquisto delle scorte, inclusi gli eventi previsti per il giorno del rapporto":
			"costo unitario delle scorte con gli eventi del giorno",
		"stock_unit_cost del prodotto con gli eventi pianificati del giorno":
			"costo unitario delle scorte con gli eventi del giorno",
		"un viaggio di rifornimento al giorno lungo la rete stradale dalla sede scelta":
			"un rifornimento al giorno dalla sede",
	}
	var parts: Array[String] = []
	for key in ["price_basis", "stock_cost_basis", "transport_basis"]:
		var value := _commerciale_testo_italiano(String(assumptions.get(key, "")))
		if short_basis.has(value):
			value = String(short_basis[value])
		if not value.is_empty():
			parts.append(value)
	var head := "Ipotesi"
	if day > 0:
		head += " (giorno %d)" % day
	if parts.is_empty():
		return head
	return head + ": " + " · ".join(parts)


# Motivo dell'alternativa in una riga (senza la coda tra parentesi già
# spiegata dalla riga «Cassa» delle schede).
func _commerciale_motivo_alternativa(report: Dictionary) -> String:
	var raw := _commerciale_testo_italiano(String(report.get("alternative_reason", "")))
	if raw.is_empty():
		return ""
	raw = raw.replace(" (contratto + macchina)", "")
	return "Alternativa · " + raw


# Nota cassa del core con il qualifier esplicito «al momento del rapporto»;
# la seconda occorrenza di «cassa attuale» diventa più breve.
func _commerciale_nota_cassa(text: String) -> String:
	var out := _commerciale_testo_italiano(text)
	var marker := "cassa attuale"
	var first := out.find(marker)
	if first >= 0:
		out = out.substr(0, first) + "cassa al momento del rapporto" \
			+ out.substr(first + marker.length())
	out = out.replace(marker, "cassa")
	return out


# Un report completato resta utile finché almeno un lotto è disponibile:
# assegnarne uno non deve nascondere l'altra opportunità.
func _commerciale_report_valido(status: Dictionary) -> bool:
	if not bool(status.get("report_ready", false)):
		return false
	var raw_report: Variant = status.get("report", {})
	if not (raw_report is Dictionary) or (raw_report as Dictionary).is_empty():
		return false
	var report: Dictionary = raw_report
	if not bool(report.get("completed", false)):
		return false
	var raw_candidates: Variant = report.get("candidates", [])
	if not (raw_candidates is Array) or (raw_candidates as Array).is_empty():
		return false
	var has_available_lot := false
	for entry in raw_candidates:
		if not (entry is Dictionary):
			return false
		var loc_id := String((entry as Dictionary).get("id", ""))
		if loc_id.is_empty():
			return false
		var loc: Dictionary = game._location(loc_id)
		if loc.is_empty():
			return false
		has_available_lot = has_available_lot or not bool(loc.get("unlocked", false))
	return has_available_lot


func _commerciale_riepilogo_report(parent: VBoxContainer, report: Dictionary, previous: bool) -> void:
	var resolved := int(report.get("resolved_day", 0))
	var site := String(report.get("site_name", ""))
	var count := 0
	var raw_candidates: Variant = report.get("candidates", [])
	if raw_candidates is Array:
		count = (raw_candidates as Array).size()
	var text := "Report precedente" if previous else "Report pronto"
	if resolved > 0:
		text += " · giorno %d" % resolved
	if not site.is_empty():
		text += " · " + site
	if count > 0:
		text += " · %d opportunità" % count
	var row := PanelContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.set_meta("commercial_report_row", true)
	row.add_theme_stylebox_override("panel", Design.box(Design.RAISED, Design.EDGE, 8, 8, 4))
	parent.add_child(row)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	row.add_child(line)
	var caption := _label(text, MODAL_SMALL_SIZE)
	caption.theme_type_variation = &"VendingHeading"
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.add_theme_color_override("font_color", Design.ACCENT if not previous else Design.FOCUS)
	line.add_child(caption)
	var open := Button.new()
	open.text = "Apri confronto"
	open.size_flags_horizontal = Control.SIZE_SHRINK_END
	open.set_meta("nav_key", "commercial_report_open")
	open.set_meta("commercial_report_cta", true)
	open.tooltip_text = "Apri il confronto tra le due opportunità: margine, vendite, costi, cassa e ipotesi."
	open.accessibility_name = "Apri confronto: " + text
	open.set_meta("desktop_min_height", 30.0)
	_style_top_cta(open)
	_wire_action(open, _show_commerciale_report, true)
	line.add_child(open)


func _commerciale_annullamento(parent: VBoxContainer, report: Dictionary) -> void:
	var day := int(report.get("resolved_day", report.get("day", 0)))
	var reason := String(report.get("reason", ""))
	var text := "Incarico annullato"
	if day > 0:
		text += " · giorno %d" % day
	if not reason.is_empty():
		text += ": " + reason
	_add_summary_line(parent, text, MODAL_SMALL_SIZE).modulate = COL_ALERT


func _commerciale_conferma_riga(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.set_meta("commercial_fire_confirm_row", true)
	parent.add_child(row)
	var ask := _label("Licenziare? L'incarico in corso sarà annullato.", MODAL_SMALL_SIZE)
	ask.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ask.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ask.modulate = COL_ALERT
	row.add_child(ask)
	var yes := Button.new()
	yes.text = "Conferma"
	yes.size_flags_horizontal = Control.SIZE_SHRINK_END
	yes.set_meta("nav_key", "commercial_fire_confirm")
	yes.tooltip_text = "Conferma licenziamento: l'incarico in corso sarà annullato, lo stipendio sospeso e lo sblocco conservato."
	yes.accessibility_name = "Conferma licenziamento"
	_style_top_cta(yes)
	_wire_action(yes, _commerciale_conferma_licenziamento_azione)
	row.add_child(yes)
	var no := Button.new()
	no.text = "Annulla"
	no.size_flags_horizontal = Control.SIZE_SHRINK_END
	no.set_meta("nav_key", "commercial_fire_cancel")
	no.tooltip_text = "Annulla il licenziamento e mantieni l'incarico in corso."
	no.accessibility_name = "Annulla licenziamento"
	_style_secondary(no)
	_wire_action(no, func() -> void:
		_commerciale_conferma_licenziamento = false
		_refresh_route()
	)
	row.add_child(no)


func _build_network_commerciale(contents: VBoxContainer) -> void:
	var status: Dictionary = game.commerciale_status()
	var hired := bool(status.get("hired", false))
	var unlocked := bool(status.get("unlocked", false))
	var eligible := bool(status.get("eligible", false))
	var can_hire := bool(status.get("can_hire", false))
	var salary := float(status.get("salary", 0.0))
	var fee := float(status.get("fee", 0.0))
	var daily_salary := float(status.get("daily_salary", 0.0))
	var requirements: Dictionary = status.get("requirements", {}) \
		if status.get("requirements") is Dictionary else {}
	var assignment: Dictionary = status.get("active_assignment", {}) \
		if status.get("active_assignment") is Dictionary else {}
	var report: Dictionary = status.get("report", {}) if status.get("report") is Dictionary else {}
	var report_ready := not report.is_empty() and bool(status.get("report_ready", false))
	var report_completed := report_ready and bool(report.get("completed", false))
	var report_valido := _commerciale_report_valido(status)
	var report_annullato := report_ready and not bool(report.get("completed", false))
	if assignment.is_empty():
		_commerciale_conferma_licenziamento = false
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 4)
	block.set_meta("commercial_block", true)
	contents.add_child(block)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	block.add_child(head)
	head.add_child(_commerciale_heading_label())

	if not hired:
		var ready := unlocked or eligible
		var chip_text := "Pronto" if ready and can_hire else ("Non disponibile" if ready else "Bloccato")
		_commerciale_chip(head, chip_text, Design.ACCENT if ready and can_hire else Design.DIM)
		var cost_text := ""
		if salary > 0.0:
			cost_text = "€%.2f/giorno · ingresso €%.2f" % [salary, fee]
		if not cost_text.is_empty():
			var cost_label := _label(cost_text, MODAL_SMALL_SIZE)
			cost_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cost_label.modulate = COL_DIM
			cost_label.tooltip_text = "Costo del commerciale: €%.2f/giorno, nessun costo di ingresso." % salary
			head.add_child(cost_label)
		if not _commerciale_feedback_locale.is_empty():
			var feedback := _add_summary_line(block, _commerciale_feedback_locale, MODAL_SMALL_SIZE)
			feedback.modulate = COL_OK if _commerciale_feedback_ok else COL_ALERT
		if report_annullato:
			_commerciale_annullamento(block, report)
		_add_summary_line(block, COMMERCIALE_REQUISITI, MODAL_SMALL_SIZE).modulate = COL_DIM
		_add_summary_line(block, _commerciale_requisiti_linea(requirements), MODAL_SMALL_SIZE).modulate = COL_DIM
		var hire := Button.new()
		hire.text = "Assumi commerciale" + (" · €%.2f/giorno" % salary if salary > 0.0 else "")
		hire.disabled = not can_hire
		hire.set_meta("nav_key", "commercial_hire")
		hire.tooltip_text = "Assumi il commerciale. " + COMMERCIALE_REQUISITI + " Nessun costo di ingresso."
		hire.accessibility_name = "Assumi commerciale, €%.2f al giorno" % salary
		_style_top_cta(hire)
		_wire_action(hire, func() -> void:
			_commerciale_azione(game.assumi_commerciale(), "Assunzione non riuscita: controlla i requisiti.")
		)
		block.add_child(hire)
		if report_valido:
			_commerciale_riepilogo_report(block, report, false)
		return

	var chip_text := "Incarico" if not assignment.is_empty() else "Assunto"
	_commerciale_chip(head, chip_text, Design.FOCUS if not assignment.is_empty() else COL_OK)
	if daily_salary > 0.0:
		var sal_label := _label("€%.2f/giorno" % daily_salary, MODAL_SMALL_SIZE)
		sal_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sal_label.modulate = COL_DIM
		sal_label.tooltip_text = "Stipendio giornaliero del commerciale."
		head.add_child(sal_label)
	else:
		head.add_child(_commerciale_spacer())
	var fire := Button.new()
	fire.text = "Licenzia"
	fire.size_flags_horizontal = Control.SIZE_SHRINK_END
	fire.set_meta("nav_key", "commercial_fire")
	fire.tooltip_text = "Licenzia il commerciale: stipendio sospeso, sblocco conservato. Se c'è un incarico in corso viene annullato."
	fire.accessibility_name = "Licenzia il commerciale"
	_style_secondary(fire)
	_wire_action(fire, _commerciale_richiesta_licenziamento)
	head.add_child(fire)

	if not _commerciale_feedback_locale.is_empty():
		var feedback := _add_summary_line(block, _commerciale_feedback_locale, MODAL_SMALL_SIZE)
		feedback.modulate = COL_OK if _commerciale_feedback_ok else COL_ALERT

	if not assignment.is_empty():
		var site_name := String(assignment.get("site_name", assignment.get("site_id", "")))
		var due_day := int(assignment.get("due_day", 0))
		if due_day <= 0:
			due_day = int(assignment.get("day", 0))
		var active_text := "Incarico aziendale unico"
		if not site_name.is_empty():
			active_text += ": " + site_name
		if due_day > 0:
			active_text += " · giorno di consegna %d" % due_day
		var reason := String(assignment.get("reason", ""))
		active_text += " · " + reason if not reason.is_empty() else " · in corso"
		_add_summary_line(block, active_text, MODAL_SMALL_SIZE).modulate = Design.FOCUS
		if _commerciale_conferma_licenziamento:
			_commerciale_conferma_riga(block)
		if report_valido:
			_commerciale_riepilogo_report(block, report, true)
		elif report_completed:
			_add_summary_line(block,
				"Il report precedente non è più valido: una concessione candidata è stata aggiudicata.",
				MODAL_SMALL_SIZE).modulate = COL_DIM
		else:
			_add_summary_line(block, "Il confronto delle offerte sarà disponibile al giorno di consegna.",
				MODAL_SMALL_SIZE).modulate = COL_DIM
		return

	if report_annullato:
		_commerciale_annullamento(block, report)
	var sedi_operative: Array = []
	var raw_sites: Variant = status.get("owned_sites", [])
	if raw_sites is Array:
		for raw_id in raw_sites:
			var sid := String(raw_id)
			var offer: Dictionary = game.hq_offer(sid)
			if not offer.is_empty() and int(offer.get("teams", 0)) > 0:
				sedi_operative.append({"id": sid, "nome": String(offer.get("name", sid))})
	if sedi_operative.is_empty():
		_add_summary_line(block, "Nessuna sede operativa disponibile per l'incarico.",
			MODAL_SMALL_SIZE).modulate = COL_ALERT
	else:
		var site_row := HBoxContainer.new()
		site_row.add_theme_constant_override("separation", 6)
		block.add_child(site_row)
		var site_caption := _label("Sede", MODAL_SMALL_SIZE)
		site_caption.modulate = COL_DIM
		site_row.add_child(site_caption)
		var site_pick := OptionButton.new()
		site_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		site_pick.set_meta("nav_key", "commercial_site")
		site_pick.tooltip_text = "Scegli la sede posseduta operativa per l'incarico aziendale unico."
		site_pick.accessibility_name = "Sede operativa per l'incarico aziendale"
		var selected_idx := 0
		var found_selected := false
		for i in range(sedi_operative.size()):
			var site: Dictionary = sedi_operative[i]
			var sid := String(site["id"])
			site_pick.add_item(String(site["nome"]), i)
			site_pick.set_item_metadata(i, sid)
			if sid == _commerciale_sede_scelta:
				selected_idx = i
				found_selected = true
		if not found_selected:
			_commerciale_sede_scelta = String(site_pick.get_item_metadata(selected_idx))
		site_pick.select(selected_idx)
		site_pick.item_selected.connect(func(index: int) -> void:
			_commerciale_sede_scelta = String(site_pick.get_item_metadata(index))
		)
		site_row.add_child(site_pick)
		var start := Button.new()
		start.text = "Avvia incarico"
		start.size_flags_horizontal = Control.SIZE_SHRINK_END
		start.set_meta("nav_key", "commercial_start")
		start.disabled = _commerciale_sede_scelta.is_empty()
		start.tooltip_text = "Avvia l'incarico aziendale unico dalla sede operativa scelta. Esito il giorno seguente."
		start.accessibility_name = "Avvia incarico aziendale unico"
		if report_valido:
			# Con un confronto pronto il CTA giallo resta «Apri confronto».
			Design.style_button(start, "selected", 14, 6, MODAL_CTA_SIZE)
		else:
			_style_top_cta(start)
		_wire_action(start, _commerciale_avvia_incarico)
		site_row.add_child(start)
	if report_valido:
		_commerciale_riepilogo_report(block, report, false)


# Scheda-confronto di una opportunità: stesso ordine di righe in entrambe le
# schede (margine, vendite/pareggio, costi, cassa, azione) per il confronto.
func _commerciale_scheda(parent: HBoxContainer, candidate: Dictionary, recommended: bool) -> void:
	var loc_id := String(candidate.get("id", ""))
	var loc: Dictionary = game._location(loc_id)
	var name_text := String(candidate.get("name", loc_id))
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.set_meta("commercial_card", loc_id)
	card.set_meta("commercial_recommended", recommended)
	var edge: Color = Design.ACCENT.darkened(0.2) if recommended else Design.EDGE
	var fill: Color = Design.RAISED.lerp(Design.ACCENT, 0.08) if recommended else Design.RAISED
	card.add_theme_stylebox_override("panel", Design.box(fill, edge, Design.RADIUS, 8, 5, 2 if recommended else 0))
	var tip_parts: Array[String] = []
	var distance := int(candidate.get("distance", 0))
	var efficiency := float(candidate.get("efficiency", 0.0))
	if distance >= 0 and efficiency > 0.0:
		tip_parts.append("Distanza %d tile · efficienza %d%%" % [distance, roundi(efficiency * 100.0)])
	var total_cash := float(candidate.get("total_cash_required", 0.0))
	var contract_req := float(candidate.get("contract_cash_required", 0.0))
	var machine_cost := float(candidate.get("machine_cost", 0.0))
	var cash_now := float(candidate.get("cash_available", 0.0))
	if total_cash > 0.005:
		tip_parts.append("Cassa richiesta %.2f €: contratto %.2f € + macchina nuova %.2f €." \
			% [total_cash, contract_req, machine_cost])
		if cash_now > 0.005:
			tip_parts.append("Cassa al momento del rapporto: %.2f €." % cash_now)
	if String(candidate.get("tipo", "")) == "pubblico":
		var min_bid := float(candidate.get("minimum_winning_bid", 0.0))
		if min_bid > 0.005:
			tip_parts.append("Offerta minima per vincere il bando: %.2f €/g." % min_bid)
	if not tip_parts.is_empty():
		card.tooltip_text = " ".join(tip_parts)
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)

	var name_label := _label(name_text, 14)
	name_label.theme_type_variation = &"VendingHeading"
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(name_label)

	var kind := String(candidate.get("tipo", ""))
	var role_text := "Migliore stima" if recommended else "Alternativa"
	if bool(loc.get("unlocked", false)):
		role_text = "Già assegnato"
	var tag := _label("%s · %s" % [role_text, "bando pubblico" if kind == "pubblico" else "accordo privato"],
		MODAL_SMALL_SIZE)
	tag.theme_type_variation = &"VendingHeading"
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.add_theme_color_override("font_color", Design.ACCENT if recommended else Design.FOCUS)
	box.add_child(tag)

	var margin := float(candidate.get("estimated_daily_margin", 0.0))
	var margin_value := _label("%+.2f €/g" % margin, 16)
	margin_value.theme_type_variation = &"VendingMetric"
	margin_value.add_theme_color_override("font_color", COL_OK if margin >= 0.0 else Design.WARN)
	if _modal_portrait:
		var margin_caption := _label("Margine operativo", MODAL_SMALL_SIZE)
		margin_caption.modulate = COL_DIM
		box.add_child(margin_caption)
		box.add_child(margin_value)
	else:
		var margin_row := HBoxContainer.new()
		margin_row.add_theme_constant_override("separation", 4)
		box.add_child(margin_row)
		var margin_caption := _label("Margine operativo", MODAL_SMALL_SIZE)
		margin_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin_caption.modulate = COL_DIM
		margin_row.add_child(margin_caption)
		margin_row.add_child(margin_value)

	var sales := int(candidate.get("estimated_sales", 0))
	var break_raw: Variant = candidate.get("break_even_units", null)
	var sales_text := "Vendite %d/g" % sales
	var sales_color: Color = COL_DIM
	if break_raw != null:
		var break_units := int(break_raw)
		var delta := sales - break_units
		sales_text += " · pareggio %d/g" % break_units
		if delta > 0:
			sales_text += " · sopra +%d" % delta
			sales_color = COL_OK
		elif delta < 0:
			sales_text += " · sotto %d" % delta
			sales_color = COL_ALERT
		else:
			sales_text += " · a pareggio"
			sales_color = COL_DIM
	else:
		sales_text += " · pareggio n/d"
	var sales_label := _label(sales_text, MODAL_SMALL_SIZE)
	sales_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sales_label.add_theme_color_override("font_color", sales_color)
	box.add_child(sales_label)

	var costs_label := _label("Costi %.2f €/g" % float(candidate.get("estimated_daily_cost", 0.0)),
		MODAL_SMALL_SIZE)
	costs_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(costs_label)

	if total_cash > 0.005:
		var cash_text := "Cassa %.2f €" % total_cash
		var cash_color: Color = COL_DIM
		if bool(candidate.get("affordable_total", false)):
			cash_text += " · accessibile"
			cash_color = COL_OK
		elif float(candidate.get("cash_shortfall", 0.0)) > 0.005:
			cash_text += " · mancano %.2f €" % float(candidate.get("cash_shortfall", 0.0))
			cash_color = COL_ALERT
		var cash_label := _label(cash_text, MODAL_SMALL_SIZE)
		cash_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cash_label.add_theme_color_override("font_color", cash_color)
		box.add_child(cash_label)

	if not loc_id.is_empty() and not loc.is_empty():
		var open_btn := Button.new()
		open_btn.text = "Apri lotto"
		open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_btn.set_meta("nav_key", "commercial_lot:" + loc_id)
		open_btn.set_meta("commercial_lot_id", loc_id)
		open_btn.tooltip_text = "Apri il lotto sulla mappa; alla chiusura torni al confronto."
		open_btn.accessibility_name = "Apri il lotto: " + name_text
		open_btn.set_meta("desktop_min_height", 30.0)
		Design.style_button(open_btn, "selected", 12, 6, MODAL_SMALL_SIZE)
		_wire_action(open_btn, _open_commerciale_lot.bind(loc_id), true)
		box.add_child(open_btn)


func _commerciale_azione(ok: bool, message: String) -> void:
	_commerciale_feedback_locale = "" if ok else message
	_commerciale_feedback_ok = false
	_commerciale_conferma_licenziamento = false
	_refresh_route()


func _commerciale_avvia_incarico() -> void:
	if _commerciale_sede_scelta.is_empty():
		_commerciale_feedback_locale = "Seleziona una sede operativa."
		_commerciale_feedback_ok = false
		_refresh_route()
		return
	_commerciale_azione(game.avvia_incarico_commerciale(_commerciale_sede_scelta),
		"Nessun candidato sufficiente per l'incarico: servono almeno 2 concessioni non attive raggiungibili.")


# Licenziamento: conferma solo quando c'è un incarico in corso (verrebbe
# annullato); senza incarico è immediato e reversibile, con feedback.
func _commerciale_richiesta_licenziamento() -> void:
	var status: Dictionary = game.commerciale_status()
	if not bool(status.get("hired", false)):
		return
	_commerciale_feedback_locale = ""
	_commerciale_feedback_ok = false
	var active: Variant = status.get("active_assignment", {})
	if active is Dictionary and not (active as Dictionary).is_empty():
		_commerciale_conferma_licenziamento = true
		_refresh_route()
		return
	if game.licenzia_commerciale():
		_commerciale_feedback_locale = "Commerciale licenziato: stipendio sospeso, sblocco conservato."
		_commerciale_feedback_ok = true
	else:
		_commerciale_feedback_locale = "Licenziamento non riuscito."
		_commerciale_feedback_ok = false
	_refresh_route()


func _commerciale_conferma_licenziamento_azione() -> void:
	_commerciale_conferma_licenziamento = false
	var status: Dictionary = game.commerciale_status()
	var active: Variant = status.get("active_assignment", {})
	var had_active := active is Dictionary and not (active as Dictionary).is_empty()
	if game.licenzia_commerciale():
		if had_active:
			# Il report annullato scritto dal core («commerciale licenziato») è
			# già il feedback dell'annullamento.
			_commerciale_feedback_locale = ""
			_commerciale_feedback_ok = false
		else:
			_commerciale_feedback_locale = "Commerciale licenziato: stipendio sospeso, sblocco conservato."
			_commerciale_feedback_ok = true
	else:
		_commerciale_feedback_locale = "Licenziamento non riuscito."
		_commerciale_feedback_ok = false
	_refresh_route()


func _show_network_concessions() -> void:
	_show_network()
	if _network_open and _network_tab != 1:
		_on_network_tab_pressed(1)


# Route dedicata del confronto: due schede affiancate e confrontabili, ipotesi
# e avvertenza, CTA «Apri lotto» per ciascuna e ritorno a Concessioni.
func _show_commerciale_report() -> void:
	var status: Dictionary = game.commerciale_status()
	if not _commerciale_report_valido(status):
		_commerciale_feedback_locale = "Confronto non più valido: una concessione candidata è già stata aggiudicata."
		_commerciale_feedback_ok = false
		if String(_route.get("key", "")) == "commercial_report":
			_commerciale_chiudi_report.call_deferred()
		elif _route.get("key") == "network":
			_refresh_route()
		return
	if not _begin_route("modal", "commercial_report", _show_commerciale_report, true,
			_show_network_concessions):
		return
	_build_commerciale_report_view(status)


func _commerciale_chiudi_report() -> void:
	if String(_route.get("key", "")) == "commercial_report":
		_close_surface()


func _build_commerciale_report_view(status: Dictionary) -> void:
	var report: Dictionary = status.get("report", {}) if status.get("report") is Dictionary else {}
	var assignment: Dictionary = status.get("active_assignment", {}) \
		if status.get("active_assignment") is Dictionary else {}
	var candidates: Array = report.get("candidates", []) if report.get("candidates") is Array else []
	var recommended_id := String(report.get("recommended_id", ""))
	var previous := not assignment.is_empty()
	var contents := _new_modal_contents(true, true, "Torna a Concessioni")
	contents.add_theme_constant_override("separation", 6)
	contents.add_child(_label("Confronto commerciale", MODAL_TITLE_SIZE))
	# Desktop: corpo in un unico scroll alto (mai un riquadro da ~92 px) così
	# il modal resta 500×490 e il pulsante di ritorno resta sempre visibile.
	# Portrait: lo scroll è già quello esterno della scheda mobile.
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 5)
	if _modal_portrait:
		contents.add_child(body)
	else:
		var scroll := ScrollContainer.new()
		scroll.set_meta("nav_key", "commercial_report_scroll")
		_make_scroll_touch_friendly(scroll)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		contents.add_child(scroll)
		scroll.add_child(body)

	var resolved := int(report.get("resolved_day", 0))
	var site := String(report.get("site_name", ""))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	body.add_child(head)
	_commerciale_chip(head, "Report precedente" if previous else "Report pronto", Design.ACCENT)
	var head_text := "Report incarico"
	if resolved > 0:
		head_text += " · giorno %d" % resolved
	if not site.is_empty():
		head_text += " · " + site
	var head_line := _label(head_text, MODAL_BODY_SIZE)
	head_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(head_line)
	if previous:
		var due := int(assignment.get("due_day", assignment.get("day", 0)))
		var asite := String(assignment.get("site_name", assignment.get("site_id", "")))
		var note := "Nuovo incarico in corso"
		if not asite.is_empty():
			note += ": " + asite
		if due > 0:
			note += " · consegna giorno %d" % due
		_add_summary_line(body, note + ".", MODAL_SMALL_SIZE).modulate = Design.FOCUS

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 8)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.set_meta("commercial_cards", true)
	body.add_child(cards)
	for entry in candidates:
		if entry is Dictionary:
			var cid := String((entry as Dictionary).get("id", ""))
			_commerciale_scheda(cards, entry, cid == recommended_id)

	var alt_reason := _commerciale_motivo_alternativa(report)
	if not alt_reason.is_empty():
		_add_summary_line(body, alt_reason, MODAL_SMALL_SIZE).modulate = COL_DIM

	var rec_note := _commerciale_nota_cassa(String(report.get("recommendation_note", "")))
	if not rec_note.is_empty():
		_add_summary_line(body, rec_note, MODAL_SMALL_SIZE).modulate = COL_DIM

	var assumptions: Dictionary = {}
	if not candidates.is_empty() and candidates[0] is Dictionary:
		var raw_assumptions: Variant = (candidates[0] as Dictionary).get("assumptions", {})
		if raw_assumptions is Dictionary:
			assumptions = raw_assumptions
	var ipotesi := _commerciale_ipotesi_testo(assumptions)
	if not ipotesi.is_empty():
		_add_summary_line(body, ipotesi, MODAL_SMALL_SIZE).modulate = COL_DIM
	var disclaimer := _commerciale_testo_italiano(String(report.get("disclaimer", "")))
	if disclaimer.is_empty():
		disclaimer = COMMERCIALE_STIME_NOTA
	_add_summary_line(body, disclaimer, MODAL_SMALL_SIZE).modulate = COL_DIM

	if not _modal_portrait:
		var back := Button.new()
		back.text = "Torna a Concessioni"
		back.set_meta("nav_key", "commercial_report_back")
		back.tooltip_text = "Torna alla scheda Concessioni della rete."
		back.accessibility_name = "Torna a Concessioni"
		_wire_action(back, _close_surface)
		_style_secondary(back)
		contents.add_child(back)
	_refresh_touch_heights()


func _open_commerciale_lot(loc_id: String) -> void:
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty():
		return
	if not bool(loc["unlocked"]):
		_on_district_clicked(loc_id)
	else:
		_open_network_machine(loc_id, 0)


# Conteggio con singolare/plurale italiano corretto («1 furgone», «2 furgoni»).
static func _it_count(count: int, singular: String, plural: String) -> String:
	return "%d %s" % [count, singular if count == 1 else plural]


# Scheda Sede: sede posseduta, componenti giornaliere (flotta, stipendi,
# tecnici) e totale dei costi fissi degli ultimi 7 giorni.
func _build_network_hq(contents: VBoxContainer) -> void:
	var ids: Array = game.owned_hq_ids()
	_add_summary_line(contents, "Sedi possedute: %d · Totale giornaliero: €%.2f" % [ids.size(), game.hq_daily_cost()])
	_add_summary_line(contents, "Totale 7 gg (sedi, flotta e stipendi): €%.2f" % game.hq_cost_7d())
	_add_summary_line(contents, "Trasporti (7 gg): €%.2f" % game.hq_delivery_cost_7d())
	if ids.is_empty():
		var lots: Array = city_map._layout.get("hq_sites", [])
		_add_summary_line(contents, "Nessun lotto sede in questa mappa storica." if lots.is_empty()
			else "Nessuna sede: cerca sulla mappa i %d lotti con il bordo tratteggiato «Disponibile»." % lots.size())
		return
	var rows := VBoxContainer.new()
	for id: String in ids:
		var hq: Dictionary = game.hq_offer(id)
		var row := HBoxContainer.new()
		rows.add_child(row)
		var label := _label("%s · %s\nSquadre: %d · €%.2f/giorno" % [
			hq["name"], _hq_level(hq["level"]), hq["teams"], hq["daily_cost"]], MODAL_BODY_SIZE)
		var shortage: String = game.hq_team_shortage(id)
		if not shortage.is_empty():
			label.text += " (%s)" % shortage
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		var manage := _hq_button(row, "Gestisci", _show_hq_site.bind(id), false, false, true)
		manage.size_flags_horizontal = Control.SIZE_SHRINK_END
		manage.accessibility_name = "Gestisci " + String(hq["name"])
	_add_rows_block(contents, rows, ids.size() > 4 and not _modal_portrait, 160.0)


func _network_alerts(loc: Dictionary) -> String:
	var alerts := PackedStringArray()
	var concession: Dictionary = loc["concessione"]
	var expires: int = int(concession["scade_al"])
	if concession["scaduta"]:
		alerts.append("Rinnova entro il giorno %d" % (expires + GameData.GRACE_DAYS))
	elif expires - game.day <= CONCESSION_WARNING_DAYS:
		alerts.append("Scade il giorno %d" % expires)
	var lid_a: String = String(loc["id"])
	var k_a: int = game.machine_count(lid_a)
	if k_a == 0:
		alerts.append("Nessun distributore")
	else:
		# Issue #12: gli avvisi coprono tutti gli slot, non solo il primo.
		var broken := 0
		var empty := 0
		var low := 0
		var lowest_stock := GameData.MACHINE_CAPACITY
		for slot_a in range(k_a):
			var ma: Dictionary = game.machine_at(lid_a, slot_a)
			if bool(ma["broken"]):
				broken += 1
			var st_a := int(ma["stock"])
			if st_a == 0:
				empty += 1
			elif st_a <= GameData.MACHINE_CAPACITY / 4.0:
				low += 1
			lowest_stock = mini(lowest_stock, st_a)
		if broken > 0:
			alerts.append("Da riparare" if broken == 1 else "Da riparare (%d)" % broken)
		if empty > 0:
			alerts.append("Scorte esaurite" if empty == 1 else "Scorte esaurite (%d)" % empty)
		elif low > 0:
			alerts.append("Scorte basse (%d)" % lowest_stock)
	return " · ".join(alerts)


func _hide_modal() -> void:
	if modal_panel.visible and not _bankruptcy_open:
		_clear_navigation()


func _clear_modal() -> void:
	var layer := modal_panel.get_parent() as CanvasLayer
	if layer.layer == 5:
		layer.layer = 3
		menu_root.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	modal_backdrop.hide()
	modal_panel.hide()
	_discard_contents(modal_panel)


func _discard_contents(surface: Control) -> void:
	for child in surface.get_children():
		# Il controllo può essere ancora dentro il proprio segnale pressed.
		surface.remove_child(child)
		child.queue_free()


func _active_route_root() -> Control:
	if _route.get("kind") == "panel":
		return panel
	return modal_panel if not _route.is_empty() else null


func _capture_map_focus() -> void:
	if not _route.is_empty() or menu_root.visible:
		return
	var control := get_viewport().gui_get_focus_owner()
	_map_focus = weakref(control) if control != null and _hud_root.is_ancestor_of(control) else null
	_map_focus_key = _focus_key(control) if _map_focus != null else ""


func _restore_map_focus() -> void:
	var control := _map_focus.get_ref() as Control if _map_focus != null else null
	if not _can_focus(control) and not _map_focus_key.is_empty():
		control = _find_action(_hud_root, _map_focus_key)
	_map_focus = null
	_map_focus_key = ""
	_focus_if_possible(control)


func _sync_navigation_input() -> void:
	var blocked := splash_root != null or menu_root.visible or not _route.is_empty()
	_hud_root.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if blocked else Control.FOCUS_BEHAVIOR_INHERITED
	city_map.set_navigation_blocked(blocked)
	if blocked:
		minimap_view._reset_pointer()


func _clear_navigation(restore_focus := true) -> void:
	_route_history.clear()
	_route = {}
	_route_revision += 1
	_backdrop_press = Vector2.INF
	_native_focus = null
	_clear_panel()
	_clear_modal()
	_sync_navigation_input()
	if restore_focus:
		_restore_map_focus()


func _reset_session_navigation() -> void:
	_bankruptcy_open = false
	_bankruptcy_notice = null
	_clear_navigation(false)
	_map_focus = null
	_map_focus_key = ""
	_dismiss_native(restart_confirm)
	_set_menu_settings(false)
	_select_data_overlay(0)
	_commerciale_sede_scelta = ""
	_commerciale_feedback_locale = ""
	_commerciale_feedback_ok = false
	_commerciale_conferma_licenziamento = false


func _follow(action: Callable) -> void:
	var previous := _route_follow
	_route_follow = true
	action.call()
	_route_follow = previous


func _wire_action(button: BaseButton, action: Callable, follow := false) -> void:
	# Non riattivare un controllo staccato da un rebuild sincrono, nascosto
	# dalla navigazione o già disabilitato dal presenter.
	button.pressed.connect(func() -> void:
		if not button.is_visible_in_tree() or button.disabled or _native_dialog() != null:
			return
		if _hud_root.is_ancestor_of(button) and _hud_root.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED:
			return
		if follow:
			_follow(action)
		else:
			action.call())


func _begin_route(kind: String, key: String, render: Callable, backdrop := true,
		fallback := Callable()) -> bool:
	var from_settings := key == "diagnostics" and menu_settings_contents.is_visible_in_tree()
	if key != "bankruptcy" and (_bankruptcy_open or splash_root != null \
			or ((game.is_bankrupt() or menu_root.visible) and not from_settings)):
		return false
	if _route_rendering:
		_route_drawn = true
	else:
		if _route.get("key") == key:
			return false
		if _map_focus == null and _map_focus_key.is_empty():
			_capture_map_focus()
		if _route_follow and not _route.is_empty():
			_route["view"] = _capture_view(_active_route_root())
			_route_history.push_back(_route)
		elif not _route_follow:
			_route_history.clear()
		_route = {"key": key, "kind": kind, "render": render, "backdrop": backdrop, "fallback": fallback}
		_clear_panel()
		_clear_modal()
	_route["portrait"] = is_portrait_vp(get_viewport_rect().size)
	_route_revision += 1
	_backdrop_press = Vector2.INF
	panel.visible = kind == "panel"
	panel_backdrop.visible = panel.visible
	modal_panel.visible = kind == "modal"
	modal_backdrop.visible = modal_panel.visible
	if from_settings:
		# Riusa il modale e il backdrop della navigazione, sopra il menu
		# (layer 4). Mantiene le Impostazioni visibili ma non interattive.
		(modal_panel.get_parent() as CanvasLayer).layer = 5
		menu_root.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_sync_navigation_input()
	if not _route_rendering and kind == "modal":
		_focus_new_modal.call_deferred(_route_revision)
	return true


func _focus_new_modal(revision: int) -> void:
	if revision == _route_revision and modal_panel.visible:
		_restore_view(modal_panel, {})


func _refresh_route() -> void:
	if _route.is_empty() or _native_dialog() != null or _active_option_popup() != null:
		return
	_route["view"] = _capture_view(_active_route_root())
	if not _draw_route():
		_close_surface()


func _draw_route() -> bool:
	_route_rendering = true
	_route_drawn = false
	_route["render"].call()
	_route_rendering = false
	if _route_drawn:
		_restore_view(_active_route_root(), _route.get("view", {}))
	return _route_drawn


func _close_caption(fallback := "Chiudi") -> String:
	if not _route_history.is_empty():
		var key := String(_route_history.back()["key"])
		if key == "network":
			return "Torna a Rete"
		if key == "gazette":
			return "Torna alla Gazzetta"
		if key.begins_with("machine:"):
			return "Torna al distributore"
		if key.begins_with("picker:"):
			return "Torna alla scelta"
	return fallback


func _close_surface() -> void:
	if _route.is_empty() or _bankruptcy_open:
		return
	var fallback: Callable = _route["fallback"]
	var has_parent := not _route_history.is_empty()
	_clear_panel()
	_clear_modal()
	while not _route_history.is_empty():
		_route = _route_history.pop_back()
		if _draw_route():
			return
	_clear_navigation(not fallback.is_valid() or has_parent)
	if not has_parent and fallback.is_valid():
		fallback.call()


func _finish_hq_change(site_id: String) -> void:
	if _bankruptcy_open:
		return
	# Completata la transazione, elimina i picker e le conferme. Conserva
	# solamente l'eventuale lista (Rete/Gazzetta) da cui si era aperta la sede.
	while not _route_history.is_empty() and (
			String(_route_history.back()["key"]).begins_with("hq:") or
			String(_route_history.back()["key"]).begins_with("picker:")):
		_route_history.pop_back()
	var origin := _map_focus
	var origin_key := _map_focus_key
	_route = {}
	_follow(_show_hq_site.bind(site_id))
	_map_focus = origin
	_map_focus_key = origin_key


func _handle_backdrop(backdrop: Control, event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		backdrop.accept_event()
		if event.pressed:
			_backdrop_press = event.position if not event.double_click else Vector2.INF
			return
		var was_tap := not event.is_canceled() and _backdrop_press.distance_to(event.position) <= SCROLL_DEADZONE
		_backdrop_press = Vector2.INF
		if was_tap and bool(_route.get("backdrop", false)) and _native_dialog() == null:
			_close_surface()
	elif event is InputEventMouseMotion and _backdrop_press.distance_to(event.position) > SCROLL_DEADZONE:
		_backdrop_press = Vector2.INF
	elif event is InputEventScreenTouch:
		# Il mouse emulato è già passato da qui. Il suo tocco nativo
		# gemello non può chiudere la scheda appena ripristinata.
		backdrop.accept_event()


func _can_focus(control: Control) -> bool:
	return is_instance_valid(control) and control.is_visible_in_tree() \
		and control.focus_mode != Control.FOCUS_NONE and not (control is BaseButton and control.disabled)


func _focus_if_possible(control: Control) -> void:
	if _can_focus(control):
		control.grab_focus()


func _focus_controls(surface: Control) -> Array[Control]:
	var result: Array[Control] = []
	if surface == null:
		return result
	for node in surface.find_children("*", "Control", true, false):
		var control := node as Control
		if _can_focus(control) and control.focus_mode == Control.FOCUS_ALL:
			result.append(control)
	return result


func _focus_key(control: Control) -> String:
	if control.has_meta("nav_key"):
		return String(control.get_meta("nav_key"))
	if control.has_meta("machine_loc"):
		return "machine:%s:%s:%s" % [control.get_meta("machine_loc"), control.get_meta("machine_slot"), control.get_meta("machine_site", "")]
	if control.has_meta("pending_kind"):
		return "pending:%s:%s" % [control.get_meta("pending_kind"), control.get_meta("pending_loc")]
	if control is Button:
		return control.accessibility_name if not control.accessibility_name.is_empty() else control.text
	return String(control.name)


func _find_action(surface: Control, key: String) -> Control:
	for control in _focus_controls(surface):
		if _focus_key(control) == key:
			return control
	return null


func _capture_view(surface: Control) -> Dictionary:
	var owner := get_viewport().gui_get_focus_owner()
	var focus := _focus_key(owner) if owner != null and surface.is_ancestor_of(owner) else ""
	var scrolls := {}
	for scroll in surface.find_children("*", "ScrollContainer", true, false):
		scrolls[String(scroll.get_meta("nav_key", "list"))] = scroll.scroll_vertical
	return {"focus": focus, "scrolls": scrolls}


func _restore_view(surface: Control, view: Dictionary) -> void:
	var previous := _find_action(surface, String(view.get("focus", "")))
	if previous == null and not bool(_route.get("backdrop", true)):
		previous = _find_action(surface, "Annulla")
	if previous == null:
		var available := _focus_controls(surface)
		if not available.is_empty():
			previous = available[0]
	if previous != null:
		previous.grab_focus()
	_restore_scroll.call_deferred(_route_revision, surface, view.get("scrolls", {}))


func _restore_scroll(revision: int, surface: Control, positions: Dictionary) -> void:
	if revision != _route_revision or not surface.visible:
		return
	for scroll in surface.find_children("*", "ScrollContainer", true, false):
		var key := String(scroll.get_meta("nav_key", "list"))
		if positions.has(key):
			scroll.scroll_vertical = int(positions[key])


func _register_native(dialog: ConfirmationDialog) -> void:
	dialog.transient = true
	dialog.exclusive = true
	dialog.dialog_close_on_escape = false
	dialog.canceled.connect(_clear_native_pending.bind(dialog))
	dialog.window_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel") and not event.is_echo():
			dialog.set_input_as_handled()
			_navigate_back())
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			_native_closed.call_deferred(dialog))


func _native_dialog() -> ConfirmationDialog:
	for dialog in [restart_confirm, product_confirm, machine_remove_confirm]:
		if is_instance_valid(dialog) and dialog.visible:
			return dialog
	return null


func _active_option_popup() -> PopupMenu:
	if panel.visible:
		for option in panel.find_children("*", "OptionButton", true, false):
			if option.get_popup().visible:
				return option.get_popup()
	return null


func _register_choice_popup(option: OptionButton) -> void:
	option.get_popup().popup_hide.connect(func() -> void:
		if _active_option_popup() == null and _native_dialog() == null and _native_dirty and panel.visible:
			_native_dirty = false
			_refresh_panel_after_popup.call_deferred(_route_revision))


func _refresh_panel_after_popup(revision: int) -> void:
	if revision == _route_revision and panel.visible:
		_refresh_route()


func _show_native(dialog: ConfirmationDialog, opener: Control) -> void:
	_native_focus = weakref(opener) if opener != null else null
	_native_dirty = false
	dialog.popup_centered()
	dialog.get_cancel_button().grab_focus()


func _clear_native_pending(dialog: ConfirmationDialog) -> void:
	if dialog == product_confirm:
		_pending_product_id = ""
		_confirm_loc_id = ""
		_confirm_slot = 0
	elif dialog == machine_remove_confirm:
		_remove_loc_id = ""
		_remove_slot = -1
	if dialog != restart_confirm:
		_native_machine = {}
		_native_stock = 0
		_native_product = ""


func _remember_native_machine(machine: Dictionary) -> void:
	_native_machine = machine
	_native_stock = int(machine["stock"])
	_native_product = String(machine["product_id"])


func _same_native_machine(lid: String, slot: int) -> bool:
	var current: Dictionary = game.machine_at(lid, slot)
	return not current.is_empty() and is_same(current, _native_machine) \
		and int(current["stock"]) == _native_stock and String(current["product_id"]) == _native_product \
		and not bool(game._location(lid)["concessione"]["scaduta"])


func _dismiss_native(dialog: ConfirmationDialog) -> void:
	_clear_native_pending(dialog)
	if dialog.visible:
		dialog.hide()


func _native_closed(dialog: ConfirmationDialog) -> void:
	if dialog.visible or _native_dialog() != null:
		return
	_clear_native_pending(dialog)
	var opener := _native_focus.get_ref() as Control if _native_focus != null else null
	_native_focus = null
	if _can_focus(opener):
		opener.grab_focus()
	if _native_dirty and panel.visible and not _route.is_empty():
		_native_dirty = false
		_refresh_route()


func _input(event: InputEvent) -> void:
	# Un doppio clic non è una seconda azione, anche se il primo ha appena
	# sostituito la superficie o ha scoperto l'HUD sotto il cursore.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_swallow_double_release = event.double_click
		if _swallow_double_release:
			get_viewport().set_input_as_handled()
			if not event.pressed:
				_swallow_double_release = false
			return
	elif event is InputEventScreenTouch:
		if event.pressed and event.double_tap:
			_swallow_double_touch = event.index
		if event.index == _swallow_double_touch:
			get_viewport().set_input_as_handled()
			if not event.pressed:
				_swallow_double_touch = -1
			return
	if not event is InputEventKey or not event.pressed or event.keycode != KEY_TAB:
		return
	if _native_dialog() != null or _active_option_popup() != null:
		return
	var surface := splash_root if splash_root != null else (menu_root if menu_root.visible else _active_route_root())
	if surface == null:
		return
	get_viewport().set_input_as_handled()
	var controls := _focus_controls(surface)
	if controls.is_empty():
		return
	var index := controls.find(get_viewport().gui_get_focus_owner())
	var next := (controls.size() - 1 if event.shift_pressed else 0) if index < 0 \
		else posmod(index + (-1 if event.shift_pressed else 1), controls.size())
	var selected := controls[next]
	selected.grab_focus()
	var ancestor := selected.get_parent()
	while ancestor != null and ancestor != surface:
		if ancestor is ScrollContainer:
			ancestor.ensure_control_visible(selected)
		ancestor = ancestor.get_parent()


func _check_bankruptcy() -> void:
	if not playing or not game.is_bankrupt() or _bankruptcy_open:
		return
	_auto_elapsed = 0.0
	_set_auto_day(false)
	price_save_timer.stop()
	_dismiss_native(restart_confirm)
	menu_root.hide()
	_set_menu_settings(false)
	_clear_navigation(false)
	_select_data_overlay(0)
	_bankruptcy_open = true
	_render_bankruptcy()


func _render_bankruptcy() -> void:
	if not _begin_route("modal", "bankruptcy", _render_bankruptcy, false):
		return
	var contents := _new_modal_contents(false)
	var title := _add_summary_line(contents, "Bancarotta — fine dell'impresa", MODAL_TITLE_SIZE)
	title.modulate = COL_WARN
	var summary: Dictionary = game.accounting_summary()
	var company := VBoxContainer.new()
	company.add_theme_constant_override("separation", 3)
	var snapshot := PanelContainer.new()
	snapshot.add_theme_stylebox_override("panel", Design.box(Design.RAISED, Design.EDGE, 8, 8, 5))
	contents.add_child(snapshot)
	snapshot.add_child(company)
	_add_summary_line(company, "Giorni di attività: %d · Reputazione finale: %d/100" % [
		summary["days"], int(summary["reputation"])])
	_add_summary_line(company, "Concessioni attive: %d · Distributori installati: %d" % [
		summary["active_concessions"], summary["machines"]])
	var hq_name := String(summary["hq_name"])
	var site_caption := "Sedi possedute" if int(summary["hq_count"]) > 1 else "Sede posseduta"
	_add_summary_line(company, "%s: %s" % [site_caption, "nessuna" if hq_name.is_empty() else hq_name])
	_add_accounting_totals(contents, summary, true)
	_add_summary_line(contents, "Cassa finale: €%.2f · Picco di cassa: €%.2f" % [summary["cash"], summary["peak_cash"]])
	_add_summary_line(contents, "Valore residuo stimato: €%.2f" % summary["residual_value"])

	var last_notice := _bankruptcy_notice.text if is_instance_valid(_bankruptcy_notice) else ""
	_bankruptcy_notice = _add_summary_line(contents, last_notice, MODAL_SMALL_SIZE)
	_bankruptcy_notice.modulate = COL_WARN
	_bankruptcy_notice.visible = not last_notice.is_empty()
	var new_game := Button.new()
	new_game.text = "Nuova partita"
	_style_cta(new_game, true)
	_wire_action(new_game, func() -> void:
		seed_input.clear()
		_start_new_game()
	)
	contents.add_child(new_game)
	var menu := Button.new()
	menu.text = "Torna al menu"
	_style_secondary(menu)
	_wire_action(menu, func() -> void:
		_bankruptcy_open = false
		_bankruptcy_notice = null
		playing = false
		_hide_modal()
		_show_menu()
	)
	contents.add_child(menu)
	_refresh_touch_heights()
	new_game.grab_focus()


func _on_back_requested() -> void:
	_navigate_back()


# Una sola gerarchia per ESC, la finestra di dialogo e Indietro Android.
func _navigate_back() -> void:
	if splash_root != null:
		_dismiss_splash()
		return
	if _bankruptcy_open:
		return
	var dialog := _native_dialog()
	if dialog != null:
		_dismiss_native(dialog)
		return
	var popup := _active_option_popup()
	if popup != null:
		popup.hide()
		return
	if _route.get("key") == "diagnostics":
		_close_surface()
	elif menu_root.visible:
		if checkpoint_prompt.visible:
			_close_checkpoint_prompt()
		elif menu_settings_contents.visible:
			_set_menu_settings(false)
		elif playing:
			_resume_game()
		else:
			get_tree().quit()
	elif not _route.is_empty():
		_close_surface()
	elif not _coverage_return.is_empty():
		_return_from_coverage()
	elif not city_map.get_coverage_focus().is_empty():
		_isolate_coverage_site("")
	elif not city_map.data_overlay.is_empty():
		_select_data_overlay(0)
	elif playing:
		_show_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		_navigate_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F11 and event.pressed \
			and not event.is_echo() and _is_fullscreen_desktop():
		get_viewport().set_input_as_handled()
		_sync_native_fullscreen()
		_toggle_fullscreen(not _fullscreen_active)


func _hq_resource_count(key: String) -> int:
	var total := 0
	for id in game.owned_hq_ids():
		total += int(game.hq_offer(id)["resources"][key])
	return total


func _transport_suffix(cost: float) -> String:
	return " · Trasporti €%.2f" % cost if cost > 0.0 else ""


func _add_hq_service_line(parent: VBoxContainer, loc_id: String) -> void:
	var ids: Array = game.owned_hq_ids()
	var info := CityMapScript.service_for_location(game, ids, loc_id)
	var caption := "Nessuna sede acquistata"
	if not info.is_empty():
		caption = "Sede migliore: %s · %d tile · efficienza %d%% · trasporto €%.2f/fermata" % [
			game.hq_offer(info["site_id"])["name"], info["distance"],
			roundi(float(info["efficiency"]) * 100.0), info["transport_cost"]]
	elif not ids.is_empty():
		caption = "Nessun collegamento stradale dalle sedi acquistate."
	_add_summary_line(parent, caption, MODAL_SMALL_SIZE).modulate = COL_DIM


func _add_contract_capacity(vbox: VBoxContainer, loc_id: String) -> void:
	if not game.has_hq():
		return
	var tomorrow := int(game.day) + 1
	var before: Dictionary = game.delivery_capacity(tomorrow)
	var after: Dictionary = game.delivery_capacity(tomorrow, loc_id)
	# Riga compatta (issue #7): resta il dato chiave «da X/Y a Z/W clienti»
	# usato anche dai test dell'interfaccia.
	var coverage := _label("Copertura: da %d/%d a %d/%d clienti." % [
		int(before["requested"]) - before["missed"].size(), before["requested"],
		int(after["requested"]) - after["missed"].size(), after["requested"]], 13)
	coverage.modulate = COL_ALERT if not after["missed"].is_empty() else COL_DIM
	coverage.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(coverage)


func _build_bando_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = loc["id"]
	var durata := int(loc["durata"])
	var rep_min := int(loc["rep_min"])
	var rep_now := int(game.reputation)
	var canone_base := float(loc["canone_base"])

	# Asta a offerta libera (v0.6.0): l'offerta ESATTA del concorrente non
	# viene mostrata — al giocatore solo un range indicativo, coerente con
	# i moltiplicatori RIVAL_MIN/RIVAL_MAX del core; il verdetto (vince o
	# perde) arriva al momento dell'offerta, non prima.
	var range_min := snappedf(canone_base * GameData.RIVAL_MIN, 0.5)
	var range_max := snappedf(canone_base * GameData.RIVAL_MAX, 0.5)

	var bando_title := _label("Bando pubblico — %s" % loc["name"], MODAL_TITLE_SIZE)
	bando_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(bando_title)
	_add_prestige_line(vbox, lid)
	_add_contract_capacity(vbox, lid)

	# Dati del bando uniti in una sola riga compatta (issue #7), con i posti
	# distributore della locazione (issue #12).
	var info := _label("%s · %d gg · Preferiti: %s (+%d%% domanda) · Posti: fino a %d distributori" % [
		_next_traffic_label(loc), durata, _preferred_names(loc),
		int((GameData.PREFERRED_BONUS - 1.0) * 100.0), game.location_max_machines(lid)], 13)
	_explain(info, TRAFFIC_TOOLTIP + " " + DEMAND_TOOLTIP)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info)

	# Avviso di requisito solo quando non è soddisfatto (issue #7).
	if rep_now < rep_min:
		var rep_line := _label("Reputazione insufficiente: serve ≥ %d (attuale %d)" % [rep_min, rep_now], 13)
		rep_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rep_line.modulate = Color(1, 0.5, 0.5)
		vbox.add_child(rep_line)

	var rival_line := _label("Offerta del concorrente: tra €%.2f e €%.2f/giorno" % [range_min, range_max], MODAL_BODY_SIZE)
	rival_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rival_line.modulate = MapData.COL["highlight"]
	vbox.add_child(rival_line)

	# Offerta libera: slider a passi da 0,5 €. Il massimo vale 1,5 volte il
	# limite alto del range (spazio per chi vuole offrire generosamente);
	# il valore iniziale è il centro del range indicativo.
	var slider := HSlider.new()
	slider.min_value = 0.5
	slider.max_value = snappedf(range_max * 1.5, 0.5)
	slider.step = 0.5
	slider.set_meta("nav_key", "bid")
	slider.accessibility_name = "Offerta giornaliera"
	slider.value = float(_route.get("bid", snappedf((range_min + range_max) / 2.0, 0.5)))
	slider.value_changed.connect(func(value: float) -> void: _route["bid"] = value)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(slider)

	# Etichetta live dell'offerta scelta e del totale (aggiornate da value_changed).
	var offer_line := _label("", MODAL_BODY_SIZE)
	vbox.add_child(offer_line)

	# Regola dell'asta, espressa testualmente e senza ambiguità (v0.6.0):
	# si vince offrendo ALMENO quanto il concorrente e si paga la PROPRIA
	# offerta (first-price). Una sola riga secca (issue #7/#23).
	var rule_line := _label("Vinci offrendo almeno il concorrente; paghi la tua offerta.", MODAL_SMALL_SIZE)
	rule_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule_line.modulate = COL_DIM
	vbox.add_child(rule_line)

	var btn := Button.new()
	_wire_action(btn, func() -> void:
		game.submit_bid(lid, slider.value)
		_close_surface()
	)
	vbox.add_child(btn)

	# Aggiornamento in tempo reale di etichetta, totale e CTA (testo +
	# stato). value_changed è emesso anche dalle modifiche programmatiche
	# del valore (Godot 4.x), quindi i test GUI seguono lo stesso percorso
	# del trascinamento reale. _style_cta può essere richiamato più volte:
	# gli override theme vengono sostituiti, non accumulati.
	var refresh := func() -> void:
		var v := slider.value
		offer_line.text = "Offri: €%.2f/giorno · tot. €%.2f per %d gg" % [v, v * float(durata), durata]
		var rep_blocked := rep_now < rep_min
		var cash_blocked: bool = float(game.cash) < v
		btn.disabled = rep_blocked or cash_blocked
		if rep_blocked:
			btn.text = "Requisiti non soddisfatti"
		elif cash_blocked:
			btn.text = "Fondi insufficienti (serve €%.2f)" % v
		else:
			btn.text = "Vinci il bando — offri €%.2f/giorno" % v
		_style_cta(btn, not btn.disabled)
	refresh.call()
	slider.value_changed.connect(func(_v: float) -> void: refresh.call())

	_add_demand_forecast(vbox, loc)

	var close := Button.new()
	close.text = _close_caption()
	_wire_action(close, _close_surface)
	vbox.add_child(close)


func _build_accordo_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = loc["id"]
	var patto := float(loc["patto"])
	var durata := int(loc["durata"])

	var accordo_title := _label("Accordo diretto — %s" % loc["name"], MODAL_TITLE_SIZE)
	accordo_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(accordo_title)
	_add_prestige_line(vbox, lid)
	_add_contract_capacity(vbox, lid)

	# Dati dell'accordo uniti in una sola riga compatta (issue #7), con i posti
	# distributore della locazione (issue #12).
	var info := _label("%s · %d gg · senza canone · Preferiti: %s (+%d%% domanda) · Posti: fino a %d distributori" % [
		_next_traffic_label(loc), durata, _preferred_names(loc),
		int((GameData.PREFERRED_BONUS - 1.0) * 100.0), game.location_max_machines(lid)], 13)
	_explain(info, TRAFFIC_TOOLTIP + " " + DEMAND_TOOLTIP)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info)

	var cost_line := _label("Patto una tantum: €%.2f" % patto, MODAL_BODY_SIZE)
	cost_line.modulate = MapData.COL["highlight"]
	vbox.add_child(cost_line)

	# Azione primaria prima della stima di domanda (ordine uniforme, issue #7).
	var btn := Button.new()
	btn.add_theme_font_size_override("font_size", MODAL_CTA_SIZE)
	btn.disabled = game.cash < patto
	if btn.disabled:
		btn.text = "Fondi insufficienti (serve €%.2f)" % patto
	else:
		btn.text = "Firma accordo (€%.2f)" % patto
	_wire_action(btn, func() -> void:
		game.sign_agreement(lid)
		_close_surface()
	)
	vbox.add_child(btn)

	_add_demand_forecast(vbox, loc)

	var close := Button.new()
	close.text = _close_caption()
	_wire_action(close, _close_surface)
	vbox.add_child(close)


func _build_rinnovo_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = loc["id"]
	var c: Dictionary = loc["concessione"]
	var fee: float = game.renew_cost(lid)
	var deadline: int = int(c["scade_al"]) + GameData.GRACE_DAYS
	var left: int = deadline - game.day

	var rinnovo_title := _label("Concessione scaduta — %s" % loc["name"], MODAL_TITLE_SIZE)
	rinnovo_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(rinnovo_title)
	_add_prestige_line(vbox, lid)

	# Le due righe informative diventano una sola (issue #23): stato sospeso +
	# scadenza + conseguenza, senza testo ridondante.
	var renewal_window := "Rinnova entro il giorno %d incluso (ancora %d gg)." % [deadline, left]
	if left == 0:
		renewal_window = "Oggi è l’ultimo giorno per rinnovare."
	var info := _label("Incassi e canoni sospesi fino al rinnovo: %s Poi perdi locazione e distributore." % renewal_window, MODAL_BODY_SIZE)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.modulate = Color(1, 0.6, 0.5)
	vbox.add_child(info)

	var fee_line := _label("Costo rinnovo: €%.2f · nuova durata: %d giorni" \
			% [fee, int(loc["durata"])], MODAL_BODY_SIZE)
	fee_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fee_line.modulate = MapData.COL["highlight"]
	vbox.add_child(fee_line)

	# Azione primaria su riga propria (v0.7.0, audit P2-5): separazione chiara
	# dalle azioni secondarie, che diventano bottoni REALI con outline tenue
	# (niente giallo: il giallo resta il CTA primario altrove) su riga propria.
	var renew_row := HBoxContainer.new()
	renew_row.add_theme_constant_override("separation", 8)
	var renew := Button.new()
	renew.add_theme_font_size_override("font_size", MODAL_CTA_SIZE)
	renew.text = "Rinnova (€%.2f)" % fee
	renew.disabled = game.cash < fee
	_wire_action(renew, func() -> void:
		game.renew_concession(lid)
		_close_surface()
	)
	renew_row.add_child(renew)
	vbox.add_child(renew_row)

	var actions_row := HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 8)
	var give_up := Button.new()
	give_up.text = "Rinuncia…"
	give_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_secondary(give_up)
	_wire_action(give_up, _show_abandon_confirm.bind(lid), true)
	actions_row.add_child(give_up)

	var close := Button.new()
	close.text = _close_caption()
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_secondary(close)
	_wire_action(close, _close_surface)
	actions_row.add_child(close)
	vbox.add_child(actions_row)


func _show_abandon_confirm(lid: String) -> void:
	var loc: Dictionary = game._location(lid)
	if loc.is_empty() or not bool(loc["concessione"]["scaduta"]):
		return
	if not _begin_route("modal", "abandon:" + lid, _show_abandon_confirm.bind(lid), false):
		return
	var contents := _new_modal_contents(false)
	_add_summary_line(contents, "Rinunciare alla concessione?", MODAL_TITLE_SIZE)
	_add_summary_line(contents, "%s torna disponibile. I distributori installati e le loro scorte andranno persi." % loc["name"])
	_hq_button(contents, "Conferma rinuncia", func() -> void:
		game.abandon_concession(lid)
		if not _route_history.is_empty() and _route_history.back()["key"] == "district:" + lid:
			_route_history.pop_back()
		_close_surface(), true)
	_hq_button(contents, "Annulla", _close_surface)
	_refresh_touch_heights()


func _preferred_names(loc: Dictionary) -> String:
	var names := PackedStringArray()
	for pid in loc["preferiti"]:
		var prod := GameData.product_by_id(String(pid))
		if not prod.is_empty():
			names.append(str(prod["name"]))
	return ", ".join(names)


# Stima di domanda (v0.6.0): per ogni prodotto preferito della locazione,
# una riga con vendite/giorno e ricavi lordi attesi, con macchina nuova e
# prezzo di listino. forecast_for_product è una proposta di sola lettura
# (nessun salvataggio né rebuild del core): sicura da chiamare durante la
# costruzione della UI, sia nel bando che nell'accordo.
func _next_traffic_label(loc: Dictionary) -> String:
	var forecast_day := int(game.day) + 1
	if loc["ritmo"].is_empty():
		return "Transito: %d/giorno" % int(loc["traffic"])
	return "Transito %s: %d" % [GameData.weekday(forecast_day), game.traffic_for_day(loc["id"], forecast_day)]


func _add_demand_forecast(vbox: VBoxContainer, loc: Dictionary) -> void:
	_section(vbox, "Stima prossimo turno")
	if not _show_market_intel(vbox, loc):
		return
	var lid: String = loc["id"]
	for pid in loc["preferiti"]:
		var prod := GameData.product_by_id(String(pid))
		if prod.is_empty():
			continue
		var fc: Dictionary = game.forecast_for_product(lid, String(pid))
		var line := _label("%s: ~%d vendite/giorno · €%.2f" \
				% [String(prod["name"]), int(fc["sales"]), float(fc["revenue"])], 12)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.modulate = COL_DIM
		_explain(line, DEMAND_TOOLTIP + " Incasso stimato = vendite × prezzo di listino.")
		vbox.add_child(line)


func _add_prestige_line(parent: VBoxContainer, lid: String) -> void:
	var prestige: Dictionary = game.location_prestige(lid)
	var label := _add_summary_line(parent, "Prestigio: %d/100 (%s) · traffico %+d%%" % [
		int(prestige["score"]), prestige["label"], prestige["delta_pct"]], MODAL_SMALL_SIZE)
	label.modulate = CityMapScript.prestige_tint(float(prestige["score"]))


# Cancella la nebbia solo dopo un acquisto riuscito; i lotti in concessione
# continuano a usare esattamente il riepilogo domanda del distributore.
func _show_market_intel(parent: VBoxContainer, loc: Dictionary) -> bool:
	if loc["unlocked"]:
		return true
	var lid := String(loc["id"])
	if game.has_market_intel(lid):
		if game.reputation < GameData.MARKET_INTEL_REP_FREE and game.market_intel.has(lid):
			_add_summary_line(parent, "Indagine valida fino al giorno %d" % int(game.market_intel[lid]),
				MODAL_SMALL_SIZE).modulate = COL_DIM
		return true
	_add_summary_line(parent, "Domanda non analizzata", MODAL_SMALL_SIZE).modulate = COL_DIM
	var cost: float = game.market_intel_cost(lid)
	var survey := Button.new()
	survey.text = "Indagine di mercato · €%.2f" % cost
	survey.disabled = game.cash < cost
	survey.tooltip_text = "Fondi insufficienti" if survey.disabled else "Rivela le stime per %d giorni." % GameData.MARKET_INTEL_DAYS
	_style_secondary(survey)
	_wire_action(survey, func() -> void:
		if not game.buy_market_intel(lid):
			return
		if modal_panel.visible and modal_loc_id == lid:
			_refresh_route()
	)
	parent.add_child(survey)
	return false


# --- Refresh ----------------------------------------------------------------

func _on_changed() -> void:
	var identity := Vector2i(int(game.world_version), int(game.seed))
	if identity != _world_identity:
		_world_identity = identity
		_reset_session_navigation()
	_refresh()
	_sync_city_clock(true)
	_check_bankruptcy()
	if _bankruptcy_open or _route.is_empty():
		return
	if panel.visible:
		var dialog := _native_dialog()
		if dialog != null:
			_native_dirty = true
			if (dialog == product_confirm and not _same_native_machine(_confirm_loc_id, _confirm_slot)) \
					or (dialog == machine_remove_confirm and not _same_native_machine(_remove_loc_id, _remove_slot)):
				_dismiss_native(dialog)
		elif _active_option_popup() != null:
			_native_dirty = true
		else:
			_native_dirty = false
			_refresh_route()
	else:
		# La mutazione può anche chiudere/cambiare scheda nello stesso segnale
		# pressed. Una sola ricostruzione della rotta ancora attiva.
		_refresh_modal_changed.call_deferred(_route_revision)


func _refresh_modal_changed(revision: int) -> void:
	if revision == _route_revision and modal_panel.visible and not _bankruptcy_open:
		_refresh_route()


# Statistica della barra in alto: icona vettoriale + etichetta, così il
# simbolo resta visibile su ogni piattaforma anche senza font emoji.
func _add_top_stat(parent: HBoxContainer, frame: int, value_label: Label) -> void:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", Design.box(Design.SURFACE, Design.EDGE, 8, 4, 0))
	parent.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_hud_icon(frame))
	value_label.theme_type_variation = &"VendingMetric"
	if frame == 0:
		var total := VBoxContainer.new()
		total.add_theme_constant_override("separation", 0)
		row.add_child(total)
		total.add_child(value_label)
	else:
		row.add_child(value_label)
	card.add_child(row)


func _hud_icon(frame: int) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = HUD_GLYPHS
	atlas.region = Rect2(frame * HUD_ICON_CELL, 0, HUD_ICON_CELL, HUD_ICON_CELL)
	atlas.filter_clip = true
	var icon := TextureRect.new()
	icon.texture = atlas
	icon.custom_minimum_size = HUD_ICON_SIZE
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _refresh() -> void:
	var cash_now := float(game.cash)
	var cash_changed := _cash_pulse_ready and not is_equal_approx(cash_now, _last_cash_pulse)
	cash_label.text = "€%.2f" % cash_now
	if cash_changed:
		_pulse_cash_label(cash_now > _last_cash_pulse)
	_last_cash_pulse = cash_now
	_cash_pulse_ready = true
	_refresh_pending_badges()
	_refresh_forecast()
	day_label.text = "Giorno %d · %s" % [game.day, GameData.weekday(game.day)]
	rep_label.text = "%d/100" % int(game.reputation)
	# Seme 0 = layout predefinito/legacy (salvataggi v0.4.x senza seme).
	seed_label.text = "Seme: predefinito" if int(game.seed) == 0 else "Seme: %d" % int(game.seed)
	var ids: Array = game.owned_hq_ids()
	map_home.visible = not ids.is_empty()
	map_home.text = "Sedi (%d)" % ids.size() if ids.size() > 1 else "Sede"
	map_home.tooltip_text = "Scegli una sede da inquadrare" if ids.size() > 1 else "Centra la vista sulla tua sede"
	map_home.accessibility_name = map_home.tooltip_text
	if minimap_view != null:
		minimap_view.set_owned_hqs(ids)
		if game.world_version >= 4:
			minimap_view.queue_redraw()
	_refresh_clock_buttons()

	var txt := ""
	for line in game.log_lines:
		txt += line + "\n"
	log_label.text = txt

	guide_label.text = _first_day_hint()
	guide_label.visible = not guide_label.text.is_empty()
	# La banda segue la label: senza testo non resta una striscia vuota.
	guide_band.visible = guide_label.visible
	# Issue #64: il pannello «Rete» segue lo stato (sedi possedute, focus,
	# overlay): game.changed arriva DOPO il refresh di CityMap (si è connesso
	# per primo), quindi lo snapshot di copertura è già aggiornato.
	_refresh_coverage_panel()
	city_map.queue_redraw()


func _refresh_pending_badges() -> void:
	var pending: Array = game.pending_decisions()
	var tip := PackedStringArray(["Avanza di un giorno"])
	for decision in pending.slice(0, 3):
		tip.append(decision["text"])
	next_day.tooltip_text = "\n".join(tip)
	for badge in [next_day_badge, gazette_badge]:
		badge.text = str(pending.size())
		badge.visible = not pending.is_empty()
	var gazette_tip := PackedStringArray(["Gazzetta del giorno"])
	var last_news := "" if game.log_lines.is_empty() else String(game.log_lines[-1])
	if not last_news.is_empty():
		gazette_tip.append(last_news)
	for announcement in _city_events_tomorrow:
		if announcement != last_news:
			gazette_tip.append(announcement)
	btn_gazette.tooltip_text = "\n".join(gazette_tip)


func _refresh_city_events() -> void:
	# Il calendario dipende solo da seme e giorno, non dai minuti dell'Auto.
	var day := int(game.day)
	var seed_value := int(game.seed)
	if day != _city_events_day or seed_value != _city_events_seed:
		_city_events_day = day
		_city_events_seed = seed_value
		var today := _city_events_today()
		_city_events_active = not today.is_empty()
		var headlines := PackedStringArray()
		var details := PackedStringArray(["Oggi in città"])
		for entry: Dictionary in today:
			var title := _city_event_title(entry, true)
			headlines.append("[color=#%s]%s[/color]" % [
				_city_event_tint(entry).to_html(false), title.replace("[", "[lb]")])
			if entry["kind"] == "surprise":
				title = "%s · %s" % [_city_event_caption(entry), title]
			details.append("%s: %s" % [title, entry["description"]])
		city_events_label.text = " · ".join(headlines)
		_city_events_tomorrow.clear()
		for entry: Dictionary in game.upcoming_events():
			_city_events_tomorrow.append("Domani — %s: %s" % [entry["name"], entry["description"]])
		if _city_events_tomorrow.is_empty():
			details.append("Domani: nessun nuovo evento o ciclo.")
		else:
			details.append_array(_city_events_tomorrow)
		city_events_band.tooltip_text = "\n".join(details) if _city_events_active else ""
	city_events_band.visible = _city_events_active and playing and not menu_root.visible


func _refresh_forecast() -> void:
	var forecast: Dictionary = game.forecast_next_day()
	var fines := float(forecast["fines"])
	var tip := "Previsione del prossimo giorno non disponibile."
	if bool(forecast["neutral"]):
		forecast_label.text = "Prev. —"
		forecast_label.modulate = COL_DIM
		if fines > 0.0:
			tip += " Multe stimate: €%.2f." % fines
	else:
		var delta := float(forecast["delta"])
		forecast_label.text = "Prev. %+.2f €" % delta
		forecast_label.modulate = COL_ALERT if delta < 0.0 else COL_OK
		tip = "Prossimo giorno: incassi ~€%.2f - sede €%.2f - canoni €%.2f - consegne €%.2f" % [
			forecast["income"], forecast["hq_cost"], forecast["rent"], forecast["deliveries"]]
		if float(forecast["transport"]) > 0.0:
			tip += " (di cui trasporti €%.2f)" % forecast["transport"]
		tip += " - riparazioni €%.2f" % forecast["repairs"]
		if fines > 0.0:
			tip += " - multe €%.2f" % fines
		tip += " = %+.2f €" % delta
	_explain(cash_label, tip)
	_explain(forecast_label, tip)


func _first_day_hint() -> String:
	if game.day > 1:
		return ""
	var has_concession := false
	var has_machine := false
	for loc in game.locations:
		if not loc["unlocked"]:
			continue
		has_concession = true
		var machine: Variant = loc["machine"]
		if machine != null:
			has_machine = true
			if int(machine["stock"]) > 0:
				return "4/4 · Premi «Avanza giorno» per le prime vendite, oppure «Auto» per far scorrere la città."
	if has_machine:
		return "3/4 · Clicca sul distributore, scegli il prodotto e premi «Compra scorte» per riempirlo."
	if has_concession:
		return "2/4 · Clicca su un quartiere sbloccato per installare un distributore dal magazzino (acquistalo nella Sede)."
	return "1/4 · Per iniziare, scegli il bando della Stazione o l’accordo diretto con la Palestra."


# --- Audio (v0.5.0): pool, trigger a diff e impostazioni ---------------------
# Il core non viene toccato: ogni trigger è un diff sullo stato rilevato
# attorno all'azione del giocatore (advance_day, rifornimento), quindi la
# simulazione resta identica e i test headless possono ispezionare i
# contatori per evento (_suoni_contatore).

func _build_audio() -> void:
	# Pool di AudioStreamPlayer: due per tipo di evento (sovrapposizioni),
	# ognuno con lo stream precaricato; il volume viene applicato da
	# _applica_volumi() subito dopo il caricamento delle impostazioni.
	for tipo in SUONI:
		var players: Array[AudioStreamPlayer] = []
		for i in range(SUONI_PER_TIPO):
			var p := AudioStreamPlayer.new()
			p.stream = SUONI[tipo]
			add_child(p)
			players.append(p)
		_suoni_players[tipo] = players
		_suoni_cursor[tipo] = 0
	# Musica di sottofondo (#52): playlist con rotazione a fine brano.
	_player_musica = AudioStreamPlayer.new()
	_musica_indice = 0
	_musica_in_pausa = false
	_player_musica.stream = MUSICHE[_musica_indice]
	_player_musica.finished.connect(_on_musica_finita)
	add_child(_player_musica)
	_player_musica.play()


# A fine brano passa al successivo della playlist (in ciclo continuo).
func _on_musica_finita() -> void:
	if _player_musica == null or MUSICHE.is_empty():
		return
	_musica_indice = (_musica_indice + 1) % MUSICHE.size()
	_player_musica.stream = MUSICHE[_musica_indice]
	if not _musica_in_pausa and _musica_attiva:
		_player_musica.play()


# Pausa/riprendi la musica quando l'app perde/riprende il focus: non
# consuma audio in background e mantiene il punto di ascolto.
func _pausa_musica(pausa: bool) -> void:
	if _player_musica == null:
		return
	if pausa:
		if _player_musica.playing and not _player_musica.stream_paused:
			_player_musica.stream_paused = true
			_musica_in_pausa = true
	elif _musica_in_pausa:
		_musica_in_pausa = false
		if _player_musica.stream != null:
			_player_musica.stream_paused = false
			if _musica_attiva and not _player_musica.playing:
				_player_musica.play()


# Attiva/disattiva la musica dall'interruttore delle impostazioni (#57):
# spenta ferma il player (niente audio in background), accesa riprende se
# l'app ha il focus.
func _applica_stato_musica() -> void:
	if _player_musica == null:
		return
	if not _musica_attiva:
		if _player_musica.playing:
			_player_musica.stop()
		_player_musica.stream_paused = false
		_musica_in_pausa = false
	else:
		if _player_musica.stream == null:
			_player_musica.stream = MUSICHE[_musica_indice]
		if not _player_musica.playing and not _musica_in_pausa:
			_player_musica.play()
	_applica_volumi()


# Interruttori del menu (#57): aggiornano subito lo stato audio e salvano.
func _on_musica_toggle(enabled: bool) -> void:
	_musica_attiva = enabled
	_applica_stato_musica()
	_save_impostazioni()


func _on_suoni_toggle(enabled: bool) -> void:
	_suoni_attivi = enabled
	_applica_volumi()
	_save_impostazioni()


# Riproduce un evento sonoro: player del turno (round-robin nel pool del
# tipo, così due attivazioni ravvicinate si sovrappongono) + incremento del
# contatore per evento (ispezione headless dei trigger).
func _play_suono(tipo: String) -> void:
	if not _suoni_attivi:
		return
	if not SUONI.has(tipo) or not _suoni_players.has(tipo):
		return
	var players: Array = _suoni_players[tipo]
	var i: int = int(_suoni_cursor[tipo])
	_suoni_cursor[tipo] = (i + 1) % players.size()
	players[i].play()
	_suoni_contatore[tipo] = int(_suoni_contatore[tipo]) + 1


# Applica i volumi correnti a tutti i player del pool (linear_to_db);
# con gli effetti o la musica disattivati il volume effettivo è silenzio.
func _applica_volumi() -> void:
	for tipo in _suoni_players:
		var db := _VOLUME_SILENZIO_DB if not _suoni_attivi \
				else _volume_db(float(_volumi.get(tipo, DEFAULT_VOLUME)))
		for p in _suoni_players[tipo]:
			p.volume_db = db
	if _player_musica != null:
		var mdb := _VOLUME_SILENZIO_DB if not _musica_attiva \
				else _volume_db(float(_volumi.get("musica", MUSICA_VOLUME_DEFAULT)))
		_player_musica.volume_db = mdb


# Volume lineare (0..1) in dB: 0 => -80 dB (silenzio pratico), perché
# linear_to_db(0) sarebbe -infinito.
func _volume_db(v: float) -> float:
	v = clampf(v, 0.0, 1.0)
	if v <= 0.0:
		return _VOLUME_SILENZIO_DB
	return linear_to_db(v)


# Trigger GUASTO + MONETE del pulsante «Avanza giorno»: prima della
# simulazione salva i flag `broken` dei distributori, dopo confronta:
#  - guasto:  qualche macchina prima operativa è ora rotta (una sola volta,
#            anche con più rotture nello stesso giorno);
#  - monete:  il giorno simulato ha prodotto incassi (record "revenue" > 0
#            in finanze_storico per il giorno corrente; altre azioni dello
#            stesso giorno — canoni, rifornimenti, riparazioni — scrivono
#            record con revenue 0, che qui non contano).
func _on_next_day() -> void:
	if game.is_bankrupt():
		return
	_auto_elapsed = 0.0
	auto_progress.value = 0.0
	auto_progress.visible = _auto_running
	var guasti_prima := _flag_guasti()
	game.advance_day()
	# «Città viva» (issue #18): pop-up «+€» sulle vendite del giorno appena
	# registrato e furgone decorativo alla fermata del consuntivo consegne.
	if city_map != null:
		var rev_by_loc := _incassi_per_locazione_del_giorno()
		for lid_p in rev_by_loc:
			city_map.spawn_sale_popup(String(lid_p), float(rev_by_loc[lid_p]))
		var stops_p: Array = game.last_delivery_report.get("stops", [])
		if not stops_p.is_empty():
			city_map.show_delivery_stops(stops_p)
	if _qualcuno_e_rotto(guasti_prima):
		_play_suono("guasto")
	if _incassi_del_giorno() > 0.0:
		_play_suono("monete")
	_flash_day_change()


# L'orologio è una modalità di gioco, non parte del salvataggio: niente
# avanzamento offline o recupero di turni quando si torna alla finestra.
func _toggle_auto_day() -> void:
	if playing:
		_set_auto_day(not _auto_running)


func _set_auto_day(enabled: bool) -> void:
	_auto_running = enabled and not game.is_bankrupt()
	auto_progress.value = _auto_elapsed
	auto_progress.visible = _auto_running or _auto_elapsed > 0.0
	_refresh_clock_buttons()
	_sync_city_clock(true)


func _refresh_clock_buttons() -> void:
	var bankrupt: bool = game.is_bankrupt()
	next_day.disabled = bankrupt
	auto_day.disabled = not playing or bankrupt
	auto_day.text = "Pausa" if _auto_running else "Auto"
	city_clock_badge.self_modulate = Color.WHITE if _auto_running else Color(0.75, 0.79, 0.91, 0.55)
	auto_day.tooltip_text = "Metti in pausa" if _auto_running else \
			"Avanza automaticamente: un giorno ogni %d secondi. I pannelli sospendono il conto alla rovescia." % int(AUTO_DAY_SECONDS)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back_requested()
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_pausa_musica(true)
		if _auto_running:
			_set_auto_day(false)
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_pausa_musica(false)


func _tick_auto_day(delta: float) -> void:
	if not _auto_running or not playing or game.is_bankrupt():
		return
	if splash_root != null or menu_root.visible or not _route.is_empty() or _native_dialog() != null:
		return
	_auto_elapsed += delta
	if _auto_elapsed >= AUTO_DAY_SECONDS:
		_on_next_day()
	else:
		auto_progress.value = _auto_elapsed
		_sync_city_clock()


func _sync_city_clock(force: bool = false) -> void:
	var enabled := playing and not menu_root.visible
	city_clock_band.visible = enabled
	_refresh_city_events()
	minimap_panel.visible = enabled
	city_activity_layer.show_activity(enabled)
	if not enabled:
		return
	var minute := CityRhythm.minute_at(_auto_elapsed / AUTO_DAY_SECONDS)
	var phase := CityRhythm.phase_at(minute)
	# «Città viva» (issue #18): orario del ciclo giorno/notte sulla mappa
	# (guardia: _sync_city_clock può essere chiamato prima del _ready della
	# mappa, es. dal menu iniziale).
	if city_map != null:
		city_map.set_time_of_day(minute, phase)
	var forecast_day := int(game.day) + 1
	if force or forecast_day != _city_activity_day or phase != _city_phase:
		var traffic: Dictionary = game.city_activity(forecast_day, phase)
		var active: Array = game.locations.duplicate()
		active.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(traffic.get(a["id"], 0)) > int(traffic.get(b["id"], 0)))
		var hot := PackedStringArray()
		for i in range(mini(2, active.size())):
			hot.append(String(active[i]["name"]))
		_city_hotspots = " e ".join(hot)
		_city_phase = phase
		_city_activity_day = forecast_day
		city_activity_layer.setup(city_map._layout, traffic)
		# Densità dei passanti legata al ritmo città (issue #18).
		city_map.set_traffic(traffic)
	if force or minute != _city_clock_minute:
		_city_clock_minute = minute
		@warning_ignore("integer_division")
		city_clock_label.text = "%02d:%02d · %s · %s%s" % [
			minute / 60, minute % 60, CityRhythm.PHASES[phase], _city_hotspots, "" if _auto_running else " · In pausa",
		]


# Flag `broken` dei distributori, allineato all'ordine di game.locations.
# Issue #12: una locazione è "rotta" se almeno uno dei suoi slot lo è.
func _flag_guasti() -> Array:
	var out := []
	for loc in game.locations:
		var lid_f: String = String(loc["id"])
		var broken := false
		for slot_f in range(game.machine_count(lid_f)):
			var m: Dictionary = game.machine_at(lid_f, slot_f)
			if not m.is_empty() and bool(m["broken"]):
				broken = true
		out.append(broken)
	return out


# true se almeno una macchina non rotta prima è ora rotta (nuova rottura).
func _qualcuno_e_rotto(prima: Array) -> bool:
	for i in range(game.locations.size()):
		if i >= prima.size():
			break
		var lid_q: String = String(game.locations[i]["id"])
		var now_broken := false
		for slot_q in range(game.machine_count(lid_q)):
			var m: Dictionary = game.machine_at(lid_q, slot_q)
			if not m.is_empty() and bool(m["broken"]):
				now_broken = true
				break
		if now_broken and not bool(prima[i]):
			return true
	return false


# Incassi registrati dalla simulazione per il giorno corrente: somma dei
# record "revenue" con day == game.day. Canoni, rifornimenti e riparazioni
# dello stesso giorno scrivono record con revenue 0: contano solo le vendite.
func _incassi_del_giorno() -> float:
	var tot := 0.0
	for loc_id in game.finanze_storico:
		for r in game.finanze_storico[loc_id]:
			if int(r["day"]) == int(game.day):
				tot += float(r["revenue"])
	return tot


# Come _incassi_del_giorno ma per locazione (solo quelle con revenue > 0):
# serve a piazzare i pop-up «+€» sulla mappa (issue #18). Stessa fonte dei
# record di _incassi_del_giorno, quindi stesso totale ripartito.
func _incassi_per_locazione_del_giorno() -> Dictionary:
	var out := {}
	for loc_id in game.finanze_storico:
		var tot := 0.0
		for r in game.finanze_storico[loc_id]:
			if int(r["day"]) == int(game.day):
				tot += float(r["revenue"])
		if tot > 0.0:
			out[String(loc_id)] = tot
	return out


# --- Impostazioni audio (user://vending_settings.json) -----------------------

# Carica le impostazioni dal file. File mancante,
# JSON non valido o valori non numerici => DEFAULT_VOLUME per quella chiave;
# valori numerici fuori [0, 1] clampati. Nessun crash in nessun caso.
func _load_impostazioni() -> void:
	_volumi = {"monete": DEFAULT_VOLUME, "erogazione": DEFAULT_VOLUME, "guasto": DEFAULT_VOLUME,
			"musica": MUSICA_VOLUME_DEFAULT}
	_musica_attiva = true
	_suoni_attivi = true
	_schermo_intero = false
	if not FileAccess.file_exists(settings_path):
		return
	var f := FileAccess.open(settings_path, FileAccess.READ)
	if f == null:
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_DICTIONARY:
		return
	var d: Dictionary = data
	for tipo in _volumi.keys():
		var v: Variant = d.get("volume_" + tipo, null)
		if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
			continue  # chiave assente o non numerica: default
		_volumi[tipo] = clampf(float(v), 0.0, 1.0)
	# Interruttori (#57): assenti o non booleani => attivi di default.
	var ma: Variant = d.get("musica_attiva", null)
	if typeof(ma) == TYPE_BOOL:
		_musica_attiva = bool(ma)
	var sa: Variant = d.get("suoni_attivi", null)
	if typeof(sa) == TYPE_BOOL:
		_suoni_attivi = bool(sa)
	var fullscreen: Variant = d.get("schermo_intero", null)
	if typeof(fullscreen) == TYPE_BOOL:
		_schermo_intero = bool(fullscreen)


# Riscrive il file con le impostazioni correnti.
# Un errore di scrittura non blocca il gioco: al restart si riparte dal
# contenuto dell'ultimo file valido o dai default.
func _save_impostazioni() -> void:
	var data := {
		"volume_monete": float(_volumi["monete"]),
		"volume_erogazione": float(_volumi["erogazione"]),
		"volume_guasto": float(_volumi["guasto"]),
		"volume_musica": float(_volumi["musica"]),
		"musica_attiva": _musica_attiva,
		"suoni_attivi": _suoni_attivi,
		"schermo_intero": _schermo_intero,
	}
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		push_warning("Impossibile aprire il file impostazioni (%s)." \
				% error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(data))
	f.flush()
	var err: Error = f.get_error()
	f.close()
	if err != OK:
		push_warning("Scrittura del file impostazioni fallita (%s)." % error_string(err))


# Slider del menu (valore 0–100): aggiorna volumi correnti, etichetta
# percentuale e player. Il salvataggio su file NON avviene qui: è rimandato
# al rilascio dello slider (drag_ended), così il file viene riscritto una
# sola volta per regolazione e non a ogni tick del trascinamento (debounce
# v0.6.0). Collegato a value_changed (argomento del segnale in prima
# posizione, tipo in seconda via bind).
func _on_volume_slider(percent: float, tipo: String) -> void:
	var v := clampf(percent / 100.0, 0.0, 1.0)
	_volumi[tipo] = v
	var lbl: Variant = _volume_labels.get(tipo, null)
	if lbl != null:
		lbl.text = "%d%%" % int(round(v * 100.0))
	_applica_volumi()


# Al rilascio dello slider (collegato a drag_ended): se il valore è
# cambiato, un solo ascolto d'esempio del suono (un suono per azione, non
# per tick) e UN solo salvataggio su file con i valori finali. value_changed
# è garantito prima di drag_ended per ogni variazione; se non ci sono state
# modifiche il file conserva comunque i valori corretti (round-trip invariato).
func _on_volume_drag_ended(value_changed: bool, tipo: String) -> void:
	if value_changed:
		_play_suono(tipo)
		_save_impostazioni()


# --- Helper -----------------------------------------------------------------

func _label(text: String, size: int = 16) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l


func _explain(label: Label, description: String) -> void:
	label.tooltip_text = description
	label.mouse_filter = Control.MOUSE_FILTER_PASS


# --- Debug: screenshot (attiva con env VT_SHOT / VT_SHOT_PATH) --------------

# Gate degli hook di debug VT_* (issue #4): attivi SOLO nelle build di
# debug. Gli strumenti headless usano il binario editor (sempre debug) e
# continuano a funzionare; l'export web di release, costruito con i
# template release, ignora ogni hook VT_*.
var _debug_hooks: bool = OS.is_debug_build()

var _shot_frames := 0


func _process(delta: float) -> void:
	_tick_auto_day(delta)
	city_activity_layer.animate(delta)
	# Alcuni WM confermano il cambio di modalità dopo la richiesta.
	if menu_settings_contents.is_visible_in_tree() and _is_fullscreen_desktop():
		_sync_native_fullscreen()
	if _menu_drift_enabled and menu_root.is_visible_in_tree():
		# Solo asse X: il tween d'ingresso conserva il controllo dell'asse Y.
		_menu_drift_time = fposmod(_menu_drift_time + delta, 28.0)
		var drift := 6.0 * sin(TAU * _menu_drift_time / 28.0)
		_menu_backdrop.offset_left = -12.0 + drift
		_menu_backdrop.offset_right = 12.0 + drift
	if (not _debug_hooks) or OS.get_environment("VT_SHOT").is_empty():
		return
	_shot_frames += 1
	if _shot_frames < 20:
		return
	var path: String = OS.get_environment("VT_SHOT_PATH")
	if path.is_empty():
		path = OS.get_user_data_dir() + "/vending_shot.png"
	# Guardie: in headless la texture potrebbe non esistere; esci comunque.
	var tex := get_viewport().get_texture()
	if tex == null:
		push_warning("VT_SHOT: texture viewport non disponibile, escio senza screenshot")
		get_tree().quit()
		return
	var img := tex.get_image()
	if img == null:
		push_warning("VT_SHOT: immagine null, escio senza screenshot")
		get_tree().quit()
		return
	img.save_png(path)
	get_tree().quit()


func _product_index(product_id: String) -> int:
	for i in range(GameData.PRODUCTS.size()):
		if GameData.PRODUCTS[i]["id"] == product_id:
			return i
	return 0
