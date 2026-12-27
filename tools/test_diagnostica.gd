extends SceneTree

const State := preload("res://src/core/GameState.gd")
const Diagnostics := preload("res://src/core/GameDiagnostics.gd")
const CENTER := "hq_centro"
const NORTH := "hq_nord"

var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_diagnostica_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var game := State.new()
	game._reset_state()
	game.seed = 42
	var empty := Diagnostics.build_report(game)
	_check(empty["ok"] and _has(empty, "nessuna_sede", "info") and _has(empty, "nessun_cliente", "info"),
		"Mondo v2 senza sedi e clienti: solo informazioni, esito positivo")
	var clean_snapshot := game._build_snapshot()

	game.world_version = GameData.FIXED_CITY_WORLD
	game._init_locations()
	game.day = 9
	while game.active_events().is_empty() or int(game.event_modifiers(game.day + 1)["delivery_team_delta"]) < 0:
		game.day += 1
	game.cash = 1234.5
	game.hq_sites[NORTH] = game._new_hq(5)
	game.hq_sites[CENTER] = game._new_hq(5)
	game.hq_sites[CENTER]["staff"] = 5
	var loc := game._location("station")
	_install(game, loc)
	var expired := game._location("gym")
	_install(game, expired, true)
	expired["concessione"]["scaduta"] = true
	var before := game._build_snapshot()
	var broken := Diagnostics.build_report(game)
	_check(broken["versione_progetto"] == ProjectSettings.get_setting("application/config/version")
		and broken["schema_version"] == 2 and broken["world_version"] == 3 and broken["seme"] == 42
		and broken["giorno"] == game.day and broken["cassa"] == 1234.5 and broken["reputazione"] == game.reputation,
		"Metadati della partita v3")
	var sedi: Array = broken["sedi"]
	_check(sedi.size() == 2 and sedi[0]["id"] == CENTER and sedi[1]["id"] == NORTH
		and sedi[0]["livello"] == 5 and sedi[0]["copertura"]["reachable"] > 0
		and sedi[0]["copertura"]["bands"].size() == 4 and sedi[0]["costo_giornaliero"] > 0.0,
		"Sedi in ordine di catalogo con copertura, costi e livello")
	_check(not broken["ok"] and _has(broken, "squadre_sbilanciate", "errore", "5 operatori")
		and _has(broken, "sede_senza_squadre", "avviso") and sedi[0]["risorse"]["staff"] == 5,
		"Cinque operatori senza furgoni e sede vuota: squadre ferme")
	_check(broken["concessioni"] == {"attive": 1, "scadute_o_sospese": 1}
		and _has(broken, "concessioni_sospese", "errore")
		and broken["distributori"]["guasti"] == 1 and broken["distributori"]["vuoti"] == 2
		and _has(broken, "distributori_guasti", "avviso") and _has(broken, "scorte_basse", "avviso"),
		"Concessione sospesa, distributore guasto e stock esaurito")
	var delivery: Dictionary = broken["consegne"]
	_check(delivery["giorno"] == game.day + 1 and delivery["requested"] == 1
		and delivery["covered"] == 0 and delivery["missed_by_reason"].get(State.MISS_REASON_NO_TEAM) == 1
		and _has(broken, "clienti_scoperti", "avviso", State.MISS_REASON_NO_TEAM),
		"Il cliente scoperto riporta motivo e quantità nel piano successivo")
	_check(broken["contabilita"] == game.accounting_summary() and broken["bilancio_settimanale"]["net"] == game.weekly_balance()["net"]
		and broken["eventi"].size() == game.active_events().size()
		and broken["eventi"][0]["id"] == game.active_events()[0]["id"],
		"Contabilità e calendario corrispondono alla simulazione")
	var text := Diagnostics.format_text(broken)
	var json := Diagnostics.format_json(broken)
	for token in ["Versione", "STATO", "CONTABILITÀ", "SEDI", "CONCESSIONI / DISTRIBUTORI",
			"CONSEGNE", "EVENTI", "AVVISI", "1234,50 €", "Giorno %d" % game.day, broken["eventi"][0]["nome"]]:
		_check(token in text, "Report di testo: " + token)
	var parsed: Variant = JSON.parse_string(json)
	_check(parsed is Dictionary and parsed["giorno"] == game.day and parsed["sedi"].size() == 2
		and parsed["consegne"]["missed"].size() == 1 and parsed["ok"] == false
		and not parsed.has("locations") and not parsed.has("log_lines"), "JSON leggibile e privo di snapshot/log")
	_check(game._build_snapshot() == before and Diagnostics.collect_warnings(game) == broken["avvisi"],
		"Report e avvisi non mutano lo stato")

	game.hq_sites[CENTER]["staff"] = 0
	game.hq_sites[CENTER]["vehicles"] = 1
	_check(_has(Diagnostics.build_report(game), "squadre_sbilanciate", "errore", "1 furgoni"),
		"Un furgone senza operatori: squadre ferme")
	game.hq_sites[CENTER]["staff"] = 1
	game.cash = 0.0
	var blocked := Diagnostics.build_report(game)
	delivery = blocked["consegne"]
	_check(not delivery["can_afford"] and delivery["cost"] > 0.0 and delivery["stops"] == 0
		and delivery["planned_stops"] > 0 and delivery["stock_cost"] > 0.0 and delivery["transport_cost"] > 0.0
		and delivery["missed"][0]["reason"] == State.MISS_REASON_CASH and _has(blocked, "consegne_cassa", "errore"),
		"Preventivo non pagabile: soste azzerate, motivi e costi conservati")
	var valid_snapshot := game._build_snapshot()
	var roundtrip := Diagnostics.report_from_snapshot(valid_snapshot)
	_check(roundtrip == blocked and SaveSystem.validate_snapshot(valid_snapshot) == OK
		and not _has(roundtrip, "mondo_incoerente", "errore")
		and not SaveSystem.save_exists(), "Snapshot v3 valido: report identico e nessun autosave")
	game.cash = 1234.5
	loc["machines"][0]["stock"] = 1
	var financed := Diagnostics.build_report(game)
	_check(financed["consegne"]["can_afford"] and financed["consegne"]["covered"] == 1
		and financed["consegne"]["covered_clients"][0]["id"] == "station"
		and financed["consegne"]["stops"] == 1 and financed["distributori"]["scorte_basse"] == 1,
		"Cliente coperto nel piano finanziabile; scorte basse distinte dalle scorte esaurite")
	_check(Diagnostics.report_from_snapshot({"schema_version": 2, "locations": []}).has("errore"),
		"Snapshot incompleto: errore chiaro")
	var wrong_world := valid_snapshot.duplicate(true)
	wrong_world["locations"][0]["id"] = "locazione_fuori_catalogo"
	_check(_has(Diagnostics.report_from_snapshot(wrong_world), "mondo_incoerente", "errore"),
		"Locazione fuori dal mondo dichiarato rilevata prima che il load la scarti")
	game.locations.clear()
	_check(_has(Diagnostics.build_report(game), "sede_non_collegata", "avviso", "Garage centrale"),
		"Copertura nulla: sede non collegata")
	game.bankrupt = true
	var bankrupt := Diagnostics.build_report(game)
	_check(not bankrupt["ok"] and not bankrupt["consegne"]["disponibile"]
		and _has(bankrupt, "bancarotta", "errore"), "Bancarotta: niente piano di consegna")
	game.free()

	var legacy := clean_snapshot.duplicate(true)
	legacy["schema_version"] = 1
	legacy.erase("hq_sites")
	legacy.erase("world_version")
	legacy["locations"] = []
	var old := Diagnostics.report_from_snapshot(legacy)
	_check(old["ok"] and old["world_version"] == 1 and old["schema_version"] == 1
		and not old["consegne"]["disponibile"], "Snapshot legacy v1: nessuna consegna automatica")
	var migrated := legacy.duplicate(true)
	migrated["world_version"] = 2
	migrated["hq_site_id"] = CENTER
	migrated["hq_vehicles"] = 1
	migrated["hq_staff"] = 1
	var v2 := Diagnostics.report_from_snapshot(migrated)
	_check(v2["ok"] and v2["sedi"][0]["teams"] == 1 and v2["schema_version"] == 1,
		"Snapshot legacy v2: migrazione della sede singola")

	var fixtures := {
		"pulito_v2": clean_snapshot, "avvisi_v3": valid_snapshot, "report_v3": roundtrip, "legacy_v1": legacy,
		"non_valido": {"schema_version": 2, "locations": []},
	}
	_test_cli(fixtures)
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--fixtures":
		for name in fixtures:
			_check(_write(args[1].path_join(name + ".json"), fixtures[name]), "Fixture CLI: " + name)
	SaveSystem.save_path = original
	print("=== Diagnostica: %d fallimenti ===" % failed)
	quit(1 if failed else 0)


