class_name MainApp
extends Control

const PRODUCT_ICONS := preload("res://assets/ui/prodotti.png")
const PRODUCT_ICON_SIZE := Vector2(16, 16)
const PRODUCT_ICON_ORDER := ["water", "soda", "coffee", "snack", "energy", "sandwich"]
# Sheet degli stati del distributore (stesso asset usato dalla mappa):
# frame 0 = operativa, 1 = senza scorte, 2 = guasta.
const MACHINE_SHEET := preload("res://assets/prototipi/distributore_tre_stati.png")
const MACHINE_FRAME_SIZE := Vector2(32, 32)
const CareerRules := preload("res://src/core/CareerRules.gd")

# Accenti del pannello (stessa palette 8-bit della mappa).
const COL_WARN := Color8(255, 142, 128)     # errori / blocchi (guasti)
const COL_ALERT := Color8(255, 215, 120)    # avvisi (fondi, usura)
const COL_OK := Color8(150, 220, 140)       # tutto a posto
const COL_DIM := Color(1, 1, 1, 0.6)

# --- Audio (v0.5.0): eventi, pool e impostazioni -----------------------------
# Tre eventi di gioco hanno un suono proprio (WAV PCM già importati in
# assets/suoni/, caricati con preload): MONETE = incassi del giorno
# simulato, EROGAZIONE = rifornimento riuscito, GUASTO = nuovo distributore
# rotto. Nessun cambiamento al core: i trigger sono diff sullo stato
# prima/dopo l'azione (vedi _on_next_day e _on_restock_pressed).
#
# Contratto del file impostazioni (user://vending_settings.json):
#   {"volume_monete": 0..1, "volume_erogazione": 0..1, "volume_guasto": 0..1}
# Caricato all'avvio, riscritto a ogni modifica dagli slider del menu.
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

# HUD
var cash_label: Label
var day_label: Label
var rep_label: Label
var seed_label: Label
var log_label: RichTextLabel
var guide_label: Label
var save_notice: Label
var price_save_timer: Timer
var next_day: Button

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
var _prod_opt: OptionButton

# Modal locazione (bando / accordo diretto / rinnovo concessione)
var modal_backdrop: ColorRect
var modal_panel: PanelContainer
var modal_loc_id := ""
var showing_career_end := false

var menu_root: ColorRect
var menu_resume: Button
var menu_new_game: Button
var menu_status: Label
var restart_confirm: ConfirmationDialog
var playing := false

# Audio: pool di player (tipo -> Array di AudioStreamPlayer), cursore
# round-robin del pool e contatore per evento. I contatori rendono i
# trigger ispezionabili anche headless (vedi tools/test_audio.gd).
var _suoni_players := {}
var _suoni_cursor := {}
var _suoni_contatore := {"monete": 0, "erogazione": 0, "guasto": 0}

# Volumi correnti (0..1) e controlli della sezione "Volume" del menu.
var _volumi := {"monete": DEFAULT_VOLUME, "erogazione": DEFAULT_VOLUME, "guasto": DEFAULT_VOLUME}
var _volume_sliders := {}
var _volume_labels := {}


func _ready() -> void:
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
	# Demo per screenshot/test: vince il bando alla Stazione, piazza e rifornisce.
	if not OS.get_environment("VT_DEMO").is_empty():
		game.submit_bid("station", game.rival_bid("station"))
		game.buy_machine("station")
		game.restock("station")
	_build_world()
	_build_hud()
	_build_panel()
	_build_modal()
	_build_menu()
	game.changed.connect(_on_changed)
	_refresh()
	# Debug per screenshot/test: apre il modal di una locazione.
	# VT_MODAL=<id> apre il modal; VT_SCADUTA=<id> forza prima la scadenza.
	var vt_modal: String = OS.get_environment("VT_MODAL")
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
	if vt_modal.is_empty() and OS.get_environment("VT_DEMO").is_empty():
		_show_menu()


# --- Mondo ------------------------------------------------------------------

func _build_world() -> void:
	city_map = preload("res://src/map/CityMap.gd").new()
	city_map.machine_clicked.connect(_on_machine_clicked)
	city_map.district_clicked.connect(_on_district_clicked)
	add_child(city_map)


