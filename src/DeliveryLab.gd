extends ColorRect

const Trial := preload("res://src/core/DeliveryTrial.gd")
signal closed

var trial := Trial.new()
var running := false
var _remainder := 0.0
var _turbo: CheckButton
var _play: Button
var _finish: Button
var _auto_route: Button
var _board: Control
var _status: Label
var _coverage: Label
var _log: Label
var _rows: Dictionary = {}
var _forecast: Trial

var _mode := "demo"
var _game: Node = null
var _map_layout: Dictionary = {}
var _fallback_reason := ""
var _career_config: Dictionary = {}
var _mode_label: Label
var _title_label: Label
var _intro_label: Label
var _rows_box: VBoxContainer
var _site_ids: Array = []
var _can_draw := true


func setup(game_node: Node, map_layout: Dictionary = {}) -> void:
	_game = game_node
	_map_layout = map_layout
	var result := _try_career_config()
	if result.has("_fallback"):
		_mode = "demo"
		_fallback_reason = String(result.get("_fallback", ""))
		_career_config = {}
	else:
		_mode = "career"
		_fallback_reason = ""
		_career_config = result
	if is_node_ready():
		_apply_mode()


func _ready() -> void:
	color = Color8(17, 25, 34)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(center)
	var margin := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 12)
	center.add_child(margin)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 9)
	margin.add_child(contents)
	scroll.resized.connect(func() -> void:
		contents.custom_minimum_size.x = minf(720.0, scroll.size.x - 42.0))
	contents.custom_minimum_size.x = minf(720.0, get_viewport_rect().size.x - 42.0)
	_title_label = _label("Laboratorio — Un giro al mattino", 23)
	contents.add_child(_title_label)
	_intro_label = _label("", 14)
	contents.add_child(_intro_label)
	_mode_label = _label("", 13)
	_mode_label.modulate = Color8(170, 210, 255)
	contents.add_child(_mode_label)
	_status = _label("", 15)
	contents.add_child(_status)
	_coverage = _label("", 14)
	_coverage.modulate = Color8(250, 204, 117)
	contents.add_child(_coverage)
	_board = Control.new()
	_board.custom_minimum_size.y = 220
	_board.draw.connect(_draw_board)
	_board.resized.connect(_board.queue_redraw)
	contents.add_child(_board)

	var controls := HBoxContainer.new()
	contents.add_child(controls)
	_play = _button("Avvia", _toggle, controls)
	_turbo = CheckButton.new()
	_turbo.text = "3×"
	_turbo.tooltip_text = "Triplica la velocità della simulazione"
	_turbo.custom_minimum_size.y = 44
	controls.add_child(_turbo)
	_finish = _button("Fine mattina", _skip, controls)
	_auto_route = _button("Giro auto", _pick.bind(""), controls)
	_auto_route.tooltip_text = "Lascia che il furgone scelga le soste in base alle vendite recuperabili."
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 6)
	contents.add_child(_rows_box)
	_log = _label("", 13)
	contents.add_child(_log)
	var footer := HBoxContainer.new()
	contents.add_child(footer)
	_button("Ricomincia", _reset, footer)
	_button("Torna al menu", func() -> void: closed.emit(), footer)
	_apply_mode()
	_play.grab_focus()


func _apply_mode() -> void:
	if _mode_label == null:
		return
	running = false
	_remainder = 0.0
	if _mode == "career" and not _career_config.is_empty():
		trial = Trial.new(_career_config)
		_site_ids = []
		for c in _career_config.get("clients", []):
			_site_ids.append(String(c.get("id", "")))
		var hq_name := _career_hq_name()
		_mode_label.text = "Sede: %s • Modalità carriera" % hq_name
		_intro_label.text = "Prova stradale con %d distributori della tua partita. Non cambia la capacità, le priorità o le scorte in carriera." % _site_ids.size()
	else:
		trial = Trial.new()
		_site_ids = []
		for id in Trial.SITES:
			_site_ids.append(String(id))
		_mode_label.text = "Modalità demo"
		var extra := ""
		if not _fallback_reason.is_empty() and _game != null:
			extra = " — " + _fallback_reason
		elif _game == null:
			extra = " — Apri dalla partita per usare la tua sede."
		_intro_label.text = "Un furgone, tre distributori. Il picco alla Stazione è tra le 08:30 e le 09:00. Scegli un distributore sotto la mappa per dargli precedenza alla prossima partenza." + extra
	_can_draw = _compute_can_draw()
	_board.visible = _can_draw
	_board.custom_minimum_size.y = 220 if _can_draw else 0
	_rebuild_rows()
	_refresh_forecast()
	_refresh()


