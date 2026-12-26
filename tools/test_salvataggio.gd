extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del salvataggio/ripresa (core v0.2.0). Eseguire con:
#   godot --headless --path . -s tools/test_salvataggio.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre inoltre il campo OPZIONALE "seed" di partita (v0.5.0): round-trip
# esplicito, seme casuale di default, salvataggi legacy senza "seed",
# rifiuto dei semi non validi e ripristino del seme su scrittura fallita.
#
# Copre infine lo SLOT MANUALE (checkpoint esplicito, separato
# dall'autosave): scrittura/lettura isolata, autosave e save_game che non
# toccano il manuale, nuova partita che preserva lo slot manuale, ripristino
# che copia atomicamente la copia manuale sull'autosave (applicata una sola
# volta via changed), manuale corrotto/legacy/assente e fallimenti di
# scrittura senza perdita di partita o slot.
#
# Usa percorsi ISOLATI sotto la user data dir (univoci per run, mai
# user://vending_save.json né user://vending_manual_save.json) e li ripulisce
# a fine test: non toccano i dati del giocatore.
#
# Issue #21 (magazzino distributori): i distributori si installano SOLO dal
# magazzino della sede. Qui hq_machines viene rifornito (fixture) subito
# prima di ogni buy_machine e consumato dall'installazione, così al punto di
# ogni salvataggio/caricamento hq_machines torna a 0: la validazione di
# SaveSystem (hq_machines <= storage della sede, 0 senza sede) resta valida.
# ---------------------------------------------------------------------------

var _failures := 0
var _instances: Array = []
var _changed_events := 0
var _base := ""


func _init() -> void:
	print("=== Test salvataggio ===")
	_base = OS.get_user_data_dir() + "/vt_test_salvataggio_%d" % Time.get_ticks_usec()
	SaveSystem.save_path = _base + ".json"
	SaveSystem.manual_save_path = _base + "_manual.json"
	_cleanup_files()

	_test_nessun_salvataggio()
	_test_ripresa_con_prezzo()
	_test_ripresa_mondo_v2_24_locazioni()
	_test_autosave_su_changed()
	_test_corrotto_con_backup()
	_test_corrotto_ovunque()
	_test_schema_non_valido()
	_test_carriera_legacy_ignorata()
	_test_nuova_partita_con_fallimento()
	_test_seme_round_trip()
	_test_seme_casuale_di_default()
	_test_seme_legacy_assente()
	_test_seme_non_valido()
	_test_seme_ripristinato_su_fallimento()
	_test_slot_manuale_scrivi_lee()
	_test_autosave_non_tocca_manuale()
	_test_ripristino_manuale_aggiorna_autosave()
	_test_manuale_corrotto_stato_invariato()
	_test_manuale_legacy()
	_test_manuale_fallimenti_scrittura()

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
	_check(g.day == 1 and g.cash == GameData.STARTING_CASH and g.reputation == 50.0, "start: stato azzerato ai default")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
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


func _test_ripresa_mondo_v2_24_locazioni() -> void:
	print("-- Ripresa mondo v2 prima dell'espansione (#55) --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(55) == OK, "nuova partita: OK")
	g.sign_agreement("coworking")
	_fixture_warehouse(g, 1, true)
	g.buy_machine("coworking")
	var snap: Dictionary = g._build_snapshot()
	for count in [48, 24]:
		var legacy: Dictionary = snap.duplicate(true)
		legacy["schema_version"] = 1
		legacy["world_version"] = GameData.CURRENT_WORLD  # fixture storica: mondo v2
		legacy.erase("hq_sites")
		legacy["hq_site_id"] = "hq_centro"
		legacy["locations"] = legacy["locations"].slice(0, count)
		_check(SaveSystem.validate_snapshot(legacy) == OK, "schema 1, mondo v2, %d locazioni: valido" % count)
		_write_raw(SaveSystem.save_path, JSON.stringify(legacy))
		var loaded = _new_game()
		_check(loaded.load_saved_game() == OK and loaded.owned_hq_ids() == ["hq_centro"]
				and loaded.hq_offer("hq_centro")["level"] == 1, "schema 1 (%d locazioni): sede migrata" % count)
		if count == 24:
			snap = legacy
	_check(snap["locations"].size() == 24 and snap["locations"].back()["id"] == "coworking",
			"fixture v2: presenti solo i 24 lotti pre-espansione")
	_check(snap["locations"].back()["unlocked"] and snap["locations"].back()["machines"].size() == 1,
			"fixture v2: Coworking con una concessione e un distributore")
	_check(SaveSystem.validate_snapshot(snap) == OK, "snapshot v2 a 24 lotti: valido")
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))

	var resumed = _new_game()
	_check(resumed.load_saved_game() == OK, "snapshot v2 a 24 lotti: caricato")
	_check(resumed.world_version == 2 and resumed.locations.size() == 48, "ripresa: mondo v2 con 48 lotti")
	var restored: Array = resumed._build_snapshot()["locations"]
	_check(restored.slice(0, 24) == snap["locations"], "ripresa: stato dei 24 lotti originali invariato")
	var locked := 0
	for loc in restored.slice(24):
		if not loc["unlocked"] and not loc["concessione"]["attiva"] and loc["machines"].is_empty():
			locked += 1
	_check(locked == 24, "ripresa: tutti i 24 nuovi lotti bloccati, senza concessione o macchine")


