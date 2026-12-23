class_name SaveSystem
extends RefCounted

# ---------------------------------------------------------------------------
# SaveSystem: persistenza del salvataggio di Vending Tycoon (core v0.2.0).
#
# Schema JSON versionato: serializza SOLO lo stato mutabile (giorno, cassa,
# reputazione, concessioni/distributori per ID stabile di locazione, registro
# eventi). Le definizioni statiche di GameData (traffico, nomi, preferiti,
# durate, ...) non vengono serializzate: vengono ricostruite da GameData al
# caricamento, così il salvataggio resta valido se il bilanciamento cambia.
#
# Da v0.3.0 lo snapshot include inoltre il campo OPZIONALE "finanze" (storico
# finanziario mobile per locazione, vedi GameState). Il campo è opzionale:
# gli snapshot v1 senza "finanze" restano validi e si caricano con storico
# vuoto; se presente, la sua forma è validata prima di applicare lo snapshot.
# SCHEMA_VERSION resta 1: il campo aggiuntivo è retro-compatibile.
#
# Da v0.5.0 lo snapshot include inoltre il campo OPZIONALE "seed" (seme di
# partita per i layout di mappa alternativi, vedi GameState). Stessa regola:
# gli snapshot senza "seed" restano validi e si caricano con seed 0 (layout
# predefinito/legacy); se presente deve essere un intero in [0, 2147483647].
#
# Da v0.8.3 lo snapshot include inoltre i campi OPZIONALI "priorita" (map di
# id locazione -> "high"/"normal"/"low", priorità di consegna: assente =>
# tutto "normal") e "hq_machines" (distributori pronti in magazzino: assente
# => 0). Stessa regola di compatibilità: gli snapshot v1 senza questi campi
# restano validi; se presenti, la loro forma è validata prima di applicare
# lo snapshot. SCHEMA_VERSION resta 1.
#
# Scrittura atomica: file temporaneo -> il salvataggio precedente diventa
# backup -> sostituzione del file principale. Se la sostituzione fallisce il
# salvataggio precedente viene ripristinato: non si perdono mai progressi.
#
# Recupero: se il salvataggio principale è corrotto o non valido si ripiega
# sul backup (se valido) e si tenta di riparare il principale.
#
# Percorsi: user:// funziona nativo e su web. `save_path` è sovrascrivibile:
# i test usano un percorso isolato per non toccare i dati del giocatore.
# ---------------------------------------------------------------------------

const SCHEMA_VERSION := 1
const CareerRules := preload("res://src/core/CareerRules.gd")

# Percorso del salvataggio principale (sovrascrivibile dai test).
static var save_path := "user://vending_save.json"


# --- API ---------------------------------------------------------------------

static func save_exists() -> bool:
	return _file_exists(save_path) or _file_exists(_backup_path())


# Scrittura atomica del salvataggio. Errore != OK => il salvataggio
# precedente (se esisteva) è ancora intatto sul disco.
static func write_snapshot(snapshot: Dictionary) -> Error:
	var text := JSON.stringify(snapshot)
	var err := _write_file(_temp_path(), text)
	if err != OK:
		return err
	var dir := save_path.get_base_dir()
	var da := DirAccess.open(dir)
	if da == null:
		_remove(_temp_path())
		return ERR_CANT_OPEN
	var save_name := save_path.get_file()
	var temp_name := _temp_path().get_file()
	var backup_name := _backup_path().get_file()
	# Metti da parte il salvataggio corrente: se la sostituzione fallisce
	# potremo ripristinarlo, senza perdere la partita precedente.
	var backup_moved := false
	if da.file_exists(save_name):
		if da.file_exists(backup_name):
			da.remove(backup_name)
		if da.rename(save_name, backup_name) == OK:
			backup_moved = true
	var rename_res: Error = da.rename(temp_name, save_name)
	if rename_res == OK:
		return OK
	_remove(_temp_path())
	if backup_moved:
		# Ripristina il salvataggio precedente: meglio tenerlo che perderlo.
		da.rename(backup_name, save_name)
	return rename_res


# Carica e valida il salvataggio. Ritorna:
#   {"error": OK, "snapshot": {...}, "recovered": bool}
# `recovered` è true se il principale era inutilizzabile e si è ripiegato
# sul backup (in tal caso il principale viene riparato, best effort).
static func load_snapshot() -> Dictionary:
	var main_err := ERR_FILE_NOT_FOUND
	if _file_exists(save_path):
		var main := _read_snapshot(save_path)
		if main["error"] == OK:
			return main
		main_err = main["error"]
	if _file_exists(_backup_path()):
		var bak := _read_snapshot(_backup_path())
		if bak["error"] == OK:
			push_warning("SaveSystem: salvataggio principale non utilizzabile (%s), recupero dal backup." \
					% error_string(main_err))
			_repair_main(bak["snapshot"])
			bak["recovered"] = true
			return bak
	return {"error": main_err, "snapshot": {}, "recovered": false}


# Validazione strutturale dello snapshot: tipo e intervalli dei campi,
# IDs di prodotto/distributore coerenti con GameData. Non muta nulla.
static func validate_snapshot(data: Variant) -> Error:
	if typeof(data) != TYPE_DICTIONARY:
		return ERR_FILE_CORRUPT
	var dict: Dictionary = data
	if not _is_int(dict.get("schema_version", null)) or int(dict["schema_version"]) != SCHEMA_VERSION:
		return ERR_FILE_CORRUPT
	if not _is_int(dict.get("day", null)) or int(dict["day"]) < 1:
		return ERR_FILE_CORRUPT
	if not _is_finite(dict.get("cash", null)):
		return ERR_FILE_CORRUPT
	var rep: Variant = dict.get("reputation", null)
	if not _is_finite(rep) or float(rep) < 0.0 or float(rep) > 100.0:
		return ERR_FILE_CORRUPT
	var locs: Variant = dict.get("locations", null)
	if typeof(locs) != TYPE_ARRAY:
		return ERR_FILE_CORRUPT
	for entry in locs:
		if not _validate_location(entry):
			return ERR_FILE_CORRUPT
	var logs: Variant = dict.get("log_lines", null)
	if typeof(logs) != TYPE_ARRAY:
		return ERR_FILE_CORRUPT
	for line in logs:
		if typeof(line) != TYPE_STRING:
			return ERR_FILE_CORRUPT
	# Campo opzionale (v0.3.0): storico finanziario per locazione. Assente =>
	# storico vuoto (snapshot v1 precedenti). Se presente, la forma deve essere
	# valida prima di applicare lo snapshot.
	var fin: Variant = dict.get("finanze", null)
	if fin != null and not _validate_finanze(fin):
		return ERR_FILE_CORRUPT
	# Campo opzionale (v0.5.0): seme di partita per i layout di mappa
	# alternativi. Assente => salvataggi v0.4.x validi (seed 0, layout
	# predefinito/legacy). Se presente, deve essere un intero valido in
	# [0, 2147483647] (0 = layout predefinito).
	if dict.has("seed"):
		var s: Variant = dict["seed"]
		if not _is_int(s) or int(s) < 0 or int(s) > 2147483647:
			return ERR_FILE_CORRUPT
	# Campo opzionale (v0.8.3): priorità di consegna per locazione. Assente =>
	# tutte le locazioni a priorità "normal" (salvataggi v1 precedenti). Se
	# presente, chiavi stringa (id locazione) e valori in high/normal/low.
	var pri: Variant = dict.get("priorita", null)
	if pri != null and not _validate_priorities(pri):
		return ERR_FILE_CORRUPT
	# Assente nei salvataggi precedenti: mantieni geometria e locazioni v1.
	var world: Variant = dict.get("world_version", GameData.LEGACY_WORLD)
	if not _is_int(world) or int(world) not in [GameData.LEGACY_WORLD, GameData.CURRENT_WORLD]:
		return ERR_FILE_CORRUPT
	var hq: Variant = dict.get("hq_site_id", "")
	if not hq is String or (not hq.is_empty() and (int(world) != GameData.CURRENT_WORLD or not GameData.HQ_SITES.has(hq))):
		return ERR_FILE_CORRUPT
	var site: Dictionary = GameData.HQ_SITES.get(hq, {})
	var machines: Variant = dict.get("hq_machines", 0)
	if not _is_int(machines) or int(machines) < 0 or int(machines) > int(site.get("storage", 0)):
		return ERR_FILE_CORRUPT
	for key in ["vehicles", "staff"]:
		var count: Variant = dict.get("hq_" + key, 0)
		if not _is_int(count) or int(count) < 0 or int(count) > int(site.get(key, 0)):
			return ERR_FILE_CORRUPT
	var result: Variant = dict.get("career_result", "active")
	var goal_days: Variant = dict.get("goal_days", 0)
	if typeof(result) != TYPE_STRING or result not in ["active", "won", "lost", "sandbox"]:
		return ERR_FILE_CORRUPT
	if not _is_int(goal_days) or int(goal_days) < 0 or int(goal_days) > CareerRules.REQUIRED_DAYS:
		return ERR_FILE_CORRUPT
	if (result in ["won", "sandbox"]) != (int(goal_days) == CareerRules.REQUIRED_DAYS):
		return ERR_FILE_CORRUPT
	return OK


# --- Validazione interna -----------------------------------------------------