# --- HUD --------------------------------------------------------------------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	# Barra superiore
	var top := PanelContainer.new()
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

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 18)
	top_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_h)

	cash_label = _label("", 20)
	day_label = _label("", 20)
	rep_label = _label("", 20)
	top_h.add_child(cash_label)
	top_h.add_child(day_label)
	top_h.add_child(rep_label)

	# Seme di partita (v0.5.0): base deterministica dei layout di mappa
	# alternativi. Etichetta discreta, aggiornata in _refresh().
	seed_label = _label("", 13)
	seed_label.modulate = Color(1, 1, 1, 0.55)
	top_h.add_child(seed_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_child(spacer)

	next_day = Button.new()
	next_day.text = "Avanza giorno  ▶"
	next_day.add_theme_font_size_override("font_size", 15)
	# Handler dedicato (v0.5.0): prima della simulazione salva i flag guasto,
	# dopo confronta per triggerare i suoni di guasto/incassi (vedi _on_next_day).
	next_day.pressed.connect(_on_next_day)
	top_h.add_child(next_day)

	var network_button := Button.new()
	network_button.text = "Rete"
	network_button.pressed.connect(_show_network)
	top_h.add_child(network_button)

	var objectives_button := Button.new()
	objectives_button.text = "Obiettivi"
	objectives_button.pressed.connect(_show_objectives)
	top_h.add_child(objectives_button)

	var menu_button := Button.new()
	menu_button.text = "Menu"
	menu_button.pressed.connect(_show_menu)
	top_h.add_child(menu_button)

	var notices := VBoxContainer.new()
	root.add_child(notices)
	notices.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	notices.offset_left = 12.0
	notices.offset_top = 54.0
	notices.offset_right = -12.0
	notices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide_label = _label("", 15)
	save_notice = _label("", 14)
	for notice in [guide_label, save_notice]:
		notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notice.add_theme_color_override("font_outline_color", Color.BLACK)
		notice.add_theme_constant_override("outline_size", 5)
		notice.hide()
		notices.add_child(notice)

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

	log_label = RichTextLabel.new()
	log_label.scroll_following = true
	log_label.selection_enabled = false
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_label.add_theme_font_size_override("normal_font_size", 13)
	log_panel.add_child(log_label)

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


# --- Menu partita -----------------------------------------------------------

func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)

	menu_root = ColorRect.new()
	layer.add_child(menu_root)
	menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_root.color = Color(0.06, 0.08, 0.12, 0.88)
	menu_root.hide()

	var center := CenterContainer.new()
	menu_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	center.add_child(card)
	var contents := VBoxContainer.new()
	contents.custom_minimum_size.x = 280
	contents.add_theme_constant_override("separation", 12)
	card.add_child(contents)

	var title := _label("Vending Tycoon", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	contents.add_child(title)
	menu_resume = Button.new()
	menu_resume.pressed.connect(_resume_game)
	contents.add_child(menu_resume)
	menu_new_game = Button.new()
	menu_new_game.text = "Nuova partita"
	menu_new_game.pressed.connect(_request_new_game)
	contents.add_child(menu_new_game)
	menu_status = _label("", 14)
	menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(menu_status)

	# Sezione Volume (v0.5.0): tre slider 0–100%, uno per evento sonoro.
	# Ogni modifica aggiorna i player, riscrive il file impostazioni e,
	# al rilascio dello slider, fa sentire un ascolto d'esempio del suono.
	var volume_title := _label("Volume", 16)
	volume_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	volume_title.modulate = MapData.COL["highlight"]
	contents.add_child(volume_title)
	for tipo in SUONI_NOMI:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var nome := _label(str(SUONI_NOMI[tipo]), 14)
		nome.custom_minimum_size = Vector2(84, 0)
		row.add_child(nome)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 1.0
		slider.value = float(_volumi[tipo]) * 100.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size = Vector2(110, 0)
		slider.tooltip_text = "Volume di %s" % str(SUONI_NOMI[tipo]).to_lower()
		# bind() accoda gli argomenti DOPO quelli del segnale: i parametri
		# dei due handler sono quindi (valore, tipo).
		slider.value_changed.connect(_on_volume_slider.bind(str(tipo)))
		slider.drag_ended.connect(_on_volume_drag_ended.bind(str(tipo)))
		row.add_child(slider)
		var pct := _label("%d%%" % int(round(float(_volumi[tipo]) * 100.0)), 13)
		pct.custom_minimum_size = Vector2(38, 0)
		row.add_child(pct)
		contents.add_child(row)
		_volume_sliders[tipo] = slider
		_volume_labels[tipo] = pct

	restart_confirm = ConfirmationDialog.new()
	restart_confirm.title = "Nuova partita"
	restart_confirm.dialog_text = "Iniziare una nuova partita sostituirà il salvataggio attuale."
	restart_confirm.ok_button_text = "Inizia nuova partita"
	restart_confirm.cancel_button_text = "Annulla"
	restart_confirm.confirmed.connect(_start_new_game)
	add_child(restart_confirm)


func _show_menu() -> void:
	_hide_panel()
	_hide_modal()
	var saved: bool = game.has_saved_game()
	menu_resume.text = "Torna alla partita" if playing else "Continua"
	menu_resume.disabled = not playing and not saved
	menu_status.text = "Nessun salvataggio disponibile." if menu_resume.disabled else ""
	menu_root.show()
	if menu_resume.disabled:
		menu_new_game.grab_focus()
	else:
		menu_resume.grab_focus()


func _resume_game() -> void:
	if not playing:
		if game.load_saved_game() != OK:
			menu_status.text = "Impossibile caricare il salvataggio. Puoi provare di nuovo o iniziare una nuova partita."
			return
		playing = true
		save_notice.hide()
	menu_root.hide()
	if _career_ended() and not showing_career_end:
		_show_career_end()


func _request_new_game() -> void:
	if playing or game.has_saved_game():
		restart_confirm.popup_centered()
	else:
		_start_new_game()


func _start_new_game() -> void:
	if game.start_new_game() != OK:
		menu_status.text = "Impossibile salvare la nuova partita. Riprova."
		return
	playing = true
	save_notice.hide()
	menu_root.hide()


func _on_save_failed(_error: Error) -> void:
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
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	# 420×600: ingombro contenuto anche nel viewport 1100×720 di base
	# (stiramento "expand"): margini verticali ≥ 60 px per lato.
	panel.offset_left = -210.0
	panel.offset_top = -300.0
	panel.offset_right = 210.0
	panel.offset_bottom = 300.0
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color8(26, 31, 42)
	frame.set_border_width_all(2)
	frame.border_color = Color8(71, 83, 101)
	frame.content_margin_top = 14.0
	frame.content_margin_bottom = 14.0
	frame.content_margin_left = 16.0
	frame.content_margin_right = 16.0
	panel.add_theme_stylebox_override("panel", frame)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	layer.add_child(panel)

	# Conferma cambio prodotto (persistente fuori dal pannello: sopravvive
	# ai rebuild causati da game.changed).
	product_confirm = ConfirmationDialog.new()
	product_confirm.title = "Cambiare prodotto?"
	product_confirm.ok_button_text = "Cambia e svuota"
	product_confirm.cancel_button_text = "Mantieni prodotto"
	product_confirm.confirmed.connect(_on_product_change_confirmed)
	add_child(product_confirm)


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_hide_panel()


func _on_machine_clicked(loc_id: String) -> void:
	selected_loc_id = loc_id
	panel_backdrop.visible = true
	panel.visible = true
	_rebuild_panel()


func _hide_panel() -> void:
	if not price_save_timer.is_stopped():
		price_save_timer.stop()
		_save_price()
	# Chiude anche l'eventuale conferma cambio prodotto pendente.
	product_confirm.hide()
	_pending_product_id = ""
	_confirm_loc_id = ""
	_prod_opt = null
	selected_loc_id = ""
	panel_backdrop.visible = false
	panel.visible = false


func _rebuild_panel() -> void:
	for c in panel.get_children():
		panel.remove_child(c)
		# queue_free, non free: il pulsante d'azione può chiamare la
		# ricostruzione mentre sta ancora emettendo il proprio segnale
		# (pressed → restock → changed → rebuild): liberarlo subito
		# spegnerebbe l'emissione in corso.
		c.queue_free()
	_prod_opt = null
	var loc: Dictionary = game._location(selected_loc_id)
	if loc.is_empty():
		return

	# Scroll di sicurezza: il pannello resta entro il viewport anche se il
	# contenuto cresce (avvisi in più), senza mai tagliare le azioni.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# Header: icona dello stato della macchina (come sulla mappa) + nome + chiudi
	var machine: Variant = loc["machine"]
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	if machine != null:
		var mh: Dictionary = machine
		var frame := 0
		if bool(mh["broken"]):
			frame = 2
		elif int(mh["stock"]) == 0:
			frame = 1
		var frame_atlas := AtlasTexture.new()
		frame_atlas.atlas = MACHINE_SHEET
		frame_atlas.region = Rect2(Vector2(frame * int(MACHINE_FRAME_SIZE.x), 0), MACHINE_FRAME_SIZE)
		var icon := TextureRect.new()
		icon.texture = frame_atlas
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.custom_minimum_size = MACHINE_FRAME_SIZE
		header.add_child(icon)
	var title := _label(str(loc["name"]), 20)
	header.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)
	var close := Button.new()
	close.text = "✕"
	close.pressed.connect(_hide_panel)
	header.add_child(close)
	vbox.add_child(header)

	# Info locazione + concessione
	var c: Dictionary = loc["concessione"]
	var info_text := "Transito: %d/giorno" % int(loc["traffic"])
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
	vbox.add_child(info)

	var pref := _label("Preferiti del luogo: %s (+%d%% domanda)" \
			% [_preferred_names(loc), int((GameData.PREFERRED_BONUS - 1.0) * 100.0)], 12)
	pref.modulate = Color(1, 1, 1, 0.55)
	vbox.add_child(pref)

	# UI macchina
	if loc["machine"] != null:
		_build_machine_ui(vbox, loc, loc["machine"])
	else:
		vbox.add_child(_label("Nessun distributore in questa locazione.", 14))


