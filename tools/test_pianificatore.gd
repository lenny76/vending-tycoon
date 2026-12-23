extends SceneTree

const Trial := preload("res://src/core/DeliveryTrial.gd")
var failed := 0


func _initialize() -> void:
	var demo := Trial.new()
	demo.advance_to(demo.limit)
	var report := demo.report()
	_check(demo.priority == "" and report["stops"][0]["id"] == "station", "il giro automatico sceglie il picco Stazione")
	_check(report["travel_minutes"] <= demo.limit - demo.start and report["return_slack_minutes"] >= 0, \
			"tempo di guida e scarico entro il turno")
	_check(is_equal_approx(float(report["distance_km"]) * Trial.COST_PER_KM, float(report["travel_cost"])), \
			"costo calcolato sui chilometri")

	var config := {
		"start": 480, "end": 540, "load": 17, "depot": "A",
		"roads": [["A", "B", 8, 24.0], ["B", "C", 32, 30.0]],
		"clients": [
			{"id": "local", "node": "A", "stock": 0, "price": 5.0, "demand": 5},
			{"id": "remote", "node": "C", "stock": 0, "price": 2.0, "demand": 8},
			{"id": "island", "node": "X", "stock": 0, "price": 2.0, "demand": 8},
		],
	}
	var trial := Trial.new(config)
	trial.advance_to(487)
	_check(int(trial.stock["local"]) == 0 and trial.state == "unloading", "cliente sul nodo sede: lo scarico richiede tempo")
	trial.advance_to(trial.limit)
	_check(trial.delivered.get("local") == 17 and trial.cargo == 0, "rispetta inventario e capienza nello scarico")
	config["load"] = 60
	trial = Trial.new(config)
	trial.advance_to(trial.limit)
	_check(trial.reasons["remote"].begins_with("Non c’è tempo") and trial.reasons["island"].begins_with("Nessun collegamento"), \
			"distingue fuori turno e rete scollegata")

	var congestion := {
		"start": 480, "end": 540, "depot": "A", "load": 40,
		"roads": [["A", "B", 10, 4.0]],
		"clients": [{"id": "B", "node": "B", "stock": 0, "price": 3.0, "demand": 5}],
	}
	var free := Trial.new(congestion)
	free.advance_to(free.limit)
	congestion["roads"][0][2] = 27  # stessa lunghezza, stessa strada
	var busy := Trial.new(congestion)
	busy.advance_to(busy.limit)
	_check(free.delivered.has("B") and not busy.delivered.has("B"), "stessi km ma tempi maggiori possono rendere il giro impossibile")
	quit(1 if failed else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		failed += 1
		push_error(message)
