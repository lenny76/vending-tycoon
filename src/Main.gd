extends Control

const PRODUCT_ICONS := preload("res://assets/ui/prodotti.png")
const PRODUCT_ICON_SIZE := Vector2(16, 16)
const PRODUCT_ICON_ORDER := ["water", "soda", "coffee", "snack", "energy", "sandwich"]
const CareerRules := preload("res://src/core/CareerRules.gd")

# ---------------------------------------------------------------------------
# Main: orchestra la mappa (CityMap), l'HUD e il pannello di dettaglio.
# Tutto costruito in codice. La mappa è la vista principale; il pannello
# (ex card) si apre cliccando un distributore.
# ---------------------------------------------------------------------------

var game: Node

var city_map: Node2D

# HUD
var cash_label: Label
var day_label: Label
var rep_label: Label
var log_label: RichTextLabel
var guide_label: Label
var save_notice: Label
var price_save_timer: Timer
var next_day: Button

# Pannello di dettaglio
var panel_backdrop: ColorRect
var panel: PanelContainer
var selected_loc_id := ""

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


func _ready() -> void:
	game = get_node("/root/Game")
	game.save_failed.connect(_on_save_failed)
	price_save_timer = Timer.new()
	price_save_timer.one_shot = true
	price_save_timer.wait_time = 0.3
	price_save_timer.timeout.connect(_save_price)
	add_child(price_save_timer)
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

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_child(spacer)

	next_day = Button.new()
	next_day.text = "Avanza giorno  ▶"
	next_day.add_theme_font_size_override("font_size", 15)
	next_day.pressed.connect(game.advance_day)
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
	panel.offset_left = -190.0
	panel.offset_top = -230.0
	panel.offset_right = 190.0
	panel.offset_bottom = 230.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	layer.add_child(panel)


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
	selected_loc_id = ""
	panel_backdrop.visible = false
	panel.visible = false


func _rebuild_panel() -> void:
	for c in panel.get_children():
		panel.remove_child(c)
		c.free()
	var loc: Dictionary = game._location(selected_loc_id)
	if loc.is_empty():
		return

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	# Header: nome + chiudi
	var header := HBoxContainer.new()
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


# --- UI del distributore (riusata dal prototipo a card) --------------------

func _build_machine_ui(vbox: VBoxContainer, loc: Dictionary, m: Dictionary) -> void:
	var prod := GameData.product_by_id(m["product_id"])
	var lid: String = loc["id"]

	# Selettore prodotto
	var prod_row := HBoxContainer.new()
	prod_row.add_child(_label("Prodotto:", 14))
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
	prod_opt.select(_product_index(m["product_id"]))
	prod_opt.item_selected.connect(func(idx: int) -> void:
		game.set_product(lid, GameData.PRODUCTS[idx]["id"])
	)
	prod_row.add_child(prod_opt)
	vbox.add_child(prod_row)

	# Scorte
	var stock_row := HBoxContainer.new()
	stock_row.add_theme_constant_override("separation", 8)
	stock_row.add_child(_label("Scorte:", 14))
	var stock_bar := ProgressBar.new()
	stock_bar.min_value = 0
	stock_bar.max_value = GameData.MACHINE_CAPACITY
	stock_bar.value = int(m["stock"])
	stock_bar.show_percentage = false
	stock_bar.custom_minimum_size = Vector2(200, 16)
	stock_row.add_child(stock_bar)
	stock_row.add_child(_label("%d/%d" % [int(m["stock"]), GameData.MACHINE_CAPACITY], 13))
	vbox.add_child(stock_row)

	# Prezzo (slider live, senza rebuild)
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

	# Stato macchina
	var cond_row := HBoxContainer.new()
	cond_row.add_theme_constant_override("separation", 8)
	cond_row.add_child(_label("Stato:", 14))
	var cond_bar := ProgressBar.new()
	cond_bar.min_value = 0
	cond_bar.max_value = 100
	cond_bar.value = float(m["condition"])
	cond_bar.show_percentage = false
	cond_bar.custom_minimum_size = Vector2(200, 16)
	cond_row.add_child(cond_bar)
	var cond_txt := _label("", 13)
	if m["broken"]:
		cond_txt.text = "ROTTA ⚠"
		cond_txt.modulate = Color(1, 0.4, 0.4)
	else:
		cond_txt.text = "%d%%" % int(m["condition"])
	cond_row.add_child(cond_txt)
	vbox.add_child(cond_row)

	# Azioni
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)

	var missing := GameData.MACHINE_CAPACITY - int(m["stock"])
	var restock_cost := float(missing) * float(prod["cost"])
	var restock_btn := Button.new()
	if missing > 0:
		restock_btn.text = "Rifornisci %d (€%.2f)" % [missing, restock_cost]
	else:
		restock_btn.text = "Scorte piene"
	restock_btn.disabled = missing <= 0 or m["broken"] or game.cash < restock_cost
	restock_btn.pressed.connect(game.restock.bind(lid))
	actions.add_child(restock_btn)

	var repair_btn := Button.new()
	repair_btn.text = "Ripara (€%.2f)" % GameData.REPAIR_COST
	repair_btn.visible = bool(m["broken"]) or float(m["condition"]) < 60.0
	repair_btn.disabled = game.cash < GameData.REPAIR_COST
	repair_btn.pressed.connect(game.repair.bind(lid))
	actions.add_child(repair_btn)

	vbox.add_child(actions)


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
		return "3/4 · Clicca sul distributore e premi «Rifornisci»."
	if has_concession:
		return "2/4 · Clicca su un quartiere sbloccato per comprare un distributore (€250)."
	return "1/4 · Per iniziare, scegli il bando della Stazione o l’accordo diretto con la Palestra."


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