# --- UI del distributore (pannello v0.4.1) ----------------------------------
# Gerarchia in sezioni riconoscibili: PRODOTTO (passo 1) → SCORTE (passo 2,
# con CTA «Compra scorte») → Prezzo → Stato. L'acquisto resta a riempimento
# completo (nessun inventario separato): il pannello mostra presenti/mancanti,
# costo unitario e totale, e spiega perché l'acquisto è bloccato (pieno,
# guasto, fondi insufficienti).

func _build_machine_ui(vbox: VBoxContainer, loc: Dictionary, m: Dictionary) -> void:
	var lid: String = loc["id"]
	var prod := GameData.product_by_id(m["product_id"])
	# Le azioni della macchina sono collegate alla locazione, non al
	# Dictionary temporaneo dei controlli: il rebuild le dealloca subito.
	var stock := int(game._location(lid)["machine"]["stock"])
	var missing := GameData.MACHINE_CAPACITY - stock
	var unit_cost := float(prod["cost"])
	var total := float(missing) * unit_cost

	# --- Passo 1: prodotto ---------------------------------------------------
	_section(vbox, "PRODOTTO · passo 1")

	var prod_row := HBoxContainer.new()
	prod_row.add_theme_constant_override("separation", 8)
	prod_row.add_child(_label("Vende:", 14))
	var prod_opt := _product_option(lid, String(m["product_id"]))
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
	vbox.add_child(_label(units_txt, 13))

	var cost_txt := "Costo unitario €%.2f" % unit_cost
	if missing > 0:
		cost_txt += " · totale €%.2f" % total
	else:
		cost_txt += " · nessuna unità da comprare"
	vbox.add_child(_label(cost_txt, 13))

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
		restock_btn.pressed.connect(_on_restock_pressed.bind(lid))
	vbox.add_child(restock_btn)

	var explain := _label(_restock_explanation(blocked_broken, missing, total), 12)
	explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explain.modulate = _restock_explanation_color(blocked_broken, missing, total)
	vbox.add_child(explain)

	# --- Prezzo di vendita (slider live, senza rebuild) ------------------------
	_section(vbox, "PREZZO DI VENDITA")

	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 8)
	price_row.add_child(_label("Prezzo:", 14))
	var base_price := float(prod["price"])
	var slider := HSlider.new()
	slider.min_value = base_price * 0.5
	slider.max_value = base_price * 2.5
	slider.step = 0.05
	slider.value = float(m["price"])
	slider.custom_minimum_size = Vector2(200, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var price_txt := _label("€%.2f" % float(m["price"]), 13)
	slider.value_changed.connect(func(v: float) -> void:
		game.set_price(lid, v)
		price_txt.text = "€%.2f" % v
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
	elif float(m["condition"]) < 30.0:
		var wear_note := _label("Usura elevata: rischio guasto, valuta una riparazione.", 12)
		wear_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wear_note.modulate = COL_ALERT
		vbox.add_child(wear_note)

	if blocked_broken or float(m["condition"]) < 60.0:
		var repair_btn := Button.new()
		repair_btn.text = "Ripara (€%.2f)" % GameData.REPAIR_COST
		repair_btn.disabled = game.cash < GameData.REPAIR_COST
		repair_btn.pressed.connect(game.repair.bind(lid))
		vbox.add_child(repair_btn)


# Titolo di sezione: linea divisoria + etichetta in colore d'accento.
func _section(vbox: VBoxContainer, title: String) -> void:
	var sep := ColorRect.new()
	sep.color = Color(0.98, 0.87, 0.38, 0.30)
	sep.custom_minimum_size = Vector2(0, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sep)
	var t := _label(title, 13)
	t.modulate = MapData.COL["highlight"]
	vbox.add_child(t)


# Selettore prodotto con icone (16×16 dall'atlante prodotti).
func _product_option(loc_id: String, product_id: String) -> OptionButton:
	var prod_opt := OptionButton.new()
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
		_on_product_selected(loc_id, idx)
	)
	return prod_opt


# Selezione prodotto dall'OptionButton. Con scorte residue il cambio le
# perderebbe (GameState.set_product azzera lo stock): chiediamo conferma e
# riportiamo la selezione al prodotto attuale fino alla risposta del giocatore.
func _on_product_selected(loc_id: String, idx: int) -> void:
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty() or loc["machine"] == null:
		return
	var m: Dictionary = loc["machine"]
	var pid: String = String(GameData.PRODUCTS[idx]["id"])
	if String(m["product_id"]) == pid:
		return
	var stock := int(m["stock"])
	if stock > 0:
		if _prod_opt != null:
			_prod_opt.select(_product_index(String(m["product_id"])))
		_pending_product_id = pid
		_confirm_loc_id = loc_id
		var old_prod := GameData.product_by_id(String(m["product_id"]))
		var new_prod := GameData.product_by_id(pid)
		product_confirm.dialog_text = \
				"Cambi da %s a %s.\nLe %d unità rimaste andranno perse.\nIl prezzo di vendita torna a €%.2f." \
				% [old_prod["name"], new_prod["name"], stock, float(new_prod["price"])]
		product_confirm.popup_centered()
	else:
		game.set_product(loc_id, pid)


func _on_restock_pressed(loc_id: String) -> void:
	# Rileggere lo stato al momento del click, non da un Dictionary
	# temporaneo dei controlli: il rebuild lo dealloca subito.
	# Diff dello stock (v0.5.0): se il rifornimento è riuscito lo stock è
	# cresciuto — un solo suono per azione, non per unità acquistate.
	# Rifornimenti falliti (fondi, macchina rotta, pieno) non cambiano lo
	# stock e restano silenziosi.
	var prima := _stock_di(loc_id)
	game.restock(loc_id)
	if _stock_di(loc_id) > prima:
		_play_suono("erogazione")


# Stock corrente di una locazione (-1 se non c'è distributore): serve al
# diff prima/dopo del rifornimento.
func _stock_di(loc_id: String) -> int:
	var loc: Dictionary = game._location(loc_id)
	var m: Variant = loc.get("machine", null)
	if m == null:
		return -1
	return int(m["stock"])


func _on_product_change_confirmed() -> void:
	var lid := _confirm_loc_id
	var pid := _pending_product_id
	_pending_product_id = ""
	_confirm_loc_id = ""
	if lid.is_empty() or pid.is_empty():
		return
	game.set_product(lid, pid)


# Stile "8-bit" del pulsante d'azione principale: piatto, bordo scuro con
# lato inferiore più spesso (effetto "profondità"), niente angoli arrotondati.
func _style_cta(btn: Button, enabled: bool) -> void:
	btn.add_theme_font_size_override("font_size", 16)
	var accent: Color = MapData.COL["highlight"]
	if enabled:
		var ink := Color(0.12, 0.10, 0.04)
		btn.add_theme_color_override("font_color", ink)
		btn.add_theme_color_override("font_hover_color", ink)
		btn.add_theme_color_override("font_pressed_color", ink)
		btn.add_theme_color_override("font_focus_color", ink)
		var sb := StyleBoxFlat.new()
		sb.bg_color = accent
		sb.border_width_left = 2
		sb.border_width_right = 2
		sb.border_width_top = 2
		sb.border_width_bottom = 4
		sb.border_color = accent.darkened(0.55)
		sb.content_margin_left = 16.0
		sb.content_margin_right = 16.0
		sb.content_margin_top = 8.0
		sb.content_margin_bottom = 8.0
		btn.add_theme_stylebox_override("normal", sb)
		var hover_sb := sb.duplicate()
		hover_sb.bg_color = accent.lightened(0.12)
		btn.add_theme_stylebox_override("hover", hover_sb)
		var press_sb := sb.duplicate()
		press_sb.bg_color = accent.darkened(0.10)
		press_sb.border_width_bottom = 2
		btn.add_theme_stylebox_override("pressed", press_sb)
	else:
		btn.add_theme_color_override("font_disabled_color", Color(0.62, 0.64, 0.68))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color8(64, 70, 80)
		sb.border_width_left = 2
		sb.border_width_right = 2
		sb.border_width_top = 2
		sb.border_width_bottom = 4
		sb.border_color = Color(0.08, 0.09, 0.11)
		sb.content_margin_left = 16.0
		sb.content_margin_right = 16.0
		sb.content_margin_top = 8.0
		sb.content_margin_bottom = 8.0
		btn.add_theme_stylebox_override("disabled", sb)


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
	modal_backdrop.color = Color(0, 0, 0, 0.55)
	modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_backdrop.gui_input.connect(_on_modal_backdrop_input)
	modal_backdrop.visible = false
	layer.add_child(modal_backdrop)

	modal_panel = PanelContainer.new()
	modal_panel.anchor_left = 0.5
	modal_panel.anchor_top = 0.5
	modal_panel.anchor_right = 0.5
	modal_panel.anchor_bottom = 0.5
	modal_panel.offset_left = -250.0
	modal_panel.offset_top = -190.0
	modal_panel.offset_right = 250.0
	modal_panel.offset_bottom = 190.0
	modal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_panel.visible = false
	layer.add_child(modal_panel)


func _on_modal_backdrop_input(event: InputEvent) -> void:
	if showing_career_end:
		return
	if event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_hide_modal()


func _on_district_clicked(loc_id: String) -> void:
	var loc: Dictionary = game._location(loc_id)
	if loc.is_empty():
		return
	var vbox := _new_modal_contents()

	if not loc["unlocked"]:
		if String(loc["tipo"]) == "pubblico":
			_build_bando_ui(vbox, loc)
		else:
			_build_accordo_ui(vbox, loc)
	elif bool(loc["concessione"]["scaduta"]):
		_build_rinnovo_ui(vbox, loc)
	else:
		return
	modal_loc_id = loc_id
	modal_backdrop.visible = true
	modal_panel.visible = true


func _new_modal_contents() -> VBoxContainer:
	for child in modal_panel.get_children():
		modal_panel.remove_child(child)
		child.queue_free()
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 10)
	modal_panel.add_child(contents)
	return contents