func _test_autosave_su_changed() -> void:
	print("-- Autosave su changed --")
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game: OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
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
		_check(is_equal_approx(float(snap["cash"]), GameData.STARTING_CASH), "backup: cassa del salvataggio A")
		_check(int(snap["day"]) == 1, "backup: giorno 1")
	else:
		_check(false, "backup: snapshot vuoto (inatteso)")
	# Il principale è stato riparato: ricaricabile senza recupero.
	var g2 = _new_game()
	_changed_events = 0
	var err: Error = g2.load_saved_game()
	_check(err == OK, "dopo recupero: load dal principale riparato OK")
	_check(_changed_events == 1, "load dopo recupero: changed emesso")
	_check(is_equal_approx(g2.cash, GameData.STARTING_CASH), "dopo recupero: stato del backup applicato")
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
	g.seed = 424242  # valore in memoria: un load legacy (senza "seed") deve riportarlo a 0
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
	_check(g.seed == 0, "snapshot minimo senza 'seed': seme 0 (compatibilità legacy)")
	_check(bool(g.locations[0]["unlocked"]) == false, "snapshot minimo: locazioni ricostruite fresche")


func _test_carriera_legacy_ignorata() -> void:
	print("-- Snapshot legacy con campi carriera: caricato e ignorato --")
	_cleanup_files()
	var legacy_result_key := "career" + "_result"
	var legacy_days_key := "goal" + "_days"
	var snap: Dictionary = _minimal_snapshot()
	snap[legacy_result_key] = "won"
	snap[legacy_days_key] = 14
	_check(SaveSystem.validate_snapshot(snap) == OK, \
			"validate_snapshot: campi carriera legacy accettati")
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	var g = _new_game()
	var err: Error = g.load_saved_game()
	_check(err == OK, "load snapshot legacy con campi carriera: OK")
	_check(g.day == 3 and is_equal_approx(g.cash, 100.0), \
			"snapshot legacy carriera: stato applicato")
	# I nuovi salvataggi non scrivono più questi campi.
	g.cash = 150.0
	_check(g.save_game() == OK, "salvataggio nuovo dopo load legacy: OK")
	var text := _read_raw(SaveSystem.save_path)
	_check(text.find(legacy_result_key) == -1 and text.find(legacy_days_key) == -1, \
			"nuovo salvataggio senza campi carriera legacy")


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
	_check(g2.day == 1 and g2.cash == GameData.STARTING_CASH, "nuova partita attiva in memoria nonostante il fallimento")
	_check(g2.seed == 0, "seme ripristinato al valore precedente (0) dopo il fallimento")
	g.world_version = GameData.CURRENT_WORLD
	g.hq_sites = {
		"hq_centro": {"level": 2, "vehicles": 2, "staff": 1, "technicians": 0, "machines": 4},
		"hq_sud_a": {"level": 5, "vehicles": 3, "staff": 2, "technicians": 4, "machines": 1},
	}
	var before: Dictionary = g._build_snapshot()
	_check(g.start_new_game(55) != OK and g._build_snapshot() == before,
			"rollback completo: livelli e risorse di più sedi ripristinati")
	# Il salvataggio precedente è ancora intatto e caricabile.
	SaveSystem.save_path = good_path
	var g3 = _new_game()
	_check(g3.load_saved_game() == OK, "salvataggio precedente ancora caricabile dopo il fallimento")
	_check(is_equal_approx(g3.cash, 4321.0), "stato precedente intatto (cassa 4321)")
	_check(g3.seed >= 1 and g3.seed <= 2000000000, "seme casuale del salvataggio precedente integro")