func _career_hq_name() -> String:
	if _game == null:
		return "Sede"
	var sid := ""
	if "hq_site_id" in _game:
		sid = String(_game.hq_site_id)
	# Try to resolve via MapData HQ_SITES_V2 names.
	for site in _default_hq_sites():
		if String(site.get("id", "")) == sid:
			return String(site.get("name", sid))
	return sid if not sid.is_empty() else "Sede"


func _default_hq_sites() -> Array:
	# Static data mirror (avoid hard dependency on class load order issues).
	return [
		{"id": "hq_centro", "name": "Garage centrale"},
		{"id": "hq_quartiere", "name": "Deposito di quartiere"},
		{"id": "hq_periferia", "name": "Capannone periferico"},
	]


func _servable_locations() -> Array:
	var out := []
	if _game == null:
		return out
	for loc in _game.locations:
		if not bool(loc.get("unlocked", false)):
			continue
		var m = loc.get("machine", null)
		if m == null:
			continue
		var c: Dictionary = loc.get("concessione", {})
		if not bool(c.get("attiva", false)) or bool(c.get("scaduta", false)):
			continue
		out.append(loc)
	return out


func _try_career_config() -> Dictionary:
	if _game == null:
		return {"_fallback": "Apri il laboratorio dalla partita per simulare i giri reali."}
	var hq_id := String(_game.hq_site_id)
	if hq_id == "":
		return {"_fallback": "Compra una sede per simulare i giri reali."}
	var servible := _servable_locations()
	if servible.is_empty():
		return {"_fallback": "Nessun distributore servibile: piazza e rifornisci almeno una macchina."}
	if not ResourceLoader.exists("res://src/core/RoutePlanner.gd"):
		return {"_fallback": "Pianificatore percorso non disponibile (RoutePlanner mancante)."}
	var rp_script = load("res://src/core/RoutePlanner.gd")
	if rp_script == null:
		return {"_fallback": "Pianificatore percorso non disponibile."}
	var method_names := []
	for m in rp_script.get_script_method_list():
		method_names.append(String(m.get("name", "")))
	var layout := _map_layout
	if layout.is_empty():
		layout = MapData.layout_for_seed(int(_game.seed), int(_game.world_version))
	var cfg: Variant = {}
	if "build_config" in method_names:
		cfg = rp_script.call("build_config", layout, _game, {})
	elif "build_delivery_config" in method_names:
		cfg = rp_script.call("build_delivery_config", layout, _game, {})
	else:
		return {"_fallback": "Pianificatore percorso non compatibile."}
	if not (cfg is Dictionary):
		return {"_fallback": "Impossibile costruire il percorso reale con i dati attuali."}
	var cfgd: Dictionary = cfg
	if cfgd.has("error"):
		return {"_fallback": String(cfgd["error"])}
	if cfgd.is_empty():
		return {"_fallback": "Impossibile costruire il percorso reale con i dati attuali."}
	var clients: Array = cfgd.get("clients", [])
	if clients.is_empty():
		return {"_fallback": "Nessun distributore servibile per il giro reale."}
	return cfgd


# Coordinate normalizzate [0,1] dei nodi per la board: POINTS fissi in demo,
# geometria reale della mappa (chiave "points" del RoutePlanner) in carriera.
func _board_point_map() -> Dictionary:
	if _mode == "career" and _career_config.has("points"):
		var raw: Dictionary = _career_config["points"]
		if raw.is_empty():
			return Trial.POINTS
		var min_x := INF
		var min_y := INF
		var max_x := -INF
		var max_y := -INF
		for p in raw.values():
			if not (p is Vector2):
				continue
			min_x = minf(min_x, p.x)
			min_y = minf(min_y, p.y)
			max_x = maxf(max_x, p.x)
			max_y = maxf(max_y, p.y)
		if not is_finite(min_x) or not is_finite(min_y):
			return Trial.POINTS
		var span_x := maxf(1.0, max_x - min_x)
		var span_y := maxf(1.0, max_y - min_y)
		var scale := minf(0.94 / span_x, 0.86 / span_y)
		var ox := (1.0 - span_x * scale) * 0.5
		var oy := (1.0 - span_y * scale) * 0.5
		var out := {}
		for id in raw:
			var v: Vector2 = raw[id]
			out[String(id)] = Vector2(ox + (v.x - min_x) * scale, oy + (v.y - min_y) * scale)
		return out
	return Trial.POINTS


func _compute_can_draw() -> bool:
	var points: Dictionary = _board_point_map()
	if not points.has(trial.depot):
		return false
	for id in trial.clients.keys():
		var node := String(trial.clients[id].get("node", id))
		if not points.has(node):
			return false
	# In modalità reale il grafo tile ha migliaia di archi: basta che i
	# nodi di sede/clienti siano noti, il disegno mostra solo il giro attivo.
	if _mode == "career":
		return true
	for road in trial.roads:
		if road is Array and (road as Array).size() >= 2:
			var a := String((road as Array)[0])
			var b := String((road as Array)[1])
			if not points.has(a) or not points.has(b):
				return false
	return true