func _show_network() -> void:
	var contents := _new_modal_contents()
	contents.add_child(_label("La tua rete · ultimi 7 giorni", 20))
	var description := _label("Margine di cassa: incassi meno rifornimenti, canoni e riparazioni. Acquisti, accordi e rinnovi sono esclusi.", 13)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(description)
	var stall: Dictionary = game.stall_indicator()
	if stall["stuck"]:
		var warning := _label("Nelle concessioni attive nessun distributore può vendere: servono almeno %.2f € per ripartire." % stall["needed"], 13)
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warning.modulate = Color(1.0, 0.77, 0.46)
		contents.add_child(warning)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 230
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	contents.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)
	var has_locations := false
	for loc in game.locations:
		if not loc["unlocked"]:
			continue
		has_locations = true
		var finances: Dictionary = game.location_finances(loc["id"])
		rows.add_child(_label("%s · Margine %+.2f €" % [loc["name"], finances["net"]], 16))
		var breakdown := _label("Incassi %.2f € · Scorte %.2f € · Canoni %.2f € · Riparazioni %.2f €" \
				% [finances["revenue"], finances["stock_cost"], finances["rent"], finances["maintenance"]], 13)
		breakdown.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(breakdown)
		var alerts := _network_alerts(loc)
		if not alerts.is_empty():
			var alert := _label(alerts, 13)
			alert.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			alert.modulate = Color(1.0, 0.77, 0.46)
			rows.add_child(alert)
	if not has_locations:
		rows.add_child(_label("Nessuna concessione attiva o da rinnovare.", 14))

	var close := Button.new()
	close.text = "Chiudi"
	close.pressed.connect(_hide_modal)
	contents.add_child(close)
	modal_loc_id = ""
	modal_backdrop.show()
	modal_panel.show()


