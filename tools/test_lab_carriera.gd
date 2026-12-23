extends SceneTree

# Il laboratorio usa sede, distributori e strade della partita reale
# quando c'è una sede acquistata, e ricade sulla demo senza errori.
const Lab := preload("res://src/DeliveryLab.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game = root.get_node("Game")
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_lab_carriera_%d.json" % OS.get_process_id()
	if game.start_new_game(12345) != OK:
		_check(false, "nuova partita avviata")
		_finish(original)
		return
	var layout := MapData.layout_for_seed(int(game.seed), int(game.world_version))
	var lab: Lab = Lab.new()
	root.add_child(lab)
	lab.setup(game, layout)
	_check(lab._mode == "demo" and not lab._fallback_reason.is_empty(), \
			"senza sede il laboratorio resta in demo con motivazione")

	game.cash = 2000.0
	game.buy_hq("hq_centro")
	game.sign_agreement("gym")
	game.buy_machine("gym")
	lab.setup(game, layout)
	_check(lab._mode == "career", "con sede e distributore il laboratorio passa in modalità carriera")
	_check(lab._career_config.get("depot", "") == "hq_centro", "il garage del laboratorio è la sede acquistata")
	_check(lab._site_ids == ["gym"], "le priorità seguono i distributori reali")
	_check(lab._can_draw, "la board disegna il percorso reale con le coordinate del planner")
	lab._board.queue_redraw()
	lab._play.pressed.emit()
	lab._process(2.0)
	_check(lab.trial.minute > lab.trial.start, "il giro reale avanza")
	lab._finish.pressed.emit()
	_check(lab.trial.state == "done", "il giro reale si completa")

	lab.queue_free()
	await process_frame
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
