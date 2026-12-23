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
	contents.add_child(_label("Laboratorio · Un giro al mattino", 23))
	contents.add_child(_label("Un furgone, tre distributori. Il picco alla Stazione è tra le 08:30 e le 09:00. Scegli un distributore sotto la mappa per dargli precedenza alla prossima partenza.", 14))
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
	for id in Trial.SITES:
		var row := HBoxContainer.new()
		contents.add_child(row)
		var pick := _button(Trial.NAMES[id], _pick.bind(id), row)
		pick.toggle_mode = true
		pick.custom_minimum_size.x = 98
		var info := _label("", 13)
		info.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(info)
		_rows[id] = [pick, info]
	_log = _label("", 13)
	contents.add_child(_log)
	var footer := HBoxContainer.new()
	contents.add_child(footer)
	_button("Ricomincia", _reset, footer)
	_button("Torna al menu", func() -> void: closed.emit(), footer)
	_refresh_forecast()
	_refresh()
	_play.grab_focus()


func _process(delta: float) -> void:
	if not running:
		return
	_remainder += delta * (9.0 if _turbo.button_pressed else 3.0)
	var minutes := floori(_remainder)
	if minutes > 0:
		_remainder -= minutes
		trial.advance_to(trial.minute + minutes)
		if trial.minute == Trial.END:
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
	trial.advance_to(Trial.END)
	_refresh()


func _reset() -> void:
	running = false
	_remainder = 0.0
	trial = Trial.new()
	_refresh_forecast()
	_refresh()


func _pick(id: String) -> void:
	trial.set_priority(id)
	if trial.minute == Trial.START:
		_refresh_forecast()
	_refresh()


func _refresh() -> void:
	var ended := trial.minute == Trial.END
	var status := "In pausa"
	if ended:
		status = "Mattina conclusa"
	elif running:
		status = "In corso"
	var priority: String = Trial.NAMES.get(trial.priority, "automatica")
	_status.text = "%s · %s · Carico: %d/%d · Priorità: %s\nIncassi €%.2f · Scorte €%.2f · Viaggio €%.2f · Saldo €%.2f" % [
		Trial.clock(trial.minute), status, trial.cargo, Trial.LOAD, priority,
		trial.revenue, trial.supply_cost, trial.travel_cost, trial.revenue - trial.supply_cost - trial.travel_cost,
	]
	_coverage.text = "%.1f km assegnati · %d min di guida finora" % [trial.distance_km, trial.travel_minutes]
	if trial.state == "done":
		_coverage.text = "Rientro %s · %.1f km · %d min di margine" % [
			Trial.clock(trial.return_at), trial.distance_km, Trial.END - trial.return_at,
		]
	elif trial.minute == Trial.START:
		var names := PackedStringArray()
		for stop in _forecast.stops:
			names.append(stop["name"])
		_coverage.text = "Previsione: %d/%d tappe · %.1f km · %d min di margine\n%s" % [
			names.size(), trial.clients.size(), _forecast.distance_km, Trial.END - _forecast.return_at, " → ".join(names),
		]
	_play.text = "Pausa" if running else ("Avvia" if trial.minute == Trial.START else "Riprendi")
	_play.disabled = ended
	_finish.disabled = ended
	_auto_route.disabled = trial.priority.is_empty() or trial.state in ["returning", "done"]
	for id in Trial.SITES:
		var button: Button = _rows[id][0]
		button.set_pressed_no_signal(trial.priority == id)
		button.disabled = ended or trial.delivered.has(id) or trial.state in ["returning", "done"]
		var info: Label = _rows[id][1]
		info.text = "Scorte %d · Vendute %d · Perse %d" % [trial.stock[id], trial.sold[id], trial.lost[id]]
		if trial.delivered.has(id):
			info.text += "\nConsegnate %d" % trial.delivered[id]
		if trial.reasons.has(id):
			info.text += "\n" + String(trial.reasons[id])
	var lines := trial.events.slice(maxi(0, trial.events.size() - 3))
	_log.text = "\n".join(lines) if not lines.is_empty() else "Il furgone è pronto in sede."
	_board.queue_redraw()


func _draw_board() -> void:
	var s := _board.size
	_board.draw_rect(Rect2(Vector2.ZERO, s), Color8(42, 72, 66))
	_board.draw_rect(Rect2(s.x * 0.45, 0, s.x * 0.13, s.y), Color8(49, 102, 139))
	for edge in Trial.ROADS:
		var a: Vector2 = Trial.POINTS[edge[0]] * s
		var b: Vector2 = Trial.POINTS[edge[1]] * s
		_board.draw_line(a, b, Color8(32, 38, 48), 13, true)
		_board.draw_line(a, b, Color8(132, 140, 151), 1, true)
	var active: Array = trial.route if trial.state in ["driving", "returning"] else []
	if trial.minute == Trial.START and _forecast != null and not _forecast.stops.is_empty():
		active = _forecast.stops[0]["route"]
	for leg in active:
		_board.draw_line(Trial.POINTS[leg[0]] * s, Trial.POINTS[leg[1]] * s, Color8(255, 202, 97), 3, true)
	for id in Trial.NAMES:
		var p: Vector2 = Trial.POINTS[id] * s
		_board.draw_rect(Rect2(p - Vector2(11, 10), Vector2(22, 20)), Color8(22, 31, 42))
		var fill := Color8(242, 188, 95) if trial.priority == id else Color8(166, 209, 195)
		_board.draw_rect(Rect2(p - Vector2(9, 8), Vector2(18, 12)), fill)
		var font := get_theme_default_font()
		var title: String = Trial.NAMES[id]
		var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var label_x := clampf(p.x - width * 0.5, 2.0, s.x - width - 2.0)
		_board.draw_string(font, Vector2(label_x, p.y - 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	var truck := trial.truck_position(_remainder) * s
	_board.draw_rect(Rect2(truck - Vector2(8, 5), Vector2(16, 10)), Color8(248, 248, 236))
	_board.draw_rect(Rect2(truck + Vector2(2, -3), Vector2(5, 6)), Color8(57, 134, 185))


func _refresh_forecast() -> void:
	_forecast = Trial.new({"priority": trial.priority})
	_forecast.advance_to(Trial.END)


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