func _network_alerts(loc: Dictionary) -> String:
	var alerts := PackedStringArray()
	var concession: Dictionary = loc["concessione"]
	var expires: int = int(concession["scade_al"])
	if concession["scaduta"]:
		alerts.append("Rinnova entro il giorno %d" % (expires + GameData.GRACE_DAYS))
	elif expires - game.day <= 3:
		alerts.append("Scade il giorno %d" % expires)
	var machine: Variant = loc["machine"]
	if machine == null:
		alerts.append("Nessun distributore")
	else:
		if machine["broken"]:
			alerts.append("Da riparare")
		if int(machine["stock"]) == 0:
			alerts.append("Scorte esaurite")
		elif int(machine["stock"]) <= GameData.MACHINE_CAPACITY / 4.0:
			alerts.append("Scorte basse (%d)" % machine["stock"])
	return " · ".join(alerts)


func _hide_modal() -> void:
	modal_loc_id = ""
	showing_career_end = false
	modal_backdrop.visible = false
	modal_panel.visible = false


func _show_objectives() -> void:
	var contents := _new_modal_contents()
	contents.add_child(_label("Obiettivi d’impresa", 20))
	if game.career_result == "sandbox":
		contents.add_child(_label("Obiettivi raggiunti · gestione libera", 16))
	else:
		var intro := _label("Mantieni tutti e tre gli obiettivi per %d giorni consecutivi." % CareerRules.REQUIRED_DAYS)
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		contents.add_child(intro)
	_add_career_stats(contents)
	var close := Button.new()
	close.text = "Chiudi"
	close.pressed.connect(_hide_modal)
	contents.add_child(close)
	modal_loc_id = ""
	modal_backdrop.show()
	modal_panel.show()


