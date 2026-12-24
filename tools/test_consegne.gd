extends SceneTree

const Trial := preload("res://src/core/DeliveryTrial.gd")
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fast := Trial.new()
	fast.advance_to(Trial.END)
	var stepped := Trial.new()
	for m in range(Trial.START, Trial.END + 1):
		stepped.advance_to(m)
	_check(fast.report() == stepped.report(), \
			"avanzamento rapido e a minuti: stessi eventi e bilancio")
	_check(fast.state == "done" and fast.current == Trial.DEPOT, "rientro entro il turno")
	_check(fast.cargo >= 0 and not fast.reasons.is_empty(), "carico rispettato e consegna incompleta motivata")

	var gym_first := Trial.new()
	gym_first.set_priority("gym")
	gym_first.advance_to(Trial.END)
	_check(int(fast.lost["station"]) < int(gym_first.lost["station"]), "la priorità Stazione riduce le vendite perse al picco")

	var changed := Trial.new()
	changed.advance_to(Trial.START + 5)
	var pos := changed.truck_position(0.5)
	_check(pos != Trial.POINTS[Trial.DEPOT] and pos != Trial.POINTS["station"], "posizione del furgone sul percorso")
	changed.set_priority("gym")
	_check(changed.destination == "station", "la priorità non annulla la tappa in corso")
	changed.advance_to(Trial.END)
	_check(changed.delivered.has("gym") and not fast.delivered.has("gym"), "la nuova priorità modifica la tappa successiva")

	quit(1 if failed else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		failed += 1
		push_error(message)
