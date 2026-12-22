extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del salvataggio/ripresa (core v0.2.0). Eseguire con:
#   godot --headless --path . -s tools/test_salvataggio.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Usa un percorso ISOLATO sotto la user data dir (univoco per run, mai
# user://vending_save.json) e lo ripulisce a fine test: non tocca i dati
# del giocatore.
# ---------------------------------------------------------------------------

var _failures := 0
var _instances: Array = []
var _changed_events := 0
var _base := ""


func _init() -> void:
	print("=== Test salvataggio ===")
	_base = OS.get_user_data_dir() + "/vt_test_salvataggio_%d" % Time.get_ticks_usec()
	SaveSystem.save_path = _base + ".json"
	_cleanup_files()

	_test_nessun_salvataggio()
	_test_ripresa_con_prezzo()
	_test_autosave_su_changed()
	_test_corrotto_con_backup()
	_test_corrotto_ovunque()
	_test_schema_non_valido()
	_test_nuova_partita_con_fallimento()

	_cleanup_files()
	print("=== Fine test: %d fallimenti ===" % _failures)
	for g in _instances:
		g.free()
	quit(1 if _failures > 0 else 0)


# --- Scenari ----------------------------------------------------------------

func _test_nessun_salvataggio() -> void:
	print("-- Nessun salvataggio --")
	var g = _new_game()
	_check(g.has_saved_game() == false, "has_saved_game: false senza file")
	_check(g.save_game() == OK, "save_game prima di start: no-op OK")
	_check(g.has_saved_game() == false, "save_game no-op: nessun file creato")
	# Mutazioni senza sessione attiva: non deve salvarsi nulla.
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_check(g.has_saved_game() == false, "nessun autosave prima di start_new_game")
	var cash_pre: float = g.cash
	_changed_events = 0
	var err: Error = g.load_saved_game()
	_check(err != OK, "load_saved_game senza salvataggio: errore (%s)" % error_string(err))
	_check(g.day == 1 and g.cash == cash_pre, "load fallito: stato invariato")
	_check(_changed_events == 0, "load fallito: nessun changed emesso")


func _test_ripresa_con_prezzo() -> void:
	print("-- Ripresa con prezzo cambiato --")
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game: OK")
	_check(g.has_saved_game() == true, "has_saved_game: true dopo start")
	_check(g.day == 1 and g.cash == 600.0 and g.reputation == 50.0, "start: stato azzerato ai default")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	g.buy_machine("station")
	g.restock("station")
	g.advance_day()
	g.set_price("station", 2.35)
	_check(g.save_game() == OK, "save_game dopo modifica prezzo: OK")

	var g2 = _new_game()
	_changed_events = 0
	var err: Error = g2.load_saved_game()
	_check(err == OK, "load_saved_game: OK")
	_check(_changed_events == 1, "load riuscita: changed emesso una volta")
	_check(g2.day == g.day, "ripresa: stesso giorno")
	_check(is_equal_approx(g2.cash, g.cash), "ripresa: stessa cassa")
	_check(is_equal_approx(g2.reputation, g.reputation), "ripresa: stessa reputazione")
	var s1: Dictionary = g._location("station")
	var s2: Dictionary = g2._location("station")
	_check(bool(s2["unlocked"]) == true, "ripresa: concessione stazione attiva")
	var c1: Dictionary = s1["concessione"]
	var c2: Dictionary = s2["concessione"]
	_check(is_equal_approx(float(c2["canone"]), float(c1["canone"])), "ripresa: stesso canone")
	_check(int(c2["scade_al"]) == int(c1["scade_al"]), "ripresa: stessa scadenza")
	_check(int(c2["rinnovi"]) == int(c1["rinnovi"]), "ripresa: stessi rinnovi")
	_check(bool(c2["scaduta"]) == bool(c1["scaduta"]), "ripresa: stesso stato scaduta")
	var m1 = s1["machine"]
	var m2 = s2["machine"]
	_check(m1 != null and m2 != null, "ripresa: distributore presente prima e dopo il load")
	if m1 != null and m2 != null:
		_check(is_equal_approx(float(m2["price"]), 2.35), "ripresa: prezzo cambiato persistito (2.35)")
		_check(int(m2["stock"]) == int(m1["stock"]), "ripresa: stesso stock")
		_check(String(m2["product_id"]) == String(m1["product_id"]), "ripresa: stesso prodotto")
		_check(is_equal_approx(float(m2["condition"]), float(m1["condition"])), "ripresa: stesso stato macchina")
		_check(bool(m2["broken"]) == bool(m1["broken"]), "ripresa: stesso stato rotto")
	_check(g2.log_lines.size() == g.log_lines.size(), "ripresa: stesso numero di righe di log")
	if g2.log_lines.size() > 0 and g.log_lines.size() > 0:
		_check(str(g2.log_lines[g2.log_lines.size() - 1]) == str(g.log_lines[g.log_lines.size() - 1]), \
				"ripresa: ultima riga di log identica")
	# Definizioni GameData ricostruite, non serializzate.
	_check(int(s2["traffic"]) == 120 and String(s2["name"]) == "Stazione", \
			"definizioni ricostruite da GameData (non serializzate)")
	var text := _read_raw(SaveSystem.save_path)
	_check(text.find("\"schema_version\"") != -1, "file: schema versionato presente")
	_check(text.find("\"traffic\"") == -1 and text.find("\"preferiti\"") == -1, \
			"file: definizioni GameData assenti dal salvataggio")


