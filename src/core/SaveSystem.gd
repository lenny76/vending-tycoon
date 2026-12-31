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
# legacy in v1, seme procedurale in v4/v5); se presente è in [0, 2147483647].
#
# Schema 2: "hq_sites" contiene tutte le sedi possedute. Lettura schema 1:
# valida i limiti storici, poi converte la sede singola in una voce dell'array.
#
# Il campo "world_version" ammette v1/v2/v3/v4/v5. Lo schema non cambia:
# v3, v4 e v5 condividono i cataloghi, v4 e v5 rigenerano il layout dal
# seme salvato. Le sedi di v3/v4/v5 si salvano nello schema 2 (array
# hq_sites); nello schema 1 una sede non vuota è accettata solo in v2.
#
# Scrittura atomica: file temporaneo -> il salvataggio precedente diventa
# backup -> sostituzione del file principale. Se la sostituzione fallisce il
# salvataggio precedente viene ripristinato: non si perdono mai progressi.
#
# Recupero: se il salvataggio principale è corrotto o non valido si ripiega
# sul backup (se valido) e si tenta di riparare il principale.
#
# Percorsi: user:// funziona nativo e su web. `save_path` (autosave) e
# `manual_save_path` (slot manuale, checkpoint esplicito del giocatore) sono
# sovrascrivibili: i test usano percorsi isolati per non toccare i dati del
# giocatore. Le due scritture sono indipendenti: autosave e manuale non si
# toccano mai, tranne il ripristino del manuale, che copia however sullo slot
# autosave (mai viceversa).
#
# Operazioni atomiche/backup parametriche: scrittura, backup e recupero sono
# implementati una volta sola per percorso (_write_snapshot_at /
# _load_snapshot_at / _repair_main_at); le API pubbliche sono thin wrapper sui
# due slot, così autosave e manuale riusano la stessa logica senza swap
# globale dei percorsi.
# ---------------------------------------------------------------------------

const SCHEMA_VERSION := 2
const LEGACY_HQ_LEVELS := {"hq_centro": 1, "hq_quartiere": 2, "hq_periferia": 3}
# Limiti difensivi per il campo opzionale "commerciale": interi non negativi
# e bounded, cosi' un salvataggio corrotto non arriva a String()/int() su
# tipi composti o null.
const MAX_COMMERCIAL_DAY := 2147483647
const MAX_COMMERCIAL_DISTANCE := 1000000
const MAX_COMMERCIAL_DURATA := 100000
const MAX_COMMERCIAL_REP := 100
const MAX_COMMERCIAL_MACHINES := 64
const MAX_COMMERCIAL_BREAK_EVEN_UNITS := 1000000
const MAX_COMMERCIAL_CONSIDERED := 10000

# Percorso del salvataggio principale (autosave, sovrascrivibile dai test).
static var save_path := "user://vending_save.json"
# Percorso dello slot manuale (checkpoint esplicito, sovrascrivibile dai
# test): separato dall'autosave, nessuna delle due scritture tocca l'altra.
static var manual_save_path := "user://vending_manual_save.json"


# --- API ---------------------------------------------------------------------

static func save_exists() -> bool:
	return _exists_any(save_path)


# True se lo slot manuale esiste (principale o backup): la UI lo usa per
# abilitare il pulsante di caricamento, indipendentemente dalla sessione.
static func manual_save_exists() -> bool:
	return _exists_any(manual_save_path)


# Esistenza di uno slot (principale o backup) a un percorso dato.
static func _exists_any(path: String) -> bool:
	return _file_exists(path) or _file_exists(_backup_path(path))


# Scrittura atomica del salvataggio principale (autosave). Errore != OK =>
# il salvataggio precedente (se esisteva) è ancora intatto sul disco.
static func write_snapshot(snapshot: Dictionary) -> Error:
	return _write_snapshot_at(save_path, snapshot)


# Scrittura atomica dello slot manuale: identica all'autosave ma su percorso
# separato — l'autosave non viene mai toccato (né letto né riscritto).
static func write_manual_snapshot(snapshot: Dictionary) -> Error:
	return _write_snapshot_at(manual_save_path, snapshot)