func _install(game: State, loc: Dictionary, broken := false) -> void:
	game._activate_concession(loc, 30)
	loc["machines"] = [{"product_id": "water", "stock": 0, "price": 1.0, "condition": 50.0, "broken": broken}]
	game._sync_machine_alias(loc)


func _has(report: Dictionary, code: String, severity: String, fragment := "") -> bool:
	for warning in report.get("avvisi", []):
		if warning["code"] == code and warning["severity"] == severity \
				and (fragment.is_empty() or fragment in warning["message"]):
			return true
	return false


func _test_cli(fixtures: Dictionary) -> void:
	_cli(["--help"], 0, "--file")
	for name in fixtures:
		var path := ProjectSettings.globalize_path(SaveSystem.save_path + "." + name)
		if not _write(path, fixtures[name]):
			_check(false, "Preparazione del file CLI: " + name)
			continue
		var before := FileAccess.get_file_as_string(path)
		match name:
			"pulito_v2", "legacy_v1":
				_cli(["--file", path], 0, "Nessun problema rilevato")
			"avvisi_v3":
				_cli(["--file", path], 2, "Giro consegne bloccato")
			"report_v3":
				var output := _cli(["--json", "--file", path], 2, "\"consegne_cassa\"")
				var parsed: Variant = JSON.parse_string(output)
				_check(parsed is Dictionary and parsed["ok"] == false, "CLI --no-header --json: stdout è JSON")
			"non_valido":
				_cli(["--file", path], 1, "Salvataggio non valido")
		_check(FileAccess.get_file_as_string(path) == before, "CLI non riscrive il file: " + name)
		DirAccess.remove_absolute(path)


func _write(path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var stored := file.store_string(Diagnostics.format_json(data))
	file.close()
	return stored


func _cli(args: Array, expected: int, fragment: String) -> String:
	var command := PackedStringArray(["--headless", "--no-header", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/diagnostica_partita.gd", "--"])
	command.append_array(PackedStringArray(args))
	var out := []
	var code := OS.execute(OS.get_executable_path(), command, out, true)
	var text: String = out[0] if not out.is_empty() else ""
	_check(code == expected and fragment in text and not "SCRIPT ERROR" in text,
		"CLI exit %d: %s (%s)" % [expected, fragment, "exit %d" % code])
	return text


func _check(condition: bool, label: String) -> void:
	print(("  OK  " if condition else "  FAIL  ") + label)
	if not condition:
		failed += 1