func _show_career_end() -> void:
	_hide_panel()
	var contents := _new_modal_contents()
	var won: bool = game.career_result == "won"
	contents.add_child(_label("Impresa riuscita!" if won else "Impresa chiusa", 24))
	var reason := "Hai mantenuto tutti gli obiettivi: ora puoi continuare in gestione libera." if won \
			else "Nessun distributore può vendere e la cassa non permette di riprendere l’attività."
	var explanation := _label(reason, 15)
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(explanation)
	contents.add_child(_label("Giorno %d · Cassa €%.2f" % [game.day, game.cash], 16))
	_add_career_stats(contents)

	var action := Button.new()
	action.text = "Continua in gestione libera" if won else "Torna al menu"
	action.pressed.connect(func() -> void:
		if won:
			game.continue_career()
			_hide_modal()
		else:
			_show_menu()
	)
	contents.add_child(action)
	modal_loc_id = ""
	showing_career_end = true
	modal_backdrop.show()
	modal_panel.show()


func _add_career_stats(contents: VBoxContainer) -> void:
	var progress := CareerRules.objectives(game)
	contents.add_child(_label("Distributori operativi: %d / %d" \
			% [progress["machines"], CareerRules.REQUIRED_MACHINES], 15))
	contents.add_child(_label("Margine nella settimana: €%.2f / €%.2f" \
			% [progress["margin"], CareerRules.REQUIRED_MARGIN], 15))
	contents.add_child(_label("Reputazione: %d / %d" \
			% [int(progress["reputation"]), int(CareerRules.REQUIRED_REPUTATION)], 15))
	contents.add_child(_label("Giorni consecutivi: %d / %d" \
			% [game.goal_days, CareerRules.REQUIRED_DAYS], 15))


func _career_ended() -> bool:
	return game.career_result == "won" or game.career_result == "lost"


func _build_bando_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = loc["id"]
	var offer: float = game.rival_bid(lid)
	var durata := int(loc["durata"])
	var rep_min := int(loc["rep_min"])
	var rep_now := int(game.reputation)

	vbox.add_child(_label("🏛 Bando pubblico — %s" % loc["name"], 20))

	var info1 := _label("Transito: %d/giorno   ·   Durata: %d giorni" % [int(loc["traffic"]), durata], 13)
	info1.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info1)

	var info2 := _label("Preferiti: %s (+%d%% domanda)" \
			% [_preferred_names(loc), int((GameData.PREFERRED_BONUS - 1.0) * 100.0)], 13)
	info2.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info2)

	var rep_line := _label("Requisito: reputazione ≥ %d (attuale %d)" % [rep_min, rep_now], 13)
	if rep_now < rep_min:
		rep_line.modulate = Color(1, 0.5, 0.5)
	vbox.add_child(rep_line)

	var rival_line := _label("Offerta del concorrente: €%.2f/giorno" % offer, 16)
	rival_line.modulate = MapData.COL["highlight"]
	vbox.add_child(rival_line)

	var total_line := _label("Vincendo paghi €%.2f/giorno per %d giorni (tot. €%.2f, canone giornaliero)" \
			% [offer, durata, offer * float(durata)], 12)
	total_line.modulate = Color(1, 1, 1, 0.55)
	vbox.add_child(total_line)

	var btn := Button.new()
	btn.add_theme_font_size_override("font_size", 15)
	var rep_blocked := rep_now < rep_min
	var cash_blocked: bool = float(game.cash) < offer
	btn.disabled = rep_blocked or cash_blocked
	if rep_blocked:
		btn.text = "Requisiti non soddisfatti"
	elif cash_blocked:
		btn.text = "Fondi insufficienti (serve €%.2f)" % offer
	else:
		btn.text = "Vinci il bando — offri €%.2f/giorno" % offer
	btn.pressed.connect(func() -> void:
		game.submit_bid(lid, game.rival_bid(lid))
		_hide_modal()
	)
	vbox.add_child(btn)

	var close := Button.new()
	close.text = "Chiudi"
	close.pressed.connect(_hide_modal)
	vbox.add_child(close)