func _rebuild_rows() -> void:
	for child in _rows_box.get_children():
		child.queue_free()
	_rows.clear()
	for id in _site_ids:
		var row := HBoxContainer.new()
		_rows_box.add_child(row)
		var pick := _button(_site_name(id), _pick.bind(id), row)
		pick.toggle_mode = true
		pick.custom_minimum_size.x = 98
		var info := _label("", 13)
		info.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(info)
		_rows[id] = [pick, info]


func _site_name(id: String) -> String:
	if trial.clients.has(id):
		return String(trial.clients[id].get("name", id))
	return String(Trial.NAMES.get(id, id))


func _process(delta: float) -> void:
	if not running:
		return
	_remainder += delta * (9.0 if _turbo.button_pressed else 3.0)
	var minutes := floori(_remainder)
	if minutes > 0:
		_remainder -= minutes
		trial.advance_to(trial.minute + minutes)
		if trial.minute == trial.limit:
			running = false
		_refresh()
	else:
		_board.queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and running:
		running = false
		_refresh()


func _toggle() -> void:
	running = not running
	_refresh()


func _skip() -> void:
	running = false
	_remainder = 0.0
	trial.advance_to(trial.limit)
	_refresh()


func _reset() -> void:
	running = false
	_remainder = 0.0
	if _mode == "career" and not _career_config.is_empty():
		trial = Trial.new(_career_config)
	else:
		trial = Trial.new()
	_refresh_forecast()
	_refresh()


func _pick(id: String) -> void:
	trial.set_priority(id)
	if trial.minute == trial.start:
		_refresh_forecast()
	_refresh()


func _refresh() -> void:
	var ended := trial.minute == trial.limit
	var status := "In pausa"
	if ended:
		status = "Mattina conclusa"
	elif running:
		status = "In corso"
	var priority: String = _site_name(trial.priority) if not String(trial.priority).is_empty() else "automatica"
	_status.text = "%s — %s — Carico: %d/%d — Priorità: %s\nIncassi €%.2f — Scorte €%.2f — Viaggio €%.2f — Saldo €%.2f" % [
		Trial.clock(trial.minute), status, trial.cargo, trial.capacity, priority,
		trial.revenue, trial.supply_cost, trial.travel_cost, trial.revenue - trial.supply_cost - trial.travel_cost,
	]
	_coverage.text = "%.1f km assegnati — %d min di guida finora" % [trial.distance_km, trial.travel_minutes]
	if trial.state == "done":
		_coverage.text = "Rientro %s — %.1f km — %d min di margine" % [
			Trial.clock(trial.return_at), trial.distance_km, trial.limit - trial.return_at,
		]
	elif trial.minute == trial.start:
		var names := PackedStringArray()
		if _forecast != null:
			for stop in _forecast.stops:
				names.append(String(stop.get("name", "")))
		var names_text := " → ".join(names) if not names.is_empty() else "nessuna fermata utile"
		_coverage.text = "Previsione: %d/%d tappe — %.1f km — %d min di margine\n%s" % [
			names.size(), trial.clients.size(), (_forecast.distance_km if _forecast != null else 0.0), (trial.limit - _forecast.return_at) if _forecast != null else 0, names_text,
		]
	_play.text = "Pausa" if running else ("Avvia" if trial.minute == trial.start else "Riprendi")
	_play.disabled = ended
	_finish.disabled = ended
	_auto_route.disabled = trial.priority.is_empty() or trial.state in ["returning", "done"]
	for id in _site_ids:
		if not _rows.has(id):
			continue
		var button: Button = _rows[id][0]
		button.text = _site_name(id)
		button.set_pressed_no_signal(trial.priority == id)
		button.disabled = ended or trial.delivered.has(id) or trial.state in ["returning", "done"]
		var info: Label = _rows[id][1]
		var stock_v: int = int(trial.stock.get(id, 0))
		var sold_v: int = int(trial.sold.get(id, 0))
		var lost_v: int = int(trial.lost.get(id, 0))
		info.text = "Scorte %d — Vendute %d — Perse %d" % [stock_v, sold_v, lost_v]
		if trial.delivered.has(id):
			info.text += "\nConsegnate %d" % int(trial.delivered[id])
		if trial.reasons.has(id):
			info.text += "\n" + String(trial.reasons[id])
	var lines := trial.events.slice(maxi(0, trial.events.size() - 3))
	_log.text = "\n".join(lines) if not lines.is_empty() else "Il furgone è pronto in sede."
	if not _can_draw:
		_log.text += "\nMappa non disponibile per questo percorso: visualizzazione solo testuale."
	_board.queue_redraw()