func _test_autosave_su_changed() -> void:
	print("-- Autosave su changed --")
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game: OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	g.buy_machine("station")
	# Rimuovo i file: la mutazione successiva deve ricrearli SOLO via autosave.
	_cleanup_files()
	_check(g.has_saved_game() == false, "file rimossi per il test")
	g.restock("station")  # emette changed -> autosave
	_check(g.has_saved_game() == true, "autosave: la mutazione ha riscritto il file")
	var g2 = _new_game()
	_check(g2.load_saved_game() == OK, "autosave: caricabile")
	_check(is_equal_approx(g2.cash, g.cash), "autosave: stato allineato alla cassa")
	var m = g2._location("station")["machine"]
	_check(m != null and int(m["stock"]) == GameData.MACHINE_CAPACITY, \
			"autosave: stock rifornito persistito")
	# Lo stesso hook generico vale per advance_day.
	_cleanup_files()
	g.advance_day()
	_check(g.has_saved_game() == true, "autosave: advance_day ha riscritto il file")


func _test_corrotto_con_backup() -> void:
	print("-- Principale corrotto: recupero dal backup --")
	var g = _new_game()
	g.start_new_game()  # salvataggio A: giorno 1, cassa 600
	g.cash = 4321.0     # mutazione diretta (niente changed, niente autosave)
	_check(g.save_game() == OK, "secondo salvataggio B: OK (crea il backup di A)")
	_check(_file_exists(SaveSystem.save_path + ".bak"), "backup presente dopo il secondo salvataggio")
	# Corrompo il principale.
	_write_raw(SaveSystem.save_path, "{questo non e json{{{")
	var res: Dictionary = SaveSystem.load_snapshot()
	_check(res["error"] == OK, "load_snapshot: ripiega sul backup valido")
	_check(res["recovered"] == true, "load_snapshot: flag recovered true")
	var snap: Dictionary = res["snapshot"]
	if not snap.is_empty():
		_check(is_equal_approx(float(snap["cash"]), 600.0), "backup: cassa del salvataggio A (600)")
		_check(int(snap["day"]) == 1, "backup: giorno 1")
	else:
		_check(false, "backup: snapshot vuoto (inatteso)")
	# Il principale è stato riparato: ricaricabile senza recupero.
	var g2 = _new_game()
	_changed_events = 0
	var err: Error = g2.load_saved_game()
	_check(err == OK, "dopo recupero: load dal principale riparato OK")
	_check(_changed_events == 1, "load dopo recupero: changed emesso")
	_check(is_equal_approx(g2.cash, 600.0), "dopo recupero: stato del backup applicato")
	_check(bool(g2._location("station")["unlocked"]) == false, "dopo recupero: nessuna concessione (stato A)")


func _test_corrotto_ovunque() -> void:
	print("-- Principale e backup corrotti: errore, stato invariato --")
	_write_raw(SaveSystem.save_path, "spazzatura 1")
	_write_raw(SaveSystem.save_path + ".bak", "spazzatura 2")
	var res: Dictionary = SaveSystem.load_snapshot()
	_check(res["error"] != OK, "load_snapshot: errore con entrambi corrotti (%s)" % error_string(res["error"]))
	var g = _new_game()
	g.cash = 123.0
	_changed_events = 0
	var err: Error = g.load_saved_game()
	_check(err != OK, "load_saved_game: errore (%s)" % error_string(err))
	_check(g.cash == 123.0 and g.day == 1, "stato invariato dopo load fallito")
	_check(_changed_events == 0, "nessun changed dopo load fallito")


