extends SceneTree

const Trial := preload("res://src/core/DeliveryTrial.gd")
const MAX_FILE_BYTES := 262144


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--help" in args:
		print("Godot --headless --path . --script tools/simula_consegne.gd -- [--scenario FILE] [--baseline FILE|demo] [--output FILE]")
		quit()
		return
	var scenario_path := ""
	var baseline_path := ""
	var output_path := ""
	var i := 0
	while i < args.size():
		var opt := args[i]
		if opt not in ["--scenario", "--baseline", "--output"] or i + 1 >= args.size() or args[i + 1].begins_with("--"):
			printerr("Argomento non valido: ", opt, " (usa --help)")
			quit(2)
			return
		if opt == "--scenario":
			scenario_path = args[i + 1]
		elif opt == "--baseline":
			baseline_path = args[i + 1]
		else:
			output_path = args[i + 1]
		i += 2
	var scenario := _read_scenario(scenario_path)
	if scenario.has("error"):
		printerr(scenario["error"])
		quit(2)
		return
	var result := _run(scenario)
	if not baseline_path.is_empty():
		var baseline := {} if baseline_path == "demo" else _read_scenario(baseline_path)
		if baseline.has("error"):
			printerr(baseline["error"])
			quit(2)
			return
		var before := _run(baseline)
		result = {"scenario": result, "baseline": before, "delta": _compare(before, result)}
	var text := JSON.stringify(result, "\t")
	if output_path.is_empty():
		print(text)
	else:
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file == null:
			printerr("Impossibile scrivere: ", output_path)
			quit(2)
			return
		file.store_string(text + "\n")
		file.flush()
		if file.get_error() != OK:
			printerr("Errore di scrittura: ", output_path)
			quit(2)
			return
	quit()


static func _run(scenario: Dictionary) -> Dictionary:
	var trial := Trial.new(scenario)
	trial.advance_to(trial.limit)
	return trial.report()


static func _compare(before: Dictionary, after: Dictionary) -> Dictionary:
	var existing := {}
	for id in before["clients"]:
		if after["clients"].has(id):
			var b: Dictionary = before["clients"][id]
			var a: Dictionary = after["clients"][id]
			existing[id] = {"lost_delta": int(a["lost"]) - int(b["lost"]),
				"delivered_delta": int(a["delivered"]) - int(b["delivered"])}
	return {
		"net": snappedf(float(after["net"]) - float(before["net"]), 0.01),
		"distance_km": snappedf(float(after["distance_km"]) - float(before["distance_km"]), 0.01),
		"return_slack_minutes": int(after["return_slack_minutes"]) - int(before["return_slack_minutes"]),
		"existing_clients": existing,
	}


static func _read_scenario(path: String) -> Dictionary:
	if path.is_empty():
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"error": "Scenario non leggibile: " + path}
	if f.get_length() > MAX_FILE_BYTES:
		return {"error": "Scenario troppo grande: " + path}
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK or not json.data is Dictionary:
		return {"error": "Lo scenario deve essere un oggetto JSON: " + path}
	var config: Dictionary = json.data
	var error := _validate(config)
	return config if error.is_empty() else {"error": "%s: %s" % [path, error]}


static func _validate(c: Dictionary) -> String:
	var start = c.get("start", Trial.START)
	var end = c.get("end", Trial.END)
	var depot = c.get("depot", Trial.DEPOT)
	if not _integer(start, 0, 1439) or not _integer(end, 1, 1440) or int(end) <= int(start):
		return "'start' e 'end' devono essere minuti della giornata, in ordine."
	if not _integer(c.get("load", Trial.LOAD), 0, 10000) or not _id(depot):
		return "Carico o nodo sede non validi."
	var stock_cap := Trial.MAX_STOCK
	if c.has("max_stock"):
		if not _integer(c["max_stock"], 1, 10000):
			return "'max_stock' non valido."
		stock_cap = int(c["max_stock"])
	if c.has("roads"):
		if not c["roads"] is Array or c["roads"].size() > 256:
			return "'roads' deve essere una lista di massimo 256 tratti."
		for road in c["roads"]:
			if not road is Array or road.size() not in [3, 4] or not _id(road[0]) or not _id(road[1]) \
					or road[0] == road[1] or not _integer(road[2], 1, 1440):
				return "Ogni strada deve essere [nodoA, nodoB, minuti, km opzionali]."
			if road.size() == 4 and not _number(road[3], 0.01, 1000.0):
				return "I chilometri di una strada devono essere positivi."
	var ids := {}
	if c.has("clients"):
		if not c["clients"] is Array or c["clients"].size() > 32:
			return "'clients' deve essere una lista di massimo 32 clienti."
		for client in c["clients"]:
			if not client is Dictionary or not _id(client.get("id")) or not _id(client.get("node")):
				return "Ogni cliente richiede 'id' e 'node'."
			var id: String = client["id"]
			if ids.has(id):
				return "ID cliente duplicato: " + id
			ids[id] = true
			if not _id(client.get("name", id)) or not _integer(client.get("stock"), 0, stock_cap) \
					or not _number(client.get("price"), 0.0, 1000.0) or not _integer(client.get("demand"), 0, 1000):
				return "Scorte, prezzo, domanda (ogni 15 min) o nome non validi per " + id
			var peak = client.get("peak", {})
			if not peak is Dictionary:
				return "Picco non valido per " + id
			if not peak.is_empty() and (not _integer(peak.get("from"), 0, 1440)
					or not _integer(peak.get("to"), 0, 1440) or int(peak["from"]) > int(peak["to"])
					or not _integer(peak.get("demand"), 0, 1000)):
				return "Il picco richiede 'from', 'to' e 'demand' validi per " + id
	else:
		for id in Trial.SITES:
			ids[id] = true
	var priority = c.get("priority", "")
	if not priority is String or (not priority.is_empty() and not ids.has(priority)):
		return "'priority' deve essere vuoto o indicare un cliente esistente."
	return ""


static func _id(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= 64


static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= low and float(value) <= high


static func _integer(value: Variant, low: int, high: int) -> bool:
	return _number(value, low, high) and float(value) == floorf(float(value))
