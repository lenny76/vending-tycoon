extends SceneTree

# Verifica che il giro automatico usi la sede acquistata, le strade della
# mappa e la capienza dei veicoli, e che i costi entrino nel bilancio.
const Rules := preload("res://src/core/CareerRules.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game = root.get_node("Game")
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_auto_%d.json" % OS.get_process_id()
	if game.start_new_game(12345) != OK:
		_check(false, "nuova partita avviata")
		_finish(original)
		return
	_check(game.world_version == 2, "partita sulla città espansa")
	_check(game.delivery_config().has("error"), "senza sede nessun giro automatico")

	game.cash = 2000.0
	game.buy_hq("hq_centro")
	_check(game.delivery_config().has("error"), "senza distributori nessun giro automatico")
	_check(RoutePlanner.vehicle_capacity("hq_centro") == GameData.VEHICLE_CAPACITY, "capienza di un veicolo")

	game.sign_agreement("gym")
	game.buy_machine("gym")
	game.set_product("gym", "coffee")
	var config: Dictionary = game.delivery_config()
	_check(not config.has("error"), "config costruito da sede e distributore reali")
	if not config.has("error"):
		_check(String(config["depot"]) == "hq_centro", "il furgone parte dalla sede acquistata")
		_check(int(config["load"]) == GameData.VEHICLE_CAPACITY, "la capienza segue i posti veicolo")
		var report: Dictionary = game.simulate_delivery()
		_check(not report.has("error") and not report["stops"].is_empty(), "il giro raggiunge il distributore")
		_check(float(report["travel_cost"]) > 0.0, "il percorso ha un costo chilometrico")
		var expected_stock := int(report["stops"][0]["units"])
		var cash_before: float = float(game.cash)
		var stock_before := int(game._location("gym")["machine"]["stock"])
		game.advance_day()
		_check(int(game._location("gym")["machine"]["stock"]) > stock_before, \
				"il distributore è stato rifornito dal furgone")
		_check(int(game._location("gym")["machine"]["stock"]) <= mini(GameData.MACHINE_CAPACITY, stock_before + expected_stock), \
				"le unità consegnate rispettano il tetto del simulatore")
		_check(game.cash < cash_before, "scorte e carburante sono addebitati")
		_check(game.hq_delivery_cost_7d() > 0.0, "il carburante entra nel costo operativo della sede")
		var expected_margin: float = -game.hq_cost_7d() - game.hq_delivery_cost_7d()
		for loc in game.locations:
			expected_margin += float(game.location_finances(String(loc["id"]))["net"])
		_check(is_equal_approx(float(Rules.objectives(game)["margin"]), expected_margin), \
				"il margine include mantenimento e consegne")
		var line_found := false
		for line in game.log_lines:
			if line.contains("Consegna automatica a Palestra"):
				line_found = true
		_check(line_found, "il log riporta la consegna")

	# Vendere la sede ferma i giri automatici; i distributori restano attivi.
	game.cash = 1000.0
	game.sell_hq("hq_centro")
	_check(game.delivery_config().has("error"), "senza sede i giri si fermano")
	var deliveries_before := 0
	for line in game.log_lines:
		if line.contains("Consegna automatica"):
			deliveries_before += 1
	var stock_cost_before := float(game.location_finances("gym")["stock_cost"])
	game.advance_day()
	var deliveries_after := 0
	for line in game.log_lines:
		if line.contains("Consegna automatica"):
			deliveries_after += 1
	_check(deliveries_after == deliveries_before \
			and is_equal_approx(float(game.location_finances("gym")["stock_cost"]), stock_cost_before), \
			"nessun rifornimento automatico dopo la vendita")

	_finish(original)


func _finish(original: String) -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var path := SaveSystem.save_path + String(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveSystem.save_path = original
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		_failures += 1
		push_error(message)
