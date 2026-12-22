extends Control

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

# Pannello di dettaglio
var panel_backdrop: ColorRect
var panel: PanelContainer
var selected_loc_id := ""


func _ready() -> void:
	game = get_node("/root/Game")
	# Demo per screenshot/test: piazza e rifornisci un distributore alla Stazione.
	if not OS.get_environment("VT_DEMO").is_empty():
		game.buy_machine("station")
		game.restock("station")
	_build_world()
	_build_hud()
	_build_panel()
	game.changed.connect(_on_changed)
	_refresh()


# --- Mondo ------------------------------------------------------------------

func _build_world() -> void:
	city_map = preload("res://src/map/CityMap.gd").new()
	city_map.machine_clicked.connect(_on_machine_clicked)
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
	top.add_child(top_h)

	cash_label = _label("", 20)
	day_label = _label("", 20)
	rep_label = _label("", 20)
	top_h.add_child(cash_label)
	top_h.add_child(day_label)
	top_h.add_child(rep_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(spacer)

	var next_day := Button.new()
	next_day.text = "Avanza giorno  ▶"
	next_day.add_theme_font_size_override("font_size", 15)
	next_day.pressed.connect(game.advance_day)
	top_h.add_child(next_day)

	# Registro eventi (in basso)
	var log_panel := PanelContainer.new()
	log_panel.anchor_left = 0.0
	log_panel.anchor_top = 1.0
	log_panel.anchor_right = 1.0
	log_panel.anchor_bottom = 1.0
	log_panel.offset_left = 8.0
	log_panel.offset_top = -78.0
	log_panel.offset_right = -8.0
	log_panel.offset_bottom = -8.0
	log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_panel)

	log_label = RichTextLabel.new()
	log_label.scroll_following = true
	log_label.selection_enabled = false
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_label.add_theme_font_size_override("normal_font_size", 13)
	log_panel.add_child(log_label)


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

	# Info locazione
	var info := _label("Transito: %d/giorno   ·   Affitto: €%.2f/giorno" \
			% [int(loc["traffic"]), float(loc["rent"])], 13)
	info.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(info)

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
	for i in range(GameData.PRODUCTS.size()):
		prod_opt.add_item(str(GameData.PRODUCTS[i]["name"]), i)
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
		m["price"] = v
		price_txt.text = "€%.2f" % v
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


# --- Refresh ----------------------------------------------------------------

func _on_changed() -> void:
	_refresh()
	if panel.visible and selected_loc_id != "":
		_rebuild_panel()


func _refresh() -> void:
	cash_label.text = "💶 €%.2f" % game.cash
	day_label.text = "📅 Giorno %d" % game.day
	rep_label.text = "⭐ %d/100" % int(game.reputation)

	var txt := ""
	for line in game.log_lines:
		txt += line + "\n"
	log_label.text = txt

	city_map.queue_redraw()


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
	var img := get_viewport().get_texture().get_image()
	var path: String = OS.get_environment("VT_SHOT_PATH")
	if path.is_empty():
		path = OS.get_user_data_dir() + "/vending_shot.png"
	img.save_png(path)
	get_tree().quit()


func _product_index(product_id: String) -> int:
	for i in range(GameData.PRODUCTS.size()):
		if GameData.PRODUCTS[i]["id"] == product_id:
			return i
	return 0