extends SceneTree

var save_path := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	save_path = "user://test_carriera_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	SaveSystem.save_path = save_path
	var game = root.get_node("Game")
	if game.start_new_game() != OK:
		_finish("Impossibile iniziare la partita.")
		return
	game.sign_agreement("gym")
	game.buy_machine("gym")
	game.set_product("gym", "energy")
	while game.day < 120 and game.career_result == "active":
		_expand(game)
		_maintain(game)
		game.advance_day()
		if game.goal_days == 1 and game.load_saved_game() != OK:
			_finish("Impossibile riprendere la carriera durante gli obiettivi.")
			return
	if game.career_result != "won" or game.goal_days != 3:
		_finish("Nessuna vittoria entro 120 giorni (reputazione %.2f, serie %d)." % [game.reputation, game.goal_days])
		return
	print("OK: vittoria al giorno %d con €%.2f in cassa, partendo con i soli €600 iniziali." % [game.day, game.cash])
	var victory_day: int = game.day
	if game.load_saved_game() != OK or game.career_result != "won":
		_finish("Il finale di vittoria non viene ripristinato dal salvataggio.")
		return
	game.advance_day()
	if game.day != victory_day:
		_finish("Il giorno è avanzato prima della scelta di continuare.")
		return
	game.continue_career()
	game.advance_day()
	if game.load_saved_game() != OK or game.career_result != "sandbox" or game.day != victory_day + 1:
		_finish("La gestione libera dopo la vittoria non è persistita.")
		return

	if game.start_new_game() != OK or game.career_result != "active" or game.goal_days != 0:
		_finish("Una nuova partita non azzera gli obiettivi.")
		return
	game.cash = 0.0
	game.advance_day()
	var defeat_day: int = game.day
	if game.load_saved_game() != OK or game.career_result != "lost":
		_finish("La sconfitta non viene rilevata o ripristinata.")
		return
	game.continue_career()
	game.advance_day()
	if game.day != defeat_day or game.career_result != "lost":
		_finish("La sconfitta non deve permettere di continuare a simulare.")
		return
	print("OK: vittoria, gestione libera, nuova partita e sconfitta mantengono lo stato dopo il caricamento.")
	_finish("")


func _expand(game: Node) -> void:
	if not game._location("station")["unlocked"]:
		var rent: float = game.rival_bid("station")
		if game.cash >= rent + 420.0:
			game.submit_bid("station", rent)
			game.buy_machine("station")
			game.set_product("station", "coffee")
	if not game._location("office")["unlocked"] and game.cash >= 900.0:
		game.sign_agreement("office")
		game.buy_machine("office")
		game.set_product("office", "coffee")


func _maintain(game: Node) -> void:
	for loc in game.locations:
		if not loc["unlocked"] or loc["machine"] == null:
			continue
		var id: String = loc["id"]
		if loc["concessione"]["scaduta"]:
			game.renew_concession(id)
		if loc["machine"]["broken"]:
			game.repair(id)
		if int(loc["machine"]["stock"]) == 0:
			game.restock(id)


func _finish(failure: String) -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		var path := save_path + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if failure.is_empty():
		quit()
	else:
		push_error(failure)
		quit(1)