# --- Seme di partita (v0.5.0) --------------------------------------------------

func _test_seme_round_trip() -> void:
	print("-- Seme: round-trip esplicito --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(12345) == OK, "start_new_game(12345): OK")
	_check(g.seed == 12345, "seme 12345 applicato in memoria")
	var text := _read_raw(SaveSystem.save_path)
	_check(text.find("\"seed\"") != -1, "file: campo 'seed' presente nel salvataggio")
	var data: Variant = JSON.parse_string(text)
	_check(typeof(data) == TYPE_DICTIONARY and int(data.get("seed", -1)) == 12345, \
			"file: seed persistito come 12345")
	# Nessun regresso: le definizioni GameData continuano a non essere serializzate.
	_check(text.find("\"traffic\"") == -1 and text.find("\"preferiti\"") == -1, \
			"file: definizioni GameData ancora assenti dal salvataggio")
	var g2 = _new_game()
	_check(g2.seed == 0, "nuova istanza: seme 0 prima del load")
	_check(g2.load_saved_game() == OK, "load in nuova istanza: OK")
	_check(g2.seed == 12345, "load: stesso seme ripristinato (12345)")


func _test_seme_casuale_di_default() -> void:
	print("-- Seme: casuale se l'argomento è omesso --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game(): OK")
	_check(g.seed >= 1 and g.seed <= 2000000000, \
			"seme casuale in [1, 2000000000] (ottenuto %d)" % g.seed)
	var data: Variant = JSON.parse_string(_read_raw(SaveSystem.save_path))
	_check(typeof(data) == TYPE_DICTIONARY and int(data.get("seed", -1)) == g.seed, \
			"seme casuale persistito nel file")
	var g2 = _new_game()
	_check(g2.load_saved_game() == OK, "load: OK")
	_check(g2.seed == g.seed, "load: seme casuale ripristinato identico")


func _test_seme_legacy_assente() -> void:
	print("-- Seme legacy: snapshot senza campo 'seed' --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(12345) == OK, "start_new_game(12345): OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_check(g.save_game() == OK, "salvataggio di riferimento: OK")
	# Rimuovo la chiave "seed" dal file: presento un salvataggio v0.4.x
	# (nessun campo seme) e verifico che resti caricabile.
	var parsed: Variant = JSON.parse_string(_read_raw(SaveSystem.save_path))
	_check(typeof(parsed) == TYPE_DICTIONARY, "snapshot riletto dal file: dizionario")
	if typeof(parsed) == TYPE_DICTIONARY:
		var legacy: Dictionary = parsed
		_check(legacy.has("seed"), "legacy: 'seed' presente prima della rimozione")
		legacy.erase("seed")
		_write_raw(SaveSystem.save_path, JSON.stringify(legacy))
	_check(SaveSystem.validate_snapshot(JSON.parse_string(_read_raw(SaveSystem.save_path))) == OK, \
			"validate_snapshot: snapshot senza 'seed' => OK (compatibilità v0.4.x)")
	var g2 = _new_game()
	_check(g2.load_saved_game() == OK, "load snapshot legacy: OK")
	_check(g2.seed == 0, "load snapshot legacy: seme 0 (layout predefinito)")
	_check(g2.day == g.day, "load snapshot legacy: stesso giorno")
	_check(is_equal_approx(g2.cash, g.cash), "load snapshot legacy: stessa cassa")
	_check(bool(g2._location("station")["unlocked"]) == true, \
			"load snapshot legacy: concessione stazione intatta")


func _test_seme_non_valido() -> void:
	print("-- Seme non valido: rifiutato dal validatore --")
	# Validazione diretta: tipo errato o intervallo violato.
	for v: Variant in [-1, 2147483648, "12345", 1.5, true]:
		var snap := _minimal_snapshot()
		snap["seed"] = v
		_check(SaveSystem.validate_snapshot(snap) == ERR_FILE_CORRUPT, \
				"validate_snapshot: seed %s rifiutato (ERR_FILE_CORRUPT)" % str(v))
	# Estremi validi: 0 (legacy) e il massimo di 31 bit.
	for v: int in [0, 2147483647]:
		var snap_ok := _minimal_snapshot()
		snap_ok["seed"] = v
		_check(SaveSystem.validate_snapshot(snap_ok) == OK, \
				"validate_snapshot: seed %d accettato" % v)
	# Su file: un seed non valido non deve sovrascrivere né rompere il
	# salvataggio al load (stato invariato, file intatto, nessun changed).
	_cleanup_files()
	var g = _new_game()
	g.cash = 77.0
	_changed_events = 0
	for v: Variant in [-1, 2147483648, "abc"]:
		var snap := _minimal_snapshot()
		snap["seed"] = v
		_write_raw(SaveSystem.save_path, JSON.stringify(snap))
		var before := _read_raw(SaveSystem.save_path)
		var err: Error = g.load_saved_game()
		_check(err == ERR_FILE_CORRUPT, "seed %s su file: load rifiutato (%s)" % [str(v), error_string(err)])
		_check(g.cash == 77.0 and g.day == 1 and g.seed == 0, "seed %s su file: stato invariato" % str(v))
		_check(_read_raw(SaveSystem.save_path) == before, "seed %s su file: file non sovrascritto dal load" % str(v))
	_check(_changed_events == 0, "seed non validi su file: nessun changed emesso")


func _test_seme_ripristinato_su_fallimento() -> void:
	print("-- Seme: ripristinato se la scrittura fallisce --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(777) == OK, "start_new_game(777): OK")
	_check(g.seed == 777, "seme 777 in memoria")
	var good_path := SaveSystem.save_path
	# Percorso non scrivibile: directory inesistente (come in _test_nuova_partita_con_fallimento).
	SaveSystem.save_path = OS.get_user_data_dir() + "/vt_test_dir_assente_%d" % Time.get_ticks_usec() + "/save.json"
	var save_errors: Array = []
	g.save_failed.connect(func(e: Error) -> void: save_errors.append(e))
	var err: Error = g.start_new_game(888)
	_check(err != OK, "start_new_game(888) su percorso non scrivibile: errore (%s)" % error_string(err))
	_check(save_errors.size() == 1, "save_failed emesso una volta")
	_check(g.seed == 777, "seme precedente (777) ripristinato dopo il fallimento")
	# Il salvataggio valido precedente è intatto e riporta il vecchio seme.
	SaveSystem.save_path = good_path
	var g2 = _new_game()
	_check(g2.load_saved_game() == OK, "salvataggio precedente ancora caricabile dopo il fallimento")
	_check(g2.seed == 777, "seme persistito intatto (777)")


# --- Slot manuale (checkpoint esplicito, separato dall'autosave) ---------------

func _test_slot_manuale_scrivi_lee() -> void:
	print("-- Slot manuale: scrittura e lettura isolata --")
	_cleanup_files()
	var g = _new_game()
	_check(g.has_manual_save() == false, "has_manual_save: false senza file manuale")
	_check(g.save_manual_game() == OK, "save_manual_game prima di start: no-op OK")
	_check(g.has_manual_save() == false, "no-op manuale: nessun file creato")
	_check(g.start_new_game() == OK, "start_new_game: OK")
	_check(g.has_saved_game() == true, "start: autosave presente")
	_check(g.has_manual_save() == false, "start_new_game: non crea lo slot manuale")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("station")
	var auto_before := _read_raw(SaveSystem.save_path)
	_changed_events = 0
	var err: Error = g.save_manual_game()
	_check(err == OK, "save_manual_game: OK")
	_check(_changed_events == 0, "save_manual_game: non emette changed")
	_check(g.has_manual_save() == true, "has_manual_save: true dopo la scrittura manuale")
	_check(_file_exists(SaveSystem.manual_save_path), "file manuale creato")
	_check(_read_raw(SaveSystem.save_path) == auto_before, \
			"scrittura manuale: autosave intatto byte per byte")
	var manual: Variant = JSON.parse_string(_read_raw(SaveSystem.manual_save_path))
	_check(typeof(manual) == TYPE_DICTIONARY, "file manuale: JSON valido")
	if typeof(manual) == TYPE_DICTIONARY:
		_check(SaveSystem.validate_snapshot(manual) == OK, "manuale: snapshot valido")
		_check(int(manual.get("day", -1)) == g.day, "manuale: giorno persistito")
		_check(is_equal_approx(float(manual.get("cash", -1.0)), g.cash), "manuale: cassa persistita")
		var station_saved := false
		for entry in manual.get("locations", []):
			if String(entry.get("id", "")) == "station" and bool(entry.get("unlocked", false)):
				station_saved = true
		_check(station_saved, "manuale: concessione stazione persistita")


func _test_autosave_non_tocca_manuale() -> void:
	print("-- Autosave e save_game: non toccano lo slot manuale --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game: OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("station")
	_check(g.save_manual_game() == OK, "save_manual_game: OK")
	var manual_before := _read_raw(SaveSystem.manual_save_path)
	# Autosave via "changed".
	g.restock("station")
	_check(g.has_saved_game() == true, "autosave riscritto dalla mutazione")
	_check(_read_raw(SaveSystem.manual_save_path) == manual_before, \
			"autosave su changed: slot manuale invariato")
	# Autosave via advance_day.
	g.advance_day()
	_check(_read_raw(SaveSystem.manual_save_path) == manual_before, \
			"advance_day: slot manuale invariato")
	# Salvataggio esplicito (come a fine modifica prezzo).
	g.set_price("station", 1.75)
	_check(g.save_game() == OK, "save_game: OK")
	_check(_read_raw(SaveSystem.manual_save_path) == manual_before, \
			"save_game: slot manuale invariato")
	# Nuova partita: preserva lo slot manuale (solo l'autosave viene riscritto).
	_check(g.start_new_game(4242) == OK, "start_new_game(4242): OK")
	_check(g.has_manual_save() == true, "nuova partita: slot manuale preservato")
	_check(_read_raw(SaveSystem.manual_save_path) == manual_before, \
			"nuova partita: file manuale invariato")


func _test_ripristino_manuale_aggiorna_autosave() -> void:
	print("-- Ripristino manuale: copia atomica sull'autosave --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(999) == OK, "start_new_game(999): OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("station")
	g.restock("station")
	_check(g.save_manual_game() == OK, "save_manual_game: OK")
	var saved_day: int = g.day
	var saved_cash: float = g.cash
	var manual_before := _read_raw(SaveSystem.manual_save_path)
	# L'autosave diverge dalla copia manuale (giorno e cassa avanzano).
	g.cash += 123.0
	g.advance_day()
	_check(_read_raw(SaveSystem.save_path) != manual_before, \
			"autosave divergente prima del ripristino")
	# Nuova istanza: ripristino dallo slot manuale.
	var g2 = _new_game()
	_changed_events = 0
	var err: Error = g2.load_manual_game()
	_check(err == OK, "load_manual_game: OK")
	_check(_changed_events == 1, "load_manual_game: changed emesso una volta")
	_check(g2.day == saved_day, "ripristino: giorno della copia manuale")
	_check(is_equal_approx(g2.cash, saved_cash), "ripristino: cassa della copia manuale")
	_check(g2.seed == 999, "ripristino: seme della copia manuale")
	_check(bool(g2._location("station")["unlocked"]) == true, "ripristino: concessione applicata")
	var m = g2._location("station")["machine"]
	_check(m != null and int(m["stock"]) == GameData.MACHINE_CAPACITY, \
			"ripristino: distributore rifornito applicato")
	# La copia atomica ha aggiornato l'autosave: ricaricabile da lì.
	var auto_snap: Variant = JSON.parse_string(_read_raw(SaveSystem.save_path))
	var manual_snap: Variant = JSON.parse_string(_read_raw(SaveSystem.manual_save_path))
	_check(auto_snap == manual_snap, "ripristino: autosave aggiornato alla copia manuale")
	var g3 = _new_game()
	_check(g3.load_saved_game() == OK, "dopo il ripristino: load_saved_game legge l'autosave aggiornato")
	_check(g3.day == saved_day and is_equal_approx(g3.cash, saved_cash), \
			"dopo il ripristino: autosave con lo stato manuale")
	# Lo slot manuale resta intatto dopo il ripristino.
	_check(_read_raw(SaveSystem.manual_save_path) == manual_before, \
			"ripristino: slot manuale intatto")


func _test_manuale_corrotto_stato_invariato() -> void:
	print("-- Slot manuale corrotto/assente: errore, stato e autosave intatti --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game() == OK, "start_new_game: OK")
	var auto_before := _read_raw(SaveSystem.save_path)
	g.cash = 4242.0
	# JSON non valido.
	_write_raw(SaveSystem.manual_save_path, "{manuale{{{")
	var manual_before := _read_raw(SaveSystem.manual_save_path)
	_changed_events = 0
	var err: Error = g.load_manual_game()
	_check(err != OK, "manuale corrotto: load_manual_game errore (%s)" % error_string(err))
	_check(g.cash == 4242.0 and g.day == 1, "manuale corrotto: stato invariato")
	_check(_changed_events == 0, "manuale corrotto: nessun changed emesso")
	_check(_read_raw(SaveSystem.save_path) == auto_before, "manuale corrotto: autosave intatto")
	_check(_read_raw(SaveSystem.manual_save_path) == manual_before, \
			"manuale corrotto: file manuale non toccato dal load")
	# JSON valido ma schema non valido.
	var snap := _minimal_snapshot()
	snap["day"] = 0
	_write_raw(SaveSystem.manual_save_path, JSON.stringify(snap))
	err = g.load_manual_game()
	_check(err == ERR_FILE_CORRUPT, "manuale schema non valido: rifiutato")
	_check(g.cash == 4242.0 and g.day == 1, "manuale schema non valido: stato invariato")
	_check(_changed_events == 0, "manuale schema non valido: nessun changed emesso")
	# Slot manuale assente: errore, nessun effetto collaterale.
	_cleanup_files()
	err = g.load_manual_game()
	_check(err != OK, "manuale assente: load_manual_game errore (%s)" % error_string(err))
	_check(g.cash == 4242.0 and g.day == 1, "manuale assente: stato invariato")
	_check(_changed_events == 0, "manuale assente: nessun changed emesso")
	_check(g.has_manual_save() == false, "manuale assente: has_manual_save false")


func _test_manuale_legacy() -> void:
	print("-- Slot manuale legacy: snapshot senza 'seed' --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(31337) == OK, "start_new_game(31337): OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_check(g.buy_hq("hq_quartiere"), "fixture: lotto storico")
	_check(g.save_manual_game() == OK, "save_manual_game: OK")
	# Rimuovo la chiave "seed": presento uno slot manuale in formato v0.4.x.
	var parsed: Variant = JSON.parse_string(_read_raw(SaveSystem.manual_save_path))
	_check(typeof(parsed) == TYPE_DICTIONARY and parsed.has("seed"), \
			"legacy: 'seed' presente prima della rimozione")
	if typeof(parsed) == TYPE_DICTIONARY:
		parsed.erase("seed")
		parsed.erase("hq_sites")
		parsed["schema_version"] = 1
		parsed["hq_site_id"] = "hq_quartiere"
		parsed["hq_vehicles"] = 2
		parsed["hq_staff"] = 1
		# Schema 1 con sede è una forma valida solo nel mondo 2 (gli snapshot
		# v3 sono sempre schema 2, vedi SaveSystem). start_new_game ora produce
		# v3, quindi la fixture fissa esplicitamente il mondo espanso corrente.
		parsed["world_version"] = GameData.CURRENT_WORLD
		# Anche il recupero del manuale dal backup valida e normalizza
		# prima di copiare sullo slot automatico.
		_write_raw(SaveSystem.manual_save_path + ".bak", JSON.stringify(parsed))
		_write_raw(SaveSystem.manual_save_path, "{}")
	var g2 = _new_game()
	g2.seed = 777  # valore in memoria: il load legacy deve riportarlo a 0
	_changed_events = 0
	var err: Error = g2.load_manual_game()
	_check(err == OK, "manuale legacy: load OK")
	_check(_changed_events == 1, "manuale legacy: changed emesso una volta")
	_check(g2.seed == 0, "manuale legacy: seme 0 (compatibilità v0.4.x)")
	_check(g2.day == g.day, "manuale legacy: stesso giorno")
	_check(is_equal_approx(g2.cash, g.cash), "manuale legacy: stessa cassa")
	_check(bool(g2._location("station")["unlocked"]) == true, \
			"manuale legacy: concessione stazione intatta")
	var normalized: Variant = JSON.parse_string(_read_raw(SaveSystem.save_path))
	_check(normalized is Dictionary and int(normalized["schema_version"]) == 2
			and not normalized.has("hq_site_id") and normalized["hq_sites"].size() == 1
			and normalized["hq_sites"][0]["site_id"] == "hq_quartiere"
			and int(normalized["hq_sites"][0]["level"]) == 2
			and int(normalized["hq_sites"][0]["vehicles"]) == 2
			and g2.hq_offer("hq_quartiere")["resources"]["staff"] == 1,
			"backup v1 migrato prima della scrittura dell'autosave")


func _test_manuale_fallimenti_scrittura() -> void:
	print("-- Slot manuale: scrittura/copia fallite non perdono nulla --")
	_cleanup_files()
	var g = _new_game()
	_check(g.start_new_game(2024) == OK, "start_new_game: OK")
	g.cash = 5000.0
	g.submit_bid("station", g.rival_bid("station"))
	_check(g.save_manual_game() == OK, "salvataggio manuale di riferimento: OK")
	var good_manual := SaveSystem.manual_save_path
	var good_auto := SaveSystem.save_path
	# a) Scrittura manuale su percorso non scrivibile: lo slot precedente
	# resta intatto e caricabile.
	SaveSystem.manual_save_path = OS.get_user_data_dir() + "/vt_test_dir_assente_%d" % Time.get_ticks_usec() + "/manual.json"
	var err: Error = g.save_manual_game()
	_check(err != OK, "save_manual_game su percorso non scrivibile: errore (%s)" % error_string(err))
	_check(_file_exists(good_manual), "fallimento scrittura: file manuale precedente intatto sul disco")
	SaveSystem.manual_save_path = good_manual
	var g2 = _new_game()
	_check(g2.load_manual_game() == OK, "slot manuale precedente ancora caricabile dopo il fallimento")
	_check(is_equal_approx(g2.cash, g.cash), "stato manuale precedente intatto (cassa del riferimento)")
	# b) Copia sull'autosave non scrivibile: memoria, slot manuale e
	# autosave precedente restano intatti.
	SaveSystem.save_path = OS.get_user_data_dir() + "/vt_test_dir_assente_%d" % Time.get_ticks_usec() + "/save.json"
	var manual_before := _read_raw(good_manual)
	var auto_before := _read_raw(good_auto)
	g2.cash = 111.0
	_changed_events = 0
	err = g2.load_manual_game()
	_check(err != OK, "load_manual_game con autosave non scrivibile: errore (%s)" % error_string(err))
	_check(_changed_events == 0, "copia fallita: nessun changed emesso")
	_check(g2.cash == 111.0 and g2.day == g.day, "copia fallita: stato di memoria invariato")
	SaveSystem.save_path = good_auto
	_check(_read_raw(good_manual) == manual_before, "copia fallita: slot manuale intatto")
	_check(_read_raw(good_auto) == auto_before, "copia fallita: autosave precedente intatto")
	# Dopo il ripristino del percorso, il manuale resta utilizzabile.
	_check(g2.load_manual_game() == OK, "manuale ancora caricabile dopo i fallimenti")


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
		"hq_sites": [],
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
	for p in [SaveSystem.save_path, SaveSystem.save_path + ".bak", SaveSystem.save_path + ".tmp", \
			SaveSystem.manual_save_path, SaveSystem.manual_save_path + ".bak", SaveSystem.manual_save_path + ".tmp"]:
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


# Prepara le scorte di magazzino senza alterare la cassa del test.
func _fixture_warehouse(game, count: int, add := false) -> void:
	if not GameData.is_expanded_world(game.world_version):
		return  # Il mondo storico compra il distributore in cassa.
	var site: Dictionary = game.hq_sites.get_or_add("hq_centro", game._new_hq(1))
	if add:
		count += int(site["machines"])
	if count > 2 * int(site["level"]):
		site["level"] = ceili(count / 2.0)
	site["machines"] = count