func _test_schema_non_valido() -> void:
	print("-- JSON valido ma schema non valido --")
	_cleanup_files()
	var g = _new_game()
	g.cash = 77.0
	# schema_version sconosciuto
	var snap: Dictionary = _minimal_snapshot()
	snap["schema_version"] = 999
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	var err: Error = g.load_saved_game()
	_check(err != OK, "schema_version 999: rifiutato (%s)" % error_string(err))
	_check(g.cash == 77.0, "schema_version 999: stato invariato")
	# giorno non valido
	snap = _minimal_snapshot()
	snap["day"] = 0
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	err = g.load_saved_game()
	_check(err != OK, "day 0: rifiutato")
	# prodotto sconosciuto nella macchina
	snap = _minimal_snapshot()
	snap["locations"] = [{
		"id": "station",
		"unlocked": true,
		"machine": {"product_id": "teleporter", "stock": 5, "price": 1.0, "condition": 100.0, "broken": false},
		"concessione": {"attiva": true, "scaduta": false, "canone": 10.0, "scade_al": 30, "rinnovi": 0},
	}]
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	err = g.load_saved_game()
	_check(err != OK, "prodotto sconosciuto nella macchina: rifiutato")
	# registro eventi con valori non stringa
	snap = _minimal_snapshot()
	snap["log_lines"] = [1, 2]
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	err = g.load_saved_game()
	_check(err != OK, "log con valori non stringa: rifiutato")
	# Snapshot minimo valido (locations vuote): deve caricare.
	snap = _minimal_snapshot()
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	err = g.load_saved_game()
	_check(err == OK, "snapshot minimo valido: caricato")
	_check(g.day == 3 and is_equal_approx(g.cash, 100.0), "snapshot minimo: stato applicato")
	_check(bool(g.locations[0]["unlocked"]) == false, "snapshot minimo: locazioni ricostruite fresche")


func _test_nuova_partita_con_fallimento() -> void:
	print("-- Nuova partita con scrittura fallita: precedente intatto --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game: OK")
	g.cash = 4321.0
	_check(g.save_game() == OK, "salvataggio di riferimento: OK")
	var good_path := SaveSystem.save_path
	# Percorso non scrivibile: directory inesistente.
	SaveSystem.save_path = OS.get_user_data_dir() + "/vt_test_dir_assente_%d" % Time.get_ticks_usec() + "/save.json"
	var g2 = _new_game()
	var save_errors: Array = []
	g2.save_failed.connect(func(e: Error) -> void: save_errors.append(e))
	var err: Error = g2.start_new_game()
	_check(err != OK, "start_new_game su percorso non scrivibile: errore (%s)" % error_string(err))
	_check(save_errors.size() == 1, "save_failed emesso una volta")
	if save_errors.size() == 1:
		_check(save_errors[0] == err, "save_failed riporta lo stesso errore")
	_check(g2.day == 1 and g2.cash == 600.0, "nuova partita attiva in memoria nonostante il fallimento")
	# Il salvataggio precedente è ancora intatto e caricabile.
	SaveSystem.save_path = good_path
	var g3 = _new_game()
	_check(g3.load_saved_game() == OK, "salvataggio precedente ancora caricabile dopo il fallimento")
	_check(is_equal_approx(g3.cash, 4321.0), "stato precedente intatto (cassa 4321)")


# --- Helper ------------------------------------------------------------------

func _new_game():
	var g = load("res://src/core/GameState.gd").new()
	g.call("_ready")
	g.changed.connect(_count_changed)
	_instances.append(g)
	return g


func _count_changed() -> void:
	_changed_events += 1


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  " + msg)
	else:
		_failures += 1
		print("  FAIL " + msg)


func _minimal_snapshot() -> Dictionary:
	return {
		"schema_version": SaveSystem.SCHEMA_VERSION,
		"day": 3,
		"cash": 100.0,
		"reputation": 50.0,
		"locations": [],
		"log_lines": [],
	}


func _file_exists(path: String) -> bool:
	var da := DirAccess.open(path.get_base_dir())
	return da != null and da.file_exists(path.get_file())


func _cleanup_files() -> void:
	for p in [SaveSystem.save_path, SaveSystem.save_path + ".bak", SaveSystem.save_path + ".tmp"]:
		if _file_exists(p):
			var da := DirAccess.open(p.get_base_dir())
			if da != null:
				da.remove(p.get_file())


func _write_raw(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_failures += 1
		print("  FAIL  scrittura raw fallita: " + path)
		return
	f.store_string(content)
	f.close()


func _read_raw(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t