extends SceneTree

const Diagnostics := preload("res://src/core/GameDiagnostics.gd")
const MAX_FILE_BYTES := 4 * 1024 * 1024
const USO := "Uso: godot --headless --path . --script tools/diagnostica_partita.gd -- --file <percorso.json> [--json]"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args == PackedStringArray(["--help"]):
		print(USO)
		print("Legge un salvataggio o un report diagnostico JSON senza modificarlo.")
		print("Codici di uscita: 0 nessun problema, 1 input non valido, 2 problemi rilevati.")
		print("Per ottenere soltanto il JSON su stdout, aggiungi --no-header prima di --script.")
		quit(0)
		return
	var percorso := ""
	var json := false
	var i := 0
	while i < args.size():
		match args[i]:
			"--file":
				if not percorso.is_empty() or i + 1 >= args.size() or args[i + 1].begins_with("--") or args[i + 1].is_empty():
					_fail("Indica un solo percorso per --file.")
					return
				i += 1
				percorso = args[i]
			"--json":
				if json:
					_fail("L'opzione --json è ripetuta.")
					return
				json = true
			_:
				_fail("Argomento non riconosciuto: %s." % args[i])
				return
		i += 1
	if percorso.is_empty() or percorso.begins_with("user://"):
		_fail("Indica con --file il percorso di un file JSON da analizzare, non uno slot user://.")
		return
	var file := FileAccess.open(percorso, FileAccess.READ)
	if file == null:
		_fail("Impossibile leggere il file: %s." % percorso, false)
		return
	if file.get_length() > MAX_FILE_BYTES:
		file.close()
		_fail("Il file supera il limite di 4 MiB.", false)
		return
	var parser := JSON.new()
	var err := parser.parse(file.get_as_text())
	file.close()
	if err != OK:
		_fail("JSON non valido alla riga %d: %s" % [parser.get_error_line(), parser.get_error_message()], false)
		return
	if not parser.data is Dictionary:
		_fail("Il file non contiene un salvataggio o un report diagnostico riconosciuto.", false)
		return
	var dati: Dictionary = parser.data
	var report: Dictionary
	if dati.has("schema_version") and dati.has("locations"):
		report = Diagnostics.report_from_snapshot(dati)
		if report.has("errore"):
			_fail(report["errore"], false)
			return
	elif _is_report(dati):
		report = dati
	else:
		_fail("Il file non contiene un salvataggio o un report diagnostico riconosciuto.", false)
		return
	print(Diagnostics.format_json(report) if json else Diagnostics.format_text(report))
	quit(0 if report["ok"] else 2)


static func _is_report(dati: Dictionary) -> bool:
	if not dati.get("sedi") is Array or not dati.get("avvisi") is Array \
			or not dati.get("ok") is bool or not (dati.get("giorno") is float or dati.get("giorno") is int) \
			or not dati.get("consegne") is Dictionary:
		return false
	for warning in dati["avvisi"]:
		if not warning is Dictionary or not warning.get("code") is String \
				or not warning.get("message") is String or warning.get("severity") not in ["errore", "avviso", "info"]:
			return false
	return dati["ok"] == (Diagnostics.issue_count(dati["avvisi"]) == 0)


func _fail(message: String, show_usage := true) -> void:
	printerr(message)
	if show_usage:
		printerr(USO)
	quit(1)