# Scrittura atomica parametrica di uno slot: file temporaneo -> il file
# precedente a `path` diventa backup -> sostituzione. Se la sostituzione
# fallisce il file precedente viene ripristinato: non si perdono mai
# progressi.
static func _write_snapshot_at(path: String, snapshot: Dictionary) -> Error:
	var text := JSON.stringify(snapshot)
	var err := _write_file(_temp_path(path), text)
	if err != OK:
		return err
	var dir := path.get_base_dir()
	var da := DirAccess.open(dir)
	if da == null:
		_remove(_temp_path(path))
		return ERR_CANT_OPEN
	var save_name := path.get_file()
	var temp_name := _temp_path(path).get_file()
	var backup_name := _backup_path(path).get_file()
	# Metti da parte il file corrente: se la sostituzione fallisce potremo
	# ripristinarlo, senza perdere il contenuto precedente.
	var backup_moved := false
	if da.file_exists(save_name):
		if da.file_exists(backup_name):
			da.remove(backup_name)
		if da.rename(save_name, backup_name) == OK:
			backup_moved = true
	var rename_res: Error = da.rename(temp_name, save_name)
	if rename_res == OK:
		return OK
	_remove(_temp_path(path))
	if backup_moved:
		# Ripristina il file precedente: meglio tenerlo che perderlo.
		da.rename(backup_name, save_name)
	return rename_res


# Carica e valida il salvataggio principale (autosave). Ritorna:
#   {"error": OK, "snapshot": {...}, "recovered": bool}
# `recovered` è true se il principale era inutilizzabile e si è ripiegato
# sul backup (in tal caso il principale viene riparato, best effort).
static func load_snapshot() -> Dictionary:
	return _load_snapshot_at(save_path)


# Carica e valida lo slot manuale: stessa logica parametrica dell'autosave,
# su percorso separato (il recupero dal backup ripara il principale manuale,
# mai l'autosave).
static func load_manual_snapshot() -> Dictionary:
	return _load_snapshot_at(manual_save_path)


# Lettura parametrica di uno slot: principale a `path`, con recupero dal
# backup e riparazione best effort del principale.
static func _load_snapshot_at(path: String) -> Dictionary:
	var main_err := ERR_FILE_NOT_FOUND
	if _file_exists(path):
		var main := _read_snapshot(path)
		if main["error"] == OK:
			return main
		main_err = main["error"]
	if _file_exists(_backup_path(path)):
		var bak := _read_snapshot(_backup_path(path))
		if bak["error"] == OK:
			push_warning("SaveSystem: salvataggio %s non utilizzabile (%s), recupero dal backup." \
					% [path, error_string(main_err)])
			_repair_main_at(path, bak["snapshot"])
			bak["recovered"] = true
			return bak
	return {"error": main_err, "snapshot": {}, "recovered": false}


# Validazione strutturale dello snapshot: tipo e intervalli dei campi,
# IDs di prodotto/distributore coerenti con GameData. Non muta nulla.
static func validate_snapshot(data: Variant) -> Error:
	if typeof(data) != TYPE_DICTIONARY:
		return ERR_FILE_CORRUPT
	var dict: Dictionary = data
	if not _is_int(dict.get("schema_version", null)) or int(dict["schema_version"]) not in [1, SCHEMA_VERSION]:
		return ERR_FILE_CORRUPT
	if not _is_int(dict.get("day", null)) or int(dict["day"]) < 1:
		return ERR_FILE_CORRUPT
	if not _is_finite(dict.get("cash", null)):
		return ERR_FILE_CORRUPT
	if dict.has("bankrupt") and not dict["bankrupt"] is bool:
		return ERR_FILE_CORRUPT
	if dict.has("contabilita") and not _validate_accounting(dict["contabilita"]):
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
	# alternativi. Assente => salvataggi v0.4.x validi (seed 0).
	# Se presente, deve essere un intero valido in [0, 2147483647].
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
	# Mondi ammessi: v1 legacy, v2 espanso, v3 fisso, v4/v5 procedurale.
	var world: Variant = dict.get("world_version", GameData.LEGACY_WORLD)
	if not _is_int(world) or (int(world) != GameData.LEGACY_WORLD and not GameData.is_expanded_world(int(world))):
		return ERR_FILE_CORRUPT
	if dict.has("market_intel") and not _validate_market_intel(dict["market_intel"], int(world)):
		return ERR_FILE_CORRUPT
	# Campo opzionale: commerciale aziendale. Assente nei salvataggi
	# precedenti => bloccato/non assunto (compatibilita' legacy). Se presente,
	# valida struttura minima e id locazione del mondo.
	var commerciale_v: Variant = dict.get("commerciale", null)
	if commerciale_v != null and not _validate_commerciale(commerciale_v, int(world)):
		return ERR_FILE_CORRUPT
	if int(dict["schema_version"]) == 1:
		if not _validate_legacy_hq(dict, int(world)):
			return ERR_FILE_CORRUPT
	elif not _validate_hq_sites(dict.get("hq_sites", null), int(world)):
		return ERR_FILE_CORRUPT
	# Campi legacy della modalità carriera ("career_result", "goal_days"):
	# la modalità è stata rimossa. Gli snapshot nuovi non li scrivono; quelli
	# precedenti che li contengono restano validi e vengono ignorati al load.
	return OK


# --- Validazione interna -----------------------------------------------------

# Schema 1 (sede singola legacy): solo v2 supporta una sede storica nello
# schema 1. In v1 non ci sono sedi; in v3/v4/v5 si usa l'array dello schema 2.
static func _validate_legacy_hq(snapshot: Dictionary, world: int) -> bool:
	var id: Variant = snapshot.get("hq_site_id", "")
	if not id is String:
		return false
	if id != "":
		if world != GameData.CURRENT_WORLD or not LEGACY_HQ_LEVELS.has(id):
			return false
	var capacity := GameData.hq_capacity(int(LEGACY_HQ_LEVELS.get(id, 0)))
	for key in GameData.HQ_RESOURCE_KEYS:
		var count: Variant = snapshot.get("hq_" + key, 0)
		if not _valid_hq_count(count, int(capacity["storage" if key == "machines" else key])):
			return false
	return true


# Lotti sede validi per il mondo del salvataggio (issue #62): il catalogo è
# quello del mondo (v1 vuoto, v2 8 lotti, v3/v4/v5 8 + 4 nuovi). Un id fuori
# dal catalogo del mondo — es. hq_nord in un v2 o un lotto v2 in un v1 —
# corrompe.
static func _validate_hq_sites(sites: Variant, world: int) -> bool:
	var catalog := GameData.hq_sites_for_world(world)
	if not sites is Array or (catalog.is_empty() and not sites.is_empty()):
		return false
	var seen := {}
	for site in sites:
		if not site is Dictionary:
			return false
		var id: Variant = site.get("site_id")
		var level: Variant = site.get("level")
		if not id is String or not catalog.has(id) or seen.has(id):
			return false
		if not _is_int(level) or int(level) < 1 or int(level) > GameData.HQ_MAX_LEVEL:
			return false
		seen[id] = true
		var capacity := GameData.hq_capacity(int(level))
		for key in GameData.HQ_RESOURCE_KEYS:
			if not _valid_hq_count(site.get(key), int(capacity["storage" if key == "machines" else key])):
				return false
	return true


static func _valid_hq_count(count: Variant, limit: int) -> bool:
	return _is_int(count) and int(count) >= 0 and int(count) <= limit


# Solo dopo validate_snapshot. Elimina i campi dismessi e ricostruisce le
# voci con interi e ordine di catalogo, anche quando il JSON arriva riordinato.
static func _normalize_snapshot(snapshot: Dictionary) -> Dictionary:
	var sites := {}
	if int(snapshot["schema_version"]) == 1:
		var id := String(snapshot.get("hq_site_id", ""))
		if LEGACY_HQ_LEVELS.has(id):
			var entry := {"site_id": id, "level": LEGACY_HQ_LEVELS[id]}
			for key in GameData.HQ_RESOURCE_KEYS:
				entry[key] = int(snapshot.get("hq_" + key, 0))
			sites[id] = entry
	else:
		for raw in snapshot["hq_sites"]:
			var entry := {"site_id": raw["site_id"], "level": int(raw["level"])}
			for key in GameData.HQ_RESOURCE_KEYS:
				entry[key] = int(raw[key])
			sites[entry["site_id"]] = entry
	var normalized := snapshot.duplicate()
	normalized["schema_version"] = SCHEMA_VERSION
	# Ordine di catalogo del MONDO del salvataggio (issue #62): v2 => 8 lotti,
	# v3/v4/v5 => 8 v2 + 4 nuovi, così un load riordina sempre in modo stabile.
	var ordered := []
	for id in GameData.hq_sites_for_world(int(snapshot.get("world_version", GameData.LEGACY_WORLD))):
		if sites.has(id):
			ordered.append(sites[id])
	normalized["hq_sites"] = ordered
	normalized.erase("hq_site_id")
	for key in GameData.HQ_RESOURCE_KEYS:
		normalized.erase("hq_" + key)
	return normalized