func _build_accordo_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = loc["id"]
	var patto := float(loc["patto"])
	var durata := int(loc["durata"])

	vbox.add_child(_label("🤝 Accordo diretto — %s" % loc["name"], 20))

	var info1 := _label("Transito: %d/giorno   ·   Durata: %d giorni   ·   Nessun canone giornaliero" \
			% [int(loc["traffic"]), durata], 13)
	info1.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info1)

	var info2 := _label("Preferiti: %s (+%d%% domanda)" \
			% [_preferred_names(loc), int((GameData.PREFERRED_BONUS - 1.0) * 100.0)], 13)
	info2.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info2)

	var cost_line := _label("Patto una tantum: €%.2f" % patto, 16)
	cost_line.modulate = MapData.COL["highlight"]
	vbox.add_child(cost_line)

	var btn := Button.new()
	btn.add_theme_font_size_override("font_size", 15)
	btn.disabled = game.cash < patto
	if btn.disabled:
		btn.text = "Fondi insufficienti (serve €%.2f)" % patto
	else:
		btn.text = "Firma accordo (€%.2f)" % patto
	btn.pressed.connect(func() -> void:
		game.sign_agreement(lid)
		_hide_modal()
	)
	vbox.add_child(btn)

	var close := Button.new()
	close.text = "Chiudi"
	close.pressed.connect(_hide_modal)
	vbox.add_child(close)


func _build_rinnovo_ui(vbox: VBoxContainer, loc: Dictionary) -> void:
	var lid: String = loc["id"]
	var c: Dictionary = loc["concessione"]
	var fee: float = game.renew_cost(lid)
	var deadline: int = int(c["scade_al"]) + GameData.GRACE_DAYS
	var left: int = deadline - game.day

	vbox.add_child(_label("⚠ Concessione scaduta — %s" % loc["name"], 20))

	var info1 := _label("Dopo il giorno di scadenza, incassi e canoni sono sospesi fino al rinnovo.", 14)
	info1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info1.modulate = Color(1, 0.6, 0.5)
	vbox.add_child(info1)

	var renewal_window := "Rinnova entro il giorno %d incluso (ancora %d giorni)." % [deadline, left]
	if left == 0:
		renewal_window = "Oggi è l’ultimo giorno per rinnovare."
	var info2 := _label("%s Poi perdi la locazione e l’eventuale distributore." % renewal_window, 13)
	info2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info2.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info2)

	var fee_line := _label("Costo del rinnovo: €%.2f   ·   nuova durata: %d giorni" \
			% [fee, int(loc["durata"])], 15)
	fee_line.modulate = MapData.COL["highlight"]
	vbox.add_child(fee_line)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var renew := Button.new()
	renew.add_theme_font_size_override("font_size", 15)
	renew.text = "🔄 Rinnova (€%.2f)" % fee
	renew.disabled = game.cash < fee
	renew.pressed.connect(func() -> void:
		game.renew_concession(lid)
		_hide_modal()
	)
	row.add_child(renew)

	var give_up := Button.new()
	give_up.text = "Rinuncia"
	give_up.pressed.connect(func() -> void:
		game.abandon_concession(lid)
		_hide_modal()
	)
	row.add_child(give_up)

	var close := Button.new()
	close.text = "Chiudi"
	close.pressed.connect(_hide_modal)
	row.add_child(close)

	vbox.add_child(row)


func _preferred_names(loc: Dictionary) -> String:
	var names := PackedStringArray()
	for pid in loc["preferiti"]:
		var prod := GameData.product_by_id(String(pid))
		if not prod.is_empty():
			names.append(str(prod["name"]))
	return ", ".join(names)


# --- Refresh ----------------------------------------------------------------

func _on_changed() -> void:
	_refresh()
	if _career_ended() and not showing_career_end:
		_show_career_end()
	elif panel.visible and selected_loc_id != "":
		_rebuild_panel()