func _draw_board() -> void:
	if not _can_draw:
		return
	var s := _board.size
	var points := _board_point_map()
	_board.draw_rect(Rect2(Vector2.ZERO, s), Color8(42, 72, 66))
	if _mode == "demo":
		_board.draw_rect(Rect2(s.x * 0.45, 0, s.x * 0.13, s.y), Color8(49, 102, 139))
		for edge in trial.roads:
			if not (edge is Array) or (edge as Array).size() < 2:
				continue
			var a_id := String(edge[0])
			var b_id := String(edge[1])
			if not points.has(a_id) or not points.has(b_id):
				continue
			var a: Vector2 = (points[a_id] as Vector2) * s
			var b: Vector2 = (points[b_id] as Vector2) * s
			_board.draw_line(a, b, Color8(32, 38, 48), 13, true)
			_board.draw_line(a, b, Color8(132, 140, 151), 1, true)
	var active: Array = trial.route if trial.state in ["driving", "returning"] else []
	if trial.minute == trial.start and _forecast != null and not _forecast.stops.is_empty():
		var first_stop: Dictionary = _forecast.stops[0]
		active = first_stop.get("route", [])
	for leg in active:
		if not (leg is Array) or (leg as Array).size() < 2:
			continue
		var la := String(leg[0])
		var lb := String(leg[1])
		if not points.has(la) or not points.has(lb):
			continue
		_board.draw_line((points[la] as Vector2) * s, (points[lb] as Vector2) * s, Color8(255, 202, 97), 3, true)
	var draw_ids: Array = [trial.depot]
	for id in _site_ids:
		var node := String(trial.clients[id].get("node", id)) if trial.clients.has(id) else String(id)
		if not draw_ids.has(node):
			draw_ids.append(node)
	for node_id in draw_ids:
		var nid := String(node_id)
		if not points.has(nid):
			continue
		var p: Vector2 = (points[nid] as Vector2) * s
		_board.draw_rect(Rect2(p - Vector2(11, 10), Vector2(22, 20)), Color8(22, 31, 42))
		var is_priority := false
		# highlight if this node corresponds to selected priority
		if trial.clients.has(trial.priority):
			is_priority = String(trial.clients[trial.priority].get("node", trial.priority)) == nid
		elif String(trial.priority) == nid:
			is_priority = true
		var fill := Color8(242, 188, 95) if is_priority else Color8(166, 209, 195)
		_board.draw_rect(Rect2(p - Vector2(9, 8), Vector2(18, 12)), fill)
		var font := get_theme_default_font()
		var title := _label_for_node(nid)
		var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var label_x := clampf(p.x - width * 0.5, 2.0, s.x - width - 2.0)
		_board.draw_string(font, Vector2(label_x, p.y - 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	var truck := _safe_truck_position(_remainder) * s
	_board.draw_rect(Rect2(truck - Vector2(8, 5), Vector2(16, 10)), Color8(248, 248, 236))
	_board.draw_rect(Rect2(truck + Vector2(2, -3), Vector2(5, 6)), Color8(57, 134, 185))


func _label_for_node(node_id: String) -> String:
	# Prefer client name matching node.
	for id in _site_ids:
		if trial.clients.has(id) and String(trial.clients[id].get("node", id)) == node_id:
			return _site_name(id)
	if Trial.NAMES.has(node_id):
		return String(Trial.NAMES[node_id])
	if node_id == trial.depot:
		return "Sede"
	return node_id


func _safe_truck_position(fraction: float) -> Vector2:
	if not _can_draw:
		return Vector2(0.5, 0.5)
	var points := _board_point_map()
	if trial.state in ["driving", "returning"]:
		var elapsed := float(trial.minute - trial.driving_since) + clampf(fraction, 0.0, 1.0)
		for leg in trial.route:
			var duration := maxf(0.001, float(leg[2]))
			if elapsed <= duration:
				var a: Variant = points.get(String(leg[0]), null)
				var b: Variant = points.get(String(leg[1]), null)
				if a == null or b == null:
					return Vector2(0.5, 0.5)
				return (a as Vector2).lerp(b as Vector2, elapsed / duration)
			elapsed -= duration
		var dest: Variant = points.get(String(trial.destination), null)
		return dest if dest != null else Vector2(0.5, 0.5)
	var cur: Variant = points.get(String(trial.current), null)
	if cur == null:
		cur = points.get(String(trial.depot), null)
	return cur if cur != null else Vector2(0.5, 0.5)


func _refresh_forecast() -> void:
	if _mode == "career" and not _career_config.is_empty():
		var cfg := _career_config.duplicate(true)
		cfg["priority"] = trial.priority
		_forecast = Trial.new(cfg)
	else:
		_forecast = Trial.new({"priority": trial.priority})
	_forecast.advance_to(_forecast.limit)


func _button(title: String, action: Callable, parent: Control) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 44
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	return label