static func _validate_accounting(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	for key in data:
		if not key is String or not _is_finite(data[key]) or float(data[key]) < 0.0:
			return false
	return true


static func _validate_location(entry: Variant) -> bool:
	if typeof(entry) != TYPE_DICTIONARY:
		return false
	var loc: Dictionary = entry
	if typeof(loc.get("id", null)) != TYPE_STRING:
		return false
	if typeof(loc.get("unlocked", null)) != TYPE_BOOL:
		return false
	var prestige: Variant = loc.get("prestige", 50.0)
	if not _is_finite(prestige) or float(prestige) < 0.0 or float(prestige) > 100.0:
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
	# Macchine: campo opzionale "machines" (Array canonico, una voce per
	# slot) e/o l'alias legacy "machine" (singola macchina o null).
	var machines_v: Variant = loc.get("machines", null)
	if machines_v != null:
		if typeof(machines_v) != TYPE_ARRAY:
			return false
		var max_m: int = _location_max_machines_for_id(String(loc["id"]))
		if int(machines_v.size()) > max_m:
			return false
		for m in machines_v:
			if not _validate_machine_dict(m):
				return false
	var m: Variant = loc.get("machine", null)
	if m == null:
		return true
	return _validate_machine_dict(m)


# Validazione di una singola macchina (campi: product_id, stock, price,
# condition, broken). Stessa regola per l'alias "machine" e per ogni
# elemento di "machines".
static func _validate_machine_dict(m: Variant) -> bool:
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


# max_machines di una locazione nel salvataggio: lookup GameData via
# location_def; id locazione ignoto => 4 (limite generico).
static func _location_max_machines_for_id(id: String) -> int:
	var def := GameData.location_def(id)
	if def.is_empty():
		return 4
	return int(def.get("max_machines", 1))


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
	if rec.has("logistics") and (not _is_finite(rec["logistics"]) or float(rec["logistics"]) < 0.0):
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


static func _validate_commerciale(data: Variant, world: int) -> bool:
	if not data is Dictionary:
		return false
	var d: Dictionary = data
	for flag in ["unlocked", "hired"]:
		if d.has(flag) and not d[flag] is bool:
			return false
	var unlocked := bool(d.get("unlocked", false))
	var hired := bool(d.get("hired", false))
	# Coerenza dello stato: assunto richiede sblocco; incarico attivo
	# richiede commerciale assunto.
	if hired and not unlocked:
		return false
	var ids := {}
	for loc in GameData.locations_for_world(world):
		ids[loc["id"]] = true
	for key in ["assignment", "last_report"]:
		if not d.has(key) or d[key] == null:
			continue
		if not d[key] is Dictionary:
			return false
		var e: Dictionary = d[key]
		if e.is_empty():
			continue
		if key == "assignment" and not hired:
			return false
		if not e.get("site_id", null) is String:
			return false
		for int_key in ["started_day", "due_day", "day", "resolved_day"]:
			if e.has(int_key) and not _is_int_in(e[int_key], 0, MAX_COMMERCIAL_DAY):
				return false
		if e.has("considered") and not _is_int_in(e["considered"], 0, MAX_COMMERCIAL_CONSIDERED):
			return false
		for bool_key in ["ready", "completed", "guaranteed", "recommended_accessible",
				"recommended_contract_affordable", "alternative_accessible"]:
			if e.has(bool_key) and not e[bool_key] is bool:
				return false
		for str_key in ["site_name", "reason", "disclaimer", "recommended_id",
				"recommendation_note", "alternative_reason"]:
			if e.has(str_key) and not e[str_key] is String:
				return false
		var candidates: Variant = e.get("candidates", [])
		if not candidates is Array:
			return false
		for candidate in candidates:
			if not _validate_commercial_candidate(candidate, ids):
				return false
	return true


static func _validate_commercial_candidate(candidate: Variant, ids: Dictionary) -> bool:
	if not candidate is Dictionary:
		return false
	var d: Dictionary = candidate
	var id: Variant = d.get("id", null)
	if not id is String or not ids.has(id):
		return false
	# Interi non negativi e bounded per i campi numerici del candidato.
	var int_bounds := {
		"distance": [0, MAX_COMMERCIAL_DISTANCE],
		"durata": [0, MAX_COMMERCIAL_DURATA],
		"rep_min": [0, MAX_COMMERCIAL_REP],
		"max_machines": [0, MAX_COMMERCIAL_MACHINES],
		"estimated_sales": [0, GameData.MACHINE_DAILY_CAP],
	}
	for int_key in int_bounds:
		if d.has(int_key):
			var bounds: Array = int_bounds[int_key]
			if not _is_int_in(d[int_key], int(bounds[0]), int(bounds[1])):
				return false
	for bool_key in ["guaranteed", "affordable_contract", "affordable_total"]:
		if d.has(bool_key) and not d[bool_key] is bool:
			return false
	for str_key in ["name", "tipo", "product_id", "product_name"]:
		if d.has(str_key) and not d[str_key] is String:
			return false
	if d.has("product_id") and String(d["product_id"]) != "" \
			and GameData.product_by_id(String(d["product_id"])).is_empty():
		return false
	for num_key in ["efficiency", "transport_cost", "canone_base", "patto", "daily_rent",
			"entry_cost", "contract_cost", "machine_cost", "total_entry_cost",
			"minimum_winning_bid", "contract_cash_required", "total_cash_required",
			"cash_available", "cash_shortfall",
			"sale_price", "stock_unit_cost", "unit_margin", "estimated_revenue",
			"estimated_stock_cost", "estimated_daily_cost", "estimated_daily_margin"]:
		if d.has(num_key) and not _is_finite(d[num_key]):
			return false
	# I nuovi importi di cassa non possono essere negativi.
	for nonneg_key in ["contract_cost", "machine_cost", "total_entry_cost",
			"minimum_winning_bid", "contract_cash_required", "total_cash_required",
			"cash_available", "cash_shortfall"]:
		if d.has(nonneg_key) and _is_finite(d[nonneg_key]) and float(d[nonneg_key]) < 0.0:
			return false
	if d.has("break_even_sales") and d["break_even_sales"] != null:
		if not _is_finite(d["break_even_sales"]) or float(d["break_even_sales"]) < 0.0:
			return false
	if d.has("break_even_units") and d["break_even_units"] != null:
		if not _is_int_in(d["break_even_units"], 0, MAX_COMMERCIAL_BREAK_EVEN_UNITS):
			return false
	if d.has("demand"):
		if not d["demand"] is Dictionary:
			return false
		for pid in d["demand"]:
			if not pid is String or GameData.product_by_id(pid).is_empty():
				return false
			var item: Variant = d["demand"][pid]
			if not item is Dictionary:
				return false
			if not item.has("interested") or not _is_finite(item["interested"]) \
					or float(item["interested"]) < 0.0:
				return false
			if not item.has("sales") or not _is_int_in(item["sales"], 0, GameData.MACHINE_DAILY_CAP):
				return false
			if not item.has("revenue") or not _is_finite(item["revenue"]) \
					or float(item["revenue"]) < 0.0:
				return false
	if d.has("assumptions"):
		if not d["assumptions"] is Dictionary:
			return false
		var a: Dictionary = d["assumptions"]
		if a.has("day") and not _is_int_in(a["day"], 0, MAX_COMMERCIAL_DAY):
			return false
		for str_key in ["rent_basis", "price_basis", "stock_cost_basis", "transport_basis",
				"break_even_formula", "excluded_costs", "entry_cost_basis", "cash_basis"]:
			if a.has(str_key) and not a[str_key] is String:
				return false
		if a.has("guaranteed") and not a["guaranteed"] is bool:
			return false
		for k in ["daily_rent", "transport_cost", "sale_price", "stock_unit_cost", "unit_margin"]:
			if a.has(k) and not _is_finite(a[k]):
				return false
	return true


static func _validate_market_intel(intel: Variant, world: int) -> bool:
	if not intel is Dictionary:
		return false
	# Le chiavi sono id di locazione del mondo del salvataggio (issue #62).
	var ids := {}
	for loc in GameData.locations_for_world(world):
		ids[loc["id"]] = true
	for id in intel:
		if not id is String or not ids.has(id):
			return false
		var expiry: Variant = intel[id]
		if not _is_int(expiry) or expiry < 1 or (expiry is float and expiry >= 9223372036854775808.0):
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


# Intero valido compreso tra lower e upper (estremi inclusi). Controlla il
# range anche prima della conversione a int per evitare overflow da float
# enormi provenienti da JSON.
static func _is_int_in(v: Variant, lower: int, upper: int) -> bool:
	if not _is_int(v):
		return false
	if typeof(v) == TYPE_FLOAT:
		if float(v) < float(lower) or float(v) > float(upper):
			return false
	var n := int(v)
	return n >= lower and n <= upper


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
	return {"error": OK, "snapshot": _normalize_snapshot(data), "recovered": false}


# Riparazione best effort del principale di uno slot con i contenuti già
# validati del backup. Se la riscrittura fallisce, il backup resta valido per
# il load successivo: non si perdono comunque i progressi.
static func _repair_main_at(path: String, snapshot: Dictionary) -> void:
	if _write_file(path, JSON.stringify(snapshot)) != OK:
		push_warning("SaveSystem: impossibile riparare il salvataggio %s (il backup resta valido)." % path)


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


static func _backup_path(path: String) -> String:
	return path + ".bak"


static func _temp_path(path: String) -> String:
	return path + ".tmp"