func _refresh() -> void:
	cash_label.text = "💶 €%.2f" % game.cash
	day_label.text = "📅 Giorno %d" % game.day
	rep_label.text = "⭐ %d/100" % int(game.reputation)
	# Seme 0 = layout predefinito/legacy (salvataggi v0.4.x senza seme).
	seed_label.text = "Seme: predefinito" if int(game.seed) == 0 else "Seme: %d" % int(game.seed)
	next_day.disabled = _career_ended()

	var txt := ""
	for line in game.log_lines:
		txt += line + "\n"
	log_label.text = txt

	guide_label.text = _first_day_hint()
	guide_label.visible = not guide_label.text.is_empty()
	city_map.queue_redraw()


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
				return "4/4 · Premi «Avanza giorno» per vedere le prime vendite."
	if has_machine:
		return "3/4 · Clicca sul distributore, scegli il prodotto e premi «Compra scorte» per riempirlo."
	if has_concession:
		return "2/4 · Clicca su un quartiere sbloccato per comprare un distributore (€250)."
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


# Riproduce un evento sonoro: player del turno (round-robin nel pool del
# tipo, così due attivazioni ravvicinate si sovrappongono) + incremento del
# contatore per evento (ispezione headless dei trigger).
func _play_suono(tipo: String) -> void:
	if not SUONI.has(tipo) or not _suoni_players.has(tipo):
		return
	var players: Array = _suoni_players[tipo]
	var i: int = int(_suoni_cursor[tipo])
	_suoni_cursor[tipo] = (i + 1) % players.size()
	players[i].play()
	_suoni_contatore[tipo] = int(_suoni_contatore[tipo]) + 1


# Applica i volumi correnti a tutti i player del pool (linear_to_db).
func _applica_volumi() -> void:
	for tipo in _suoni_players:
		var db := _volume_db(float(_volumi.get(tipo, DEFAULT_VOLUME)))
		for p in _suoni_players[tipo]:
			p.volume_db = db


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
	var giorno_prima := int(game.day)
	var guasti_prima := _flag_guasti()
	game.advance_day()
	if int(game.day) == giorno_prima:
		return  # partita conclusa: la simulazione non è avvenuta, nessun suono
	if _qualcuno_e_rotto(guasti_prima):
		_play_suono("guasto")
	if _incassi_del_giorno() > 0.0:
		_play_suono("monete")


# Flag `broken` dei distributori, allineato all'ordine di game.locations.
func _flag_guasti() -> Array:
	var out := []
	for loc in game.locations:
		var m: Variant = loc["machine"]
		out.append(m != null and bool(m["broken"]))
	return out


# true se almeno una macchina non rotta prima è ora rotta (nuova rottura).
func _qualcuno_e_rotto(prima: Array) -> bool:
	for i in range(game.locations.size()):
		if i >= prima.size():
			break
		var m: Variant = game.locations[i]["machine"]
		if m != null and bool(m["broken"]) and not bool(prima[i]):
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


# --- Impostazioni audio (user://vending_settings.json) -----------------------

# Carica i volumi dal file (contratto vedi costanti SUONI). File mancante,
# JSON non valido o valori non numerici => DEFAULT_VOLUME per quella chiave;
# valori numerici fuori [0, 1] clampati. Nessun crash in nessun caso.
func _load_impostazioni() -> void:
	_volumi = {"monete": DEFAULT_VOLUME, "erogazione": DEFAULT_VOLUME, "guasto": DEFAULT_VOLUME}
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


# Riscrive il file con i volumi correnti (a ogni modifica degli slider).
# Un errore di scrittura non blocca il gioco: al restart si riparte dal
# contenuto dell'ultimo file valido o dai default.
func _save_impostazioni() -> void:
	var data := {
		"volume_monete": float(_volumi["monete"]),
		"volume_erogazione": float(_volumi["erogazione"]),
		"volume_guasto": float(_volumi["guasto"]),
	}
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		push_warning("Audio: impossibile aprire il file impostazioni (%s)." \
				% error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(data))
	f.flush()
	var err: Error = f.get_error()
	f.close()
	if err != OK:
		push_warning("Audio: scrittura del file impostazioni fallita (%s)." % error_string(err))


# Slider del menu (valore 0–100): aggiorna volumi correnti, etichetta
# percentuale, player e file. Collegato a value_changed (argomento del
# segnale in prima posizione, tipo in seconda via bind).
func _on_volume_slider(percent: float, tipo: String) -> void:
	var v := clampf(percent / 100.0, 0.0, 1.0)
	_volumi[tipo] = v
	var lbl: Variant = _volume_labels.get(tipo, null)
	if lbl != null:
		lbl.text = "%d%%" % int(round(v * 100.0))
	_applica_volumi()
	_save_impostazioni()


# Al rilascio dello slider (collegato a drag_ended): se il valore è
# cambiato, un solo ascolto d'esempio del suono (un suono per azione, non
# per tick).
func _on_volume_drag_ended(value_changed: bool, tipo: String) -> void:
	if value_changed:
		_play_suono(tipo)


# --- Helper -----------------------------------------------------------------

func _label(text: String, size: int = 16) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l


# --- Debug: screenshot (attiva con env VT_SHOT / VT_SHOT_PATH) --------------

var _shot_frames := 0


func _process(_delta: float) -> void:
	if OS.get_environment("VT_SHOT").is_empty():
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