static func _validate_location(entry: Variant) -> bool:
	if typeof(entry) != TYPE_DICTIONARY:
		return false
	var loc: Dictionary = entry
	if typeof(loc.get("id", null)) != TYPE_STRING:
		return false
	if typeof(loc.get("unlocked", null)) != TYPE_BOOL:
		return false
	var c: Variant = loc.get("concessione", null)
	if typeof(c) != TYPE_DICTIONARY:
		return false
	var con: Dictionary = c
	if typeof(con.get("attiva", null)) != TYPE_BOOL or typeof(con.get("scaduta", null)) != TYPE_BOOL:
		return false
	if not _is_finite(con.get("canone", null)) or float(con["canone"]) < 0.0:
		return false
	if not _is_int(con.get("scade_al", null)) or int(con["scade_al"]) < 0:
		return false
	if not _is_int(con.get("rinnovi", null)) or int(con["rinnovi"]) < 0:
		return false
	var m: Variant = loc.get("machine", null)
	if m == null:
		return true
	if typeof(m) != TYPE_DICTIONARY:
		return false
	var mac: Dictionary = m
	if typeof(mac.get("product_id", null)) != TYPE_STRING:
		return false
	if GameData.product_by_id(String(mac["product_id"])).is_empty():
		return false
	if not _is_int(mac.get("stock", null)):
		return false
	var stock: int = int(mac["stock"])
	if stock < 0 or stock > GameData.MACHINE_CAPACITY:
		return false
	if not _is_finite(mac.get("price", null)) or float(mac["price"]) < 0.0:
		return false
	if not _is_finite(mac.get("condition", null)):
		return false
	var cond: float = float(mac["condition"])
	if cond < 0.0 or cond > 100.0:
		return false
	if typeof(mac.get("broken", null)) != TYPE_BOOL:
		return false
	return true


# Storico finanziario (campo opzionale v0.3.0): chiavi = id locazione (stringa),
# valori = Array di record giornalieri. Validazione strutturale: tipo, chiavi
# presenti e intervalli. Non muta nulla.
static func _validate_finanze(fin: Variant) -> bool:
	if typeof(fin) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = fin
	for loc_id in d:
		if typeof(loc_id) != TYPE_STRING:
			return false
		var recs: Variant = d[loc_id]
		if typeof(recs) != TYPE_ARRAY:
			return false
		for r in recs:
			if not _validate_finance_record(r):
				return false
	return true


static func _validate_finance_record(r: Variant) -> bool:
	if typeof(r) != TYPE_DICTIONARY:
		return false
	var rec: Dictionary = r
	if not _is_int(rec.get("day", null)) or int(rec["day"]) < 1:
		return false
	for key in ["revenue", "stock_cost", "rent", "maintenance"]:
		var v: Variant = rec.get(key, null)
		if not _is_finite(v) or float(v) < 0.0:
			return false
	return true


# Priorità di consegna (campo opzionale v0.8.3): chiavi = id locazione
# (stringa), valori = "high"/"normal"/"low". Validazione strutturale: tipo e
# valori ammissibili. Non muta nulla.
static func _validate_priorities(pri: Variant) -> bool:
	if typeof(pri) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = pri
	for loc_id in d:
		if typeof(loc_id) != TYPE_STRING:
			return false
		if typeof(d[loc_id]) != TYPE_STRING or String(d[loc_id]) not in ["high", "normal", "low"]:
			return false
	return true


# Un intero valido: int, oppure float a valore intero (il JSON può restituire
# entrambi). I float NON interi e i NaN/inf non sono accettati.
static func _is_int(v: Variant) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) == TYPE_FLOAT:
		return is_finite(v) and v == floorf(v)
	return false


static func _is_finite(v: Variant) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) == TYPE_FLOAT:
		return is_finite(v)
	return false


# --- File I/O ----------------------------------------------------------------

static func _read_snapshot(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"error": FileAccess.get_open_error(), "snapshot": {}, "recovered": false}
	var text := f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(text)
	if data == null:
		return {"error": ERR_FILE_CORRUPT, "snapshot": {}, "recovered": false}
	var err := validate_snapshot(data)
	if err != OK:
		return {"error": err, "snapshot": {}, "recovered": false}
	return {"error": OK, "snapshot": data, "recovered": false}


# Riparazione best effort del principale con i contenuti già validati del
# backup. Se la riscrittura fallisce, il backup resta valido per il load
# successivo: non si perdono comunque i progressi.
static func _repair_main(snapshot: Dictionary) -> void:
	if _write_file(save_path, JSON.stringify(snapshot)) != OK:
		push_warning("SaveSystem: impossibile riparare il salvataggio principale (il backup resta valido).")


static func _write_file(path: String, content: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(content)
	f.flush()
	var err: Error = f.get_error()
	f.close()
	return err


static func _file_exists(path: String) -> bool:
	var da := DirAccess.open(path.get_base_dir())
	return da != null and da.file_exists(path.get_file())


static func _remove(path: String) -> void:
	if not _file_exists(path):
		return
	var da := DirAccess.open(path.get_base_dir())
	if da != null:
		da.remove(path.get_file())


static func _backup_path() -> String:
	return save_path + ".bak"


static func _temp_path() -> String:
	return save_path + ".tmp"
