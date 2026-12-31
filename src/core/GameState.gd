extends Node

# ---------------------------------------------------------------------------
# GameState (autoload "Game"): contiene tutto lo stato della partita e la
# logica di economia. Emitted "changed" a ogni mutazione così la UI si aggiorna.
#
# Concessioni: ogni locazione si possiede tramite una concessione —
#   - luoghi pubblici: bando (asta del canone giornaliero);
#   - luoghi privati: accordo diretto (patto una tantum).
# Le concessioni scadono: il giorno esatto della scadenza è ancora
# produttivo (incassi e canone); dal giorno successivo la concessione è
# sospesa per GRACE_DAYS giorni di grazia per il rinnovo, poi si perde
# la locazione e il distributore.
#
# Salvataggio (v0.2.0): dopo start_new_game()/load_saved_game() ogni
# mutazione che emette "changed" viene salvata automaticamente (autosave).
# La UI usa anche save_game() in modo esplicito (es. a fine modifica del
# cursore prezzo, che non emette "changed"). In caso di errore di scrittura
# viene emesso save_failed(error); il salvataggio precedente resta intatto.
#
# Slot manuale (checkpoint esplicito, separato dall'autosave):
# has_manual_save()/save_manual_game()/load_manual_game() usano un percorso
# dedicato (SaveSystem.manual_save_path) e non toccano mai l'autosave,
# salvo il ripristino: load_manual_game() valida lo snapshot, lo copia in
# modo atomico sullo slot autosave e solo DOPO applica lo stato in memoria,
# emettendo "changed" una volta (come load_saved_game). In caso di errore
# di scrittura manuale l'errore è solo riportato: save_failed resta
# riservato ai fallimenti dell'autosave. Una nuova partita preserva lo slot
# manuale.
#
# Economia (v0.3.0): storico finanziario mobile per locazione (ultimi 7
# giorni). location_finances(id) riporta il margine OPERATIVO della
# locazione: contano solo rifornimenti e riparazioni (attribuiti al giorno
# della transazione) e i canoni giornalieri. Acquisto distributori, patti
# e rinnovi sono investimenti una tantum: restano fuori dal margine.
# Lo storico è il campo OPZIONALE "finanze" dello snapshot: i salvataggi
# v1 senza questo campo restano validi (storico vuoto).
# La simulazione del giorno è deterministica: il rischio guasto è seeded
# per (giorno, locazione), quindi le simulazioni headless sono riproducibili.
#
# Varietà (v0.5.0): campo "seed" di partita, base deterministica per i
# layout di mappa alternativi. Semina 0 = layout predefinito/legacy
# (compatibilità con le partite v0.4.x). Campo OPZIONALE nello snapshot,
# come "finanze": SCHEMA_VERSION resta 1 e i salvataggi senza "seed"
# restano validi (caricano con seed 0). Il seme governa layout e calendario;
# rival_bid e _breakdown_roll restano deterministici su (giorno, locazione).
#
# Loop vero (v0.6.0): forecast_for_product() stima in modo PURE (nessuna
# mutazione, nessun RNG) la domanda di un prodotto in una locazione, con
# macchina "nuova" e prezzo di listino — proposta sola-lettura per la UI.
# Il bando è a offerta libera (first-price): chi vince paga la PROPRIA
# offerta; le offerte non positive (<= 0) vengono rifiutate senza addebito.
# I delta di reputazione della simulazione sono costanti di GameData
# (REP_SOLD_OUT_BONUS, REP_NOSALE_PENALTY, REP_LOSS_PENALTY). Nessun campo
# nuovo nello snapshot: SCHEMA_VERSION resta 1.
#
# Priorità e riepilogo consegne (v0.8.3): ogni locazione con distributore
# può avere una priorità di consegna ("high"/"normal"/"low", default
# "normal") che ordina il piano del giro automatico PRIMA delle scorte e
# degli id (delivery_capacity). Le priorità si impostano con
# set_delivery_priority(), si persistono nel campo OPZIONALE "priorita"
# dello snapshot (i salvataggi v1 senza il campo restano validi: tutto
# normale), si azzerano con la nuova partita e con la perdita della
# concessione (un nuovo distributore riparte da "normal").
# last_delivery_report è il consuntivo GIORALIERO del giro automatico
# (day, stops, missed con ragione in italiano, cost reale): è solo in
# memoria, NON si persiste; si svuota con nuova partita, caricamento e
# nei giorni senza sede, per non mostrare mai un riepilogo obsoleto.
#
# Sedi multiple: il lotto è uniforme, livello e risorse appartengono alla sede.
# ---------------------------------------------------------------------------

signal changed
signal save_failed(error: Error)

const MAX_LOG_LINES := 60
const CityRhythm := preload("res://src/core/CityRhythm.gd")
const RoadDistance := preload("res://src/core/RoadDistance.gd")
# Finestra mobile di location_finances: ultimi N giorni, giorno corrente incluso.
const FINANCE_WINDOW_DAYS := 7
const HQ_FINANCE_ID := "@sede"
const FINANCE_COLUMNS := ["revenue", "stock_cost", "rent", "maintenance", "logistics"]
const HIGH_PRICE_RATIO := 1.25
const OPERATING_COUNTERS := ["revenue", "resale", "stock_cost", "rent", "maintenance",
	"hq_cost", "market_survey", "other_expenses", "logistics"]
const INVESTMENT_COUNTERS := ["invest_machine", "invest_hq", "invest_vehicles",
	"invest_staff", "invest_techs", "invest_contracts"]
# Valori validi della priorità di consegna (v0.8.3), dall'ordine di scelta
# più urgente a quello meno urgente.
const DELIVERY_PRIORITIES := ["high", "normal", "low"]
# Ragioni italiane del riepilogo consegne (v0.8.3): perché un cliente è
# rimasto scoperto. Carico/fermate le assegna il piano (delivery_capacity),
# assenza squadra e cassa le applica il giro automatico (_auto_deliver).
const MISS_REASON_NO_TEAM := "nessuna squadra operativa in sede"
const MISS_REASON_STOPS := "fermate esaurite: il giro ha raggiunto il numero massimo di soste"
const MISS_REASON_LOAD := "carico esaurito: la squadra non può portare altre unità"
const MISS_REASON_CASH := "cassa insufficiente per scorte e trasporti"
const MISS_REASON_UNREACHABLE := "senza collegamento stradale con una sede operativa"
# Issue #58: il residuo minimo è stato rinviato dalla guardia degli split:
# una sosta aggiuntiva per poche unità costerebbe più del suo valore.
const MISS_REASON_DEFERRED := "rifornimento minimo rinviato: la sosta aggiuntiva costerebbe troppo"
const COMMERCIAL_DISCLAIMER := "Stime non garantite: domanda, canone e costi sono ipotesi dichiarate, non risultati certi. Le stime non includono ammortamento del distributore, stipendi (commerciale e sede), imprevisti e investimenti."

# Budget iniziale: unico punto di verità GameData.STARTING_CASH (v0.8.3,
# in sviluppo: i test di economia/salvataggio lo aspettano come cassa di
# partenza di una nuova partita).
var cash := GameData.STARTING_CASH
var day := 1
# Bancarotta (issue #20): il saldo non può andare in negativo;
# se la cassa resta a 0 (o inferiore) la partita è dichiarata bancarotta.
var bankrupt := false
var reputation := 50.0

# Seme di partita (v0.5.0): genera layout di mappa alternativi in modo
# deterministico (stesso seme => stesso layout). 0 = layout predefinito/
# legacy, come i salvataggi v0.4.x. Campo OPZIONALE nello snapshot: assente
# => 0. Usato anche dal calendario (vedi header).
var seed := 0
var world_version := GameData.LEGACY_WORLD
# site_id -> {level, vehicles, staff, technicians, machines}, solo possedute.
var hq_sites: Dictionary = {}

var locations: Array = []
var market_intel: Dictionary = {}
var log_lines: Array[String] = []

# Priorità di consegna per locazione (v0.8.3): chiavi = id locazione, valori
# "high"/"normal"/"low". Assente => "normal". Persistita nel campo
# OPZIONALE "priorita" dello snapshot; azzerata alla perdita della
# concessione (vedi _release_location) e con la nuova partita.
var delivery_priorities: Dictionary = {}

# Consuntivo dell'ultimo giro automatico di consegne (v0.8.3), SOLO in
# memoria (non si persiste): {"day": int, "stops": Array di
# {id,name,site_id,units,lines,distance,efficiency,stock_cost,transport_cost,cost},
# "missed": Array di {id,name,units,reason}, "stock_cost", "transport_cost",
# "cost", "sites"}. Vuoto finché non c'è stata una sessione con sede; si svuota a
# nuova partita, al caricamento e nei giorni senza sede.
var last_delivery_report: Dictionary = {}

# Commerciale aziendale (unico): stato persistito nel campo OPZIONALE
# "commerciale" dello snapshot. Chiavi:
#   unlocked    sblocco storico permanente (non torna mai false);
#   hired       assunto, stipendio giornaliero addebitato con la sede;
#   assignment  incarico attivo ({} se nessuno), matura al prossimo giorno;
#   last_report ultimo report pronto ({} se nessuno).
# Salario: GameData.COMMERCIAL_SALARY/giorno, senza fee, contabilizzato in
# hq_cost e nel conto @sede come gli altri stipendi.
var commerciale: Dictionary = _new_commerciale()

# Storico finanziario mobile per locazione (v0.3.0). Chiave: id locazione;
# valore: Array di record giornalieri, uno per giorno con attività:
#   {"day": int, "revenue": float, "stock_cost": float, "rent": float,
#    "maintenance": float, "logistics": float}
# I costi una tantum (acquisto distributore, patto, rinnovo) NON finiscono
# qui: sono investimenti, non costi operativi ricorrenti. I record più vecchi
# della finestra vengono scartati a ogni advance_day per tenere il salvataggio
# leggero. Campo opzionale nello snapshot: compatibile con i v1 precedenti.
var finanze_storico: Dictionary = {}

# Totali di cassa dell'intera partita, indipendenti dalla finestra mobile.
var _accounting := _new_accounting(GameData.STARTING_CASH)

# Autosave attivo solo dopo start_new_game()/load_saved_game().
var _session_active := false
# Sospende l'autosave durante i "changed" emessi da start/load, per non
# riscrivere subito il file appena creato/caricato.
var _autosave_suspended := false


func _ready() -> void:
	_init_locations()
	changed.connect(_on_game_changed)


# Autosave generico: dopo start/load, ogni mutazione (e ogni advance_day)
# che emette "changed" persiste lo stato.
func _on_game_changed() -> void:
	if _autosave_suspended or not _session_active:
		return
	_persist()


# --- Salvataggio / ripresa ---------------------------------------------------

func has_saved_game() -> bool:
	return SaveSystem.save_exists()


# Avvia esplicitamente una nuova partita: azzera i dati, abilita
# l'autosave e salva. La scrittura è atomica: se il salvataggio fallisce
# il file del salvataggio precedente resta intatto (e l'errore viene
# riportato sia come valore di ritorno sia via save_failed).
# Il parametro seed (v0.5.0) fissa il seme di partita: se omesso o 0 ne
# genera uno casuale in [1, 2000000000]; se fornito viene usato con clamp
# difensivo in [0, 2147483647]. In caso di scrittura fallita anche il seme
# viene ripristinato al valore precedente, come le altre variabili.
func is_bankrupt() -> bool:
	return bankrupt


func start_new_game(seed: int = 0) -> Error:
	var previous_cash := cash
	var previous_bankrupt := bankrupt
	var previous_accounting := _accounting
	var previous_day := day
	var previous_reputation := reputation
	var previous_locations := locations.duplicate()
	var previous_log := log_lines.duplicate()
	var previous_finanze: Dictionary = finanze_storico.duplicate(true)
	var previous_seed := self.seed
	var previous_world := world_version
	var previous_hq := hq_sites.duplicate(true)
	var previous_priorities: Dictionary = delivery_priorities.duplicate()
	var previous_intel: Dictionary = market_intel.duplicate()
	var previous_report: Dictionary = last_delivery_report.duplicate(true)
	var previous_commerciale: Dictionary = commerciale.duplicate(true)
	_reset_state()
	# Nuova partita: mondo più recente disponibile (v5). Il salvataggio
	# subito sotto viene riscritto con questo mondo; se la scrittura fallisce,
	# il rollback ripristina anche mondo e locazioni precedenti.
	world_version = GameData.LATEST_WORLD
	_init_locations()
	self.seed = _resolve_seed(seed)
	_log_calendar()
	var err := SaveSystem.write_snapshot(_build_snapshot())
	if err != OK:
		cash = previous_cash
		bankrupt = previous_bankrupt
		_accounting = previous_accounting
		day = previous_day
		reputation = previous_reputation
		locations = previous_locations
		log_lines.assign(previous_log)
		finanze_storico = previous_finanze
		self.seed = previous_seed
		world_version = previous_world
		hq_sites = previous_hq
		delivery_priorities = previous_priorities
		market_intel = previous_intel
		last_delivery_report = previous_report
		commerciale = previous_commerciale
		save_failed.emit(err)
		return err
	_session_active = true
	_autosave_suspended = true
	changed.emit()  # la UI si aggiorna allo stato nuovo, senza raddoppiare il salvataggio
	_autosave_suspended = false
	return OK


# Risolve il seme di partita (v0.5.0): argomento omesso o 0 => seme casuale
# in [1, 2000000000] estratto da un RandomNumberGenerator dedicato (niente
# randi() globale, per non toccare il flusso deterministico della
# simulazione). Argomento fornito => usato con clamp difensivo in
# [0, 2147483647]; un seme 0 salvato è procedurale in v4, legacy in v1.
func _resolve_seed(requested: int) -> int:
	if requested == 0:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		return rng.randi_range(1, 2000000000)
	return clampi(requested, 0, 2147483647)


# Riprende la partita salvata: valida prima di cambiare stato; solo se la
# validazione passa applica lo snapshot ed emette "changed". In caso di
# errore lo stato corrente non viene toccato.
func load_saved_game() -> Error:
	var result: Dictionary = SaveSystem.load_snapshot()
	var err: Error = result["error"]
	if err != OK:
		return err
	_apply_loaded_snapshot(result["snapshot"])
	return OK


# Salvataggio esplicito (usato dalla UI, es. a fine modifica del cursore
# prezzo). Prima di start/load è un no-op che ritorna OK: non c'è ancora
# una sessione da persistere.
func save_game() -> Error:
	if not _session_active:
		return OK
	return _persist()


func _persist() -> Error:
	var err := SaveSystem.write_snapshot(_build_snapshot())
	if err != OK:
		save_failed.emit(err)
	return err


# --- Slot manuale (checkpoint esplicito, separato dall'autosave) --------------

# True se esiste uno slot manuale (principale o backup): la UI lo usa per
# abilitare il pulsante di caricamento, anche senza sessione attiva.
func has_manual_save() -> bool:
	return SaveSystem.manual_save_exists()


# Persiste lo snapshot della sessione attiva nello slot manuale SENZA toccare
# l'autosave (e viceversa): scrittura atomica, se fallisce lo slot manuale
# precedente resta intatto. Prima di start/load è un no-op che ritorna OK
# (nessuna sessione da persistere, come save_game). L'errore di scrittura è
# solo riportato come valore di ritorno: save_failed resta riservato ai
# fallimenti dell'autosave.
func save_manual_game() -> Error:
	if not _session_active:
		return OK
	return SaveSystem.write_manual_snapshot(_build_snapshot())


# Riprende la partita dallo slot manuale: valida prima di toccare memoria e
# autosave; la copia atomica sullo slot autosave avviene PRIMA di applicare
# lo snapshot. Applica come load_saved_game ed emette "changed" una volta.
# In caso di errore lo stato corrente, lo slot manuale e l'autosave
# precedente restano intatti (nessuna partita o slot perso).
func load_manual_game() -> Error:
	var result: Dictionary = SaveSystem.load_manual_snapshot()
	var err: Error = result["error"]
	if err != OK:
		return err
	var snapshot: Dictionary = result["snapshot"]
	# Copia atomica sull'autosave prima di mutare la memoria: se la scrittura
	# fallisce, memoria e slot manuale restano intatti e l'errore è solo
	# riportato (niente save_failed: riservato all'autosave).
	var copy_err := SaveSystem.write_snapshot(snapshot)
	if copy_err != OK:
		return copy_err
	_apply_loaded_snapshot(snapshot)
	return OK


# Applica uno snapshot già validato alla memoria di gioco e notifica la UI:
# usato da load_saved_game e load_manual_game. Emette "changed" UNA volta
# con l'autosave sospeso, così il file appena scritto/copiato non viene
# riscritto subito, e abilita la sessione (autosave) come start/load.
func _apply_loaded_snapshot(snapshot: Dictionary) -> void:
	day = int(snapshot["day"])
	cash = float(snapshot["cash"])
	bankrupt = bool(snapshot.get("bankrupt", false))
	# Il passato di un salvataggio legacy non è ricostruibile dalla cassa.
	_accounting = _new_accounting(0.0, snapshot.get("contabilita", {}))
	reputation = clampf(float(snapshot["reputation"]), 0.0, 100.0)
	# La vecchia modalità carriera è stata rimossa: eventuali campi legacy
	# presenti nello snapshot vengono ignorati (vedi SaveSystem.validate_snapshot).
	# Seme di partita (v0.5.0): campo OPZIONALE. Assente (salvataggi
	# v0.4.x) o null => 0, layout predefinito/legacy. Copia difensiva: la
	# validazione strutturale è già avvenuta in SaveSystem.validate_snapshot.
	var raw_seed: Variant = snapshot.get("seed", 0)
	if raw_seed == null:
		seed = 0
	else:
		seed = clampi(int(raw_seed), 0, 2147483647)
	world_version = int(snapshot.get("world_version", GameData.LEGACY_WORLD))
	hq_sites = {}
	for entry in snapshot.get("hq_sites", []):
		var site := _new_hq(int(entry["level"]))
		for key in GameData.HQ_RESOURCE_KEYS:
			site[key] = int(entry[key])
		hq_sites[String(entry["site_id"])] = site
	_apply_snapshot(snapshot)
	_session_active = true
	_autosave_suspended = true
	changed.emit()
	_autosave_suspended = false


func _reset_state() -> void:
	bankrupt = false
	cash = GameData.STARTING_CASH
	_accounting = _new_accounting(GameData.STARTING_CASH)
	day = 1
	reputation = 50.0
	seed = 0  # start_new_game lo riassegna subito dopo (o ne genera uno casuale)
	world_version = GameData.CURRENT_WORLD
	hq_sites.clear()
	delivery_priorities.clear()
	market_intel.clear()
	last_delivery_report = {}
	commerciale = _new_commerciale()
	log_lines.clear()
	finanze_storico.clear()
	_init_locations()


# Snapshot dello stato mutabile: le definizioni statiche (GameData) NON
# vengono serializzate, vengono ricostruite in _apply_snapshot.
func _build_snapshot() -> Dictionary:
	var locs: Array = []
	for loc in locations:
		# Snapshot multi-macchina (issue #10): "machines" e' l'Array
		# canonico; "machine" e' l'alias legacy di machines[0] (o null).
		var machines: Array = []
		if loc.has("machines") and loc["machines"] is Array:
			for m in loc["machines"]:
				machines.append({
					"product_id": String(m["product_id"]),
					"stock": int(m["stock"]),
					"price": float(m["price"]),
					"condition": float(m["condition"]),
					"broken": bool(m["broken"]),
				})
		var machine = null
		if not machines.is_empty():
			machine = machines[0]
		var c: Dictionary = loc["concessione"]
		locs.append({
			"id": String(loc["id"]),
			"unlocked": bool(loc["unlocked"]),
			"prestige": float(loc["prestige"]),
			"machines": machines,
			"machine": machine,
			"concessione": {
				"attiva": bool(c["attiva"]),
				"scaduta": bool(c["scaduta"]),
				"canone": float(c["canone"]),
				"scade_al": int(c["scade_al"]),
				"rinnovi": int(c["rinnovi"]),
			},
		})
	return {
		"schema_version": SaveSystem.SCHEMA_VERSION,
		"day": day,
		"cash": cash,
		"bankrupt": bankrupt,
		"contabilita": _accounting.duplicate(),
		"reputation": reputation,
		"seed": seed,
		"world_version": world_version,
		"hq_sites": _serialize_hq_sites(),
		"locations": locs,
		"market_intel": market_intel.duplicate(),
		"finanze": _serialize_finanze(),
		"priorita": _serialize_priorities(),
		"commerciale": _serialize_commerciale(),
		"log_lines": log_lines.duplicate(),
	}


func _serialize_hq_sites() -> Array:
	var sites := []
	for id in owned_hq_ids():
		var site: Dictionary = hq_sites[id].duplicate()
		site["site_id"] = id
		sites.append(site)
	return sites


# Serializza lo storico finanziario in una forma stabile e verificabile.
# I chiavi sono gli id locazione; i valori sono Array di record (vedi
# finanze_storico). I float vengono arrotondati a 2 decimali per tenere il
# file piccolo e i round-trip deterministici.
func _serialize_finanze() -> Dictionary:
	var out := {}
	for loc_id in finanze_storico:
		var recs: Array = []
		for r in finanze_storico[loc_id]:
			recs.append({
				"day": int(r["day"]),
				"revenue": _round2(float(r["revenue"])),
				"stock_cost": _round2(float(r["stock_cost"])),
				"rent": _round2(float(r["rent"])),
				"maintenance": _round2(float(r["maintenance"])),
				"logistics": _round2(float(r.get("logistics", 0.0))),
			})
		out[String(loc_id)] = recs
	return out


# Serializza le priorità di consegna non standard (v0.8.3): solo le voci
# diverse da "normal" (il default), per tenere il file piccolo. Assente nel
# caricamento => tutto "normal" (compatibilità con i salvataggi v1).
func _serialize_priorities() -> Dictionary:
	var out := {}
	for loc_id in delivery_priorities:
		var priority := String(delivery_priorities[loc_id])
		if priority != "normal":
			out[String(loc_id)] = priority
	return out


static func _round2(v: float) -> float:
	return snappedf(v, 0.01)


# Ricostruisce le locazioni dalle definizioni GameData e ci applica sopra
# lo stato salvato, per ID stabile di locazione. Le locazioni sconosciute
# nel salvataggio vengono ignorate; quelle mancanti restano allo stato
# iniziale (compatibilità con content change).
func _apply_snapshot(snapshot: Dictionary) -> void:
	_init_locations()
	var saved: Dictionary = {}
	for entry in snapshot["locations"]:
		saved[String(entry["id"])] = entry
	for loc in locations:
		var id: String = loc["id"]
		if not saved.has(id):
			continue
		var entry: Dictionary = saved[id]
		loc["unlocked"] = bool(entry["unlocked"])
		loc["prestige"] = float(entry.get("prestige", 50.0))
		var c: Dictionary = loc["concessione"]
		var ec: Dictionary = entry["concessione"]
		c["attiva"] = bool(ec["attiva"])
		c["scaduta"] = bool(ec["scaduta"])
		c["canone"] = float(ec["canone"])
		c["scade_al"] = int(ec["scade_al"])
		c["rinnovi"] = int(ec["rinnovi"])
		if entry.has("machines") and entry["machines"] is Array:
			loc["machines"] = []
			for em in entry["machines"]:
				loc["machines"].append({
					"product_id": String(em["product_id"]),
					"stock": int(em["stock"]),
					"price": float(em["price"]),
					"condition": float(em["condition"]),
					"broken": bool(em["broken"]),
				})
		elif entry.has("machine") and entry["machine"] != null:
			var em: Dictionary = entry["machine"]
			loc["machines"] = [{
				"product_id": String(em["product_id"]),
				"stock": int(em["stock"]),
				"price": float(em["price"]),
				"condition": float(em["condition"]),
				"broken": bool(em["broken"]),
			}]
		# Risincronizza l'alias legacy dopo il rebuild delle macchine.
		_sync_machine_alias(loc)
	log_lines.clear()
	for line in snapshot["log_lines"]:
		log_lines.append(String(line))
	while log_lines.size() > MAX_LOG_LINES:
		log_lines.pop_front()
	_apply_finanze(snapshot.get("finanze", null))
	_apply_priorities(snapshot.get("priorita", null))
	_apply_commerciale(snapshot.get("commerciale", null))
	market_intel = snapshot.get("market_intel", {}).duplicate()
	_prune_market_intel()
	# Il consuntivo delle consegne vive solo in memoria (non si persiste):
	# dopo un caricamento non c'è un giro di oggi da mostrare, e il primo
	# advance_day lo riscrive.
	last_delivery_report = {}
	# Compatibilita' salvataggi: una rete gia' idonea sblocca il commerciale
	# anche al primo caricamento, senza sporcare il registro.
	_refresh_commerciale_unlock(false)


# Ripristina lo storico finanziario dallo snapshot. Il campo è OPZIONALE:
# assente (snapshot v1 precedenti) o null => storico vuoto. La validazione
# strutturale è già avvenuta in SaveSystem.validate_snapshot prima che
# _apply_snapshot venga chiamato; qui copiamo in modo difensivo.
func _apply_finanze(fin: Variant) -> void:
	finanze_storico.clear()
	if fin == null or typeof(fin) != TYPE_DICTIONARY:
		return
	var d: Dictionary = fin
	for loc_id in d:
		var recs: Array = []
		for r in d[loc_id]:
			recs.append({
				"day": int(r["day"]),
				"revenue": float(r["revenue"]),
				"stock_cost": float(r["stock_cost"]),
				"rent": float(r["rent"]),
				"maintenance": float(r["maintenance"]),
				"logistics": float(r.get("logistics", 0.0)),
			})
		finanze_storico[String(loc_id)] = recs


# Ripristina le priorità di consegna dallo snapshot (campo OPZIONALE
# "priorita"). Assente o null => nessuna voce memorizzata: delivery_priority
# restituisce il default "normal" per ogni locazione. La validazione
# strutturale è già avvenuta in SaveSystem.validate_snapshot.
func _apply_priorities(pri: Variant) -> void:
	delivery_priorities.clear()
	if pri == null or typeof(pri) != TYPE_DICTIONARY:
		return
	var d: Dictionary = pri
	for loc_id in d:
		delivery_priorities[String(loc_id)] = String(d[loc_id])


func _init_locations() -> void:
	locations.clear()
	# Catalogo del mondo: v1 => 6, v2 => 48, v3/v4 => 72 locazioni.
	var definitions := GameData.locations_for_world(world_version)
	for loc in definitions:
		locations.append({
			"id": loc["id"],
			"name": loc["name"],
			"traffic": int(loc["traffic"]),
			"ritmo": loc.get("ritmo", []),
			"tipo": String(loc["tipo"]),
			"canone_base": float(loc.get("canone", 0.0)),
			"patto": float(loc.get("patto", 0.0)),
			"rep_min": int(loc.get("rep_min", 0)),
			"preferiti": loc["preferiti"],
			"durata": int(loc["durata"]),
			"unlocked": false,
			"prestige": 50.0,
			"machines": [],
			"machine": null,
			"max_machines": int(loc.get("max_machines", 1)),
			"concessione": {
				"attiva": false,
				"scaduta": false,
				"canone": 0.0,
				"scade_al": 0,
				"rinnovi": 0,
			},
		})


# --- Accessori --------------------------------------------------------------

func _location(id: String) -> Dictionary:
	for loc in locations:
		if loc["id"] == id:
			return loc
	return {}


# max_machines della locazione (valore da GameData, fallback 1).
func _location_max_machines(loc: Dictionary) -> int:
	if loc.has("max_machines"):
		return int(loc["max_machines"])
	var def := GameData.location_def(String(loc["id"]))
	return int(def.get("max_machines", 1))


# Mantiene l'alias legacy "machine" (= machines[0] o null) sincronizzato.
func _sync_machine_alias(loc: Dictionary) -> void:
	if loc.has("machines") and loc["machines"] is Array:
		if loc["machines"].is_empty():
			loc["machine"] = null
		else:
			loc["machine"] = loc["machines"][0]


# Macchina allo slot indicato ({} se fuori range o slot non valido).
func _machine_at(loc: Dictionary, slot: int) -> Dictionary:
	if loc.is_empty() or not loc.has("machines") or not loc["machines"] is Array:
		return {}
	if slot < 0 or slot >= int(loc["machines"].size()):
		return {}
	return loc["machines"][slot]


# --- Macchine per locazione (v0.9, multi-distributori) ----------------------
# Ogni locazione ha un potenziale di macchine (max_machines da GameData).
# Lo stato macchine è canonico in loc["machines"] (Array di dict, in ordine
# degli slot); loc["machine"] è l'alias legacy di machines[0] (stessa
# reference) e viene mantenuto sincronizzato in ogni operazione.


# Numero di macchine installate nella locazione.
func machine_count(location_id: String) -> int:
	var loc := _location(location_id)
	if loc.is_empty() or not loc.has("machines") or not loc["machines"] is Array:
		return 0
	return int(loc["machines"].size())


# max_machines della locazione (da GameData, fallback 1).
func location_max_machines(location_id: String) -> int:
	var loc := _location(location_id)
	if loc.is_empty():
		return 1
	return _location_max_machines(loc)


# Macchina allo slot indicato: {} se la locazione è sconosciuta, non ha
# macchine o lo slot è fuori range.
func machine_at(location_id: String, slot := 0) -> Dictionary:
	var loc := _location(location_id)
	return _machine_at(loc, slot)


# Rimuove la macchina allo slot (compattando l'array e risincronizzando
# l'alias) e la riporta in magazzino della sede (issue #22). Richiede una
# sede posseduta con un posto libero nel magazzino: senza sede o a magazzino
# pieno la rimozione viene rifiutata e la macchina resta al suo posto.
# NESSUN rimborso in cassa: il distributore torna in magazzino (la vendita
# per cassa resta gestita da manage_warehouse(site_id, "sell")).
# Compatibilità mondo legacy (v1, senza lotti sede né magazzino): resta il
# comportamento storico del rimborso in cassa.
func remove_machine(location_id: String, slot := 0, site_id := "") -> bool:
	var loc := _location(location_id)
	if loc.is_empty() or not loc.has("machines") or not loc["machines"] is Array:
		return false
	if slot < 0 or slot >= int(loc["machines"].size()):
		return false
	if not GameData.is_expanded_world(world_version):
		var legacy_machines: Array = loc["machines"]
		legacy_machines.remove_at(slot)
		_sync_machine_alias(loc)
		_book_cash("resale", GameData.MACHINE_WAREHOUSE_RESALE)
		_log("Distributore rimosso da %s (+€%.2f)." % [loc["name"], GameData.MACHINE_WAREHOUSE_RESALE])
		changed.emit()
		return true
	var warehouse := _warehouse_for_return(site_id)
	if not has_hq() or (not site_id.is_empty() and not hq_sites.has(site_id)):
		_log("Serve una sede con posto in magazzino per riporre il distributore: acquistane una nella Sede.")
		changed.emit()
		return false
	if warehouse.is_empty():
		_log("Magazzino pieno: vendi un distributore dal magazzino o libera un posto nella sede.")
		changed.emit()
		return false
	var machines: Array = loc["machines"]
	machines.remove_at(slot)
	_sync_machine_alias(loc)
	hq_sites[warehouse]["machines"] += 1
	_log("Distributore rimosso da %s: torna in magazzino." % loc["name"])
	changed.emit()
	return true


# --- Concessioni: bando (pubblico) e accordo (privato) ----------------------

func rival_bid(loc_id: String) -> float:
	# Offerta del concorrente per il bando: deterministica per (giorno,
	# locazione), così chiudere e riaprire il bando non cambia il numero.
	return _rival_bid_on_day(loc_id, day)


# Offerta rivale deterministica per un giorno esplicito: usata dal bando
# corrente e dalle stime del commerciale alla data di risoluzione.
func _rival_bid_on_day(loc_id: String, on_day: int) -> float:
	var loc := _location(loc_id)
	if loc.is_empty():
		return 0.0
	var rng := RandomNumberGenerator.new()
	var h: int = absi(str(loc_id).hash())
	rng.seed = (on_day * 7919 + h) % 2147483647
	var base := float(loc["canone_base"])
	return snappedf(base * rng.randf_range(GameData.RIVAL_MIN, GameData.RIVAL_MAX), 0.5)


func submit_bid(loc_id: String, offer: float) -> void:
	var loc := _location(loc_id)
	if loc.is_empty() or loc["unlocked"] or String(loc["tipo"]) != "pubblico":
		return
	# Guardia v0.6: il bando è a offerta libera, ma un'offerta non positiva
	# non è ammessa: nessun addebito e nessun cambio di stato, solo un log.
	if not is_finite(offer) or offer <= 0.0:
		_log("Offerta non valida per il bando di %s: serve un'offerta positiva." % loc["name"])
		changed.emit()
		return
	if reputation < float(loc["rep_min"]):
		_log("Bando di %s: requisiti non soddisfatti (reputazione %d < %d)." \
				% [loc["name"], int(reputation), int(loc["rep_min"])])
		changed.emit()
		return
	# Asta a offerta libera (first-price): sotto il rivale si perde (nessun
	# addebito); a partire dal rivale si vince e si paga la PROPRIA offerta,
	# non quella del concorrente.
	var rival := rival_bid(loc_id)
	if offer < rival - 0.001:
		_log("Bando perso per %s: il concorrente offriva €%.2f/giorno. Riprova domani." \
				% [loc["name"], rival])
		changed.emit()
		return
	if cash < offer:
		_log("Fondi insufficienti per il primo canone di %s (€%.2f)." % [loc["name"], offer])
		changed.emit()
		return
	_book_cash("invest_contracts", -offer)
	_activate_concession(loc, int(loc["durata"]))
	var c: Dictionary = loc["concessione"]
	c["canone"] = offer
	_log("Bando vinto: %s — canone €%.2f/giorno per %d giorni." \
			% [loc["name"], offer, int(loc["durata"])])
	_refresh_commerciale_unlock()
	changed.emit()


func sign_agreement(loc_id: String) -> void:
	var loc := _location(loc_id)
	if loc.is_empty() or loc["unlocked"] or String(loc["tipo"]) != "privato":
		return
	var patto := float(loc["patto"])
	if cash < patto:
		_log("Fondi insufficienti per l'accordo a %s (serve €%.2f)." % [loc["name"], patto])
		changed.emit()
		return
	_book_cash("invest_contracts", -patto)
	_activate_concession(loc, int(loc["durata"]))
	_log("Accordo firmato: %s — patto una tantum €%.2f, contratto %d giorni." \
			% [loc["name"], patto, int(loc["durata"])])
	_refresh_commerciale_unlock()
	changed.emit()


func _activate_concession(loc: Dictionary, durata: int) -> void:
	loc["unlocked"] = true
	var c: Dictionary = loc["concessione"]
	c["attiva"] = true
	c["scaduta"] = false
	c["scade_al"] = day + durata


func _concession_operates_on(loc: Dictionary, on_day: int) -> bool:
	var c: Dictionary = loc["concessione"]
	return bool(loc["unlocked"]) and bool(c["attiva"]) and not bool(c["scaduta"]) \
			and on_day <= int(c["scade_al"])


func renew_cost(loc_id: String) -> float:
	var loc := _location(loc_id)
	if loc.is_empty():
		return 0.0
	if String(loc["tipo"]) == "pubblico":
		var c: Dictionary = loc["concessione"]
		return float(c["canone"]) * GameData.RENEW_PUBLIC_RENTS
	return float(loc["patto"]) * GameData.RENEW_PRIVATE_FRAC


func renew_concession(loc_id: String) -> void:
	var loc := _location(loc_id)
	if loc.is_empty() or not bool(loc["concessione"]["scaduta"]):
		return
	var fee := renew_cost(loc_id)
	if cash < fee:
		_log("Fondi insufficienti per il rinnovo di %s (€%.2f)." % [loc["name"], fee])
		changed.emit()
		return
	_book_cash("invest_contracts", -fee)
	var c: Dictionary = loc["concessione"]
	c["scaduta"] = false
	c["scade_al"] = day + int(loc["durata"])
	c["rinnovi"] = int(c["rinnovi"]) + 1
	_log("Concessione rinnovata: %s (-€%.2f) — valida fino al giorno %d." \
			% [loc["name"], fee, int(c["scade_al"])])
	_refresh_commerciale_unlock()
	changed.emit()


func abandon_concession(loc_id: String) -> void:
	var loc := _location(loc_id)
	if loc.is_empty() or not bool(loc["concessione"]["scaduta"]):
		return
	_release_location(loc)
	_log("Hai rinuniciato alla concessione di %s: il distributore è stato rimosso." % loc["name"])
	changed.emit()


func _release_location(loc: Dictionary) -> void:
	loc["unlocked"] = false
	# Il potenziale di macchine passa con la concessione: al ripristino
	# (nuova partita / load) le macchine tornano a essere piatte.
	loc["machines"] = []
	loc["machine"] = null
	# La priorità appartiene alla concessione: perso il distributore, un
	# nuovo installatore riparte dal default "normal" (nessuna eredità).
	delivery_priorities.erase(String(loc["id"]))
	var c: Dictionary = loc["concessione"]
	c["attiva"] = false
	c["scaduta"] = false
	c["canone"] = 0.0
	c["scade_al"] = 0


# --- Contabilità cumulativa e finanze per locazione ---------------------------

static func _new_accounting(peak: float, saved: Dictionary = {}) -> Dictionary:
	var totals := {"peak_cash": float(saved.get("peak_cash", peak))}
	for key in OPERATING_COUNTERS + INVESTMENT_COUNTERS:
		totals[key] = float(saved.get(key, 0.0))
	return totals


func _update_cash(balance: float) -> void:
	cash = balance
	_accounting["peak_cash"] = maxf(float(_accounting["peak_cash"]), cash)


func _book_cash(category: String, delta: float) -> void:
	if delta != 0.0:
		_accounting[category] += absf(delta)
		_update_cash(cash + delta)


# Restituisce una copia: nessuna modifica al riepilogo può toccare lo stato.
func accounting_summary() -> Dictionary:
	var out := _accounting.duplicate()
	var detail := {}
	var investments := 0.0
	for key in INVESTMENT_COUNTERS:
		detail[key] = out[key]
		investments += float(out[key])
		out.erase(key)
	var income := float(out["revenue"]) + float(out["resale"])
	var expenses := float(out["stock_cost"]) + float(out["rent"]) \
			+ float(out["maintenance"]) + float(out["hq_cost"]) + float(out["logistics"]) \
			+ float(out["market_survey"]) + float(out["other_expenses"]) + investments
	var residual := 0.0
	var hq_names := PackedStringArray()
	for id in owned_hq_ids():
		var offer := hq_offer(id)
		residual += float(offer["resale"])
		hq_names.append(String(offer["name"]))
	var concessions := 0
	var machines := 0
	for loc in locations:
		if _concession_operates_on(loc, day):
			concessions += 1
		for machine in loc["machines"]:
			machines += 1
			if not bool(machine["broken"]):
				residual += GameData.MACHINE_WAREHOUSE_RESALE
	out.merge({
		"income_total": income, "expenses_total": expenses, "result": income - expenses,
		"investments": investments, "invest_detail": detail,
		"cash": cash, "days": day, "reputation": reputation,
		"avg_income": income / maxf(1.0, day), "avg_expenses": expenses / maxf(1.0, day),
		"residual_value": residual, "active_concessions": concessions, "machines": machines,
		"hq_name": ", ".join(hq_names),
		"hq_count": hq_names.size(),
	})
	return out

# Riepilogo finanziario MOBILE degli ultimi FINANCE_WINDOW_DAYS giorni
# (giorno corrente incluso) per una locazione. Chiavi numeriche:
#   revenue     incassi delle vendite;
#   stock_cost  costo dei rifornimenti (giorno della transazione);
#   rent        canoni giornalieri (solo luoghi pubblici, giorno per giorno);
#   maintenance costo di riparazioni e multe igieniche (giorno della transazione);
#   logistics   trasporti del giro automatico (aggregati su @sede);
#   net         revenue - stock_cost - rent - maintenance - logistics.
# Solo costi OPERATIVI: acquisto distributori, patti e rinnovi sono
# investimenti una tantum e restano fuori dal margine. Un id sconosciuto
# (o senza storico) restituisce zeri.
func location_finances(id: String) -> Dictionary:
	var out := {"revenue": 0.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0,
		"logistics": 0.0, "net": 0.0}
	if not finanze_storico.has(id):
		return out
	var min_day: int = day - FINANCE_WINDOW_DAYS + 1
	for r in finanze_storico[id]:
		if int(r["day"]) < min_day or int(r["day"]) > day:
			continue
		for key in FINANCE_COLUMNS:
			out[key] += float(r.get(key, 0.0))
	out["net"] = out["revenue"] - out["stock_cost"] - out["rent"] - out["maintenance"] - out["logistics"]
	return out


# Giorni consecutivi, anche senza movimenti (compresi quelli prima dell'apertura).
# Il conto @sede registra il mantenimento in maintenance e i viaggi in logistics.
func _finance_rows(first_day: int, last_day: int) -> Array:
	var rows: Array = []
	for date in range(first_day, last_day + 1):
		rows.append({"day": date, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0,
			"maintenance": 0.0, "hq_cost": 0.0, "logistics": 0.0, "net": 0.0})
	for id in finanze_storico:
		for record in finanze_storico[id]:
			var date := int(record["day"])
			if date < first_day or date > last_day:
				continue
			var row: Dictionary = rows[date - first_day]
			for key in FINANCE_COLUMNS:
				var column := "hq_cost" if id == HQ_FINANCE_ID and key == "maintenance" else String(key)
				row[column] += float(record.get(key, 0.0))
	for row in rows:
		row["net"] = row["revenue"] - row["stock_cost"] - row["rent"] - row["maintenance"] \
			- row["hq_cost"] - row["logistics"]
	return rows


func weekly_balance() -> Dictionary:
	var rows := _finance_rows(day - FINANCE_WINDOW_DAYS + 1, day)
	var out := {"days": rows, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0,
		"hq_cost": hq_cost_7d(), "logistics": 0.0}
	for row in rows:
		for key in FINANCE_COLUMNS:
			out[key] += row[key]
	out["fixed"] = out["rent"] + out["hq_cost"]
	out["variable"] = out["stock_cost"] + out["maintenance"] + out["logistics"]
	out["net"] = out["revenue"] - out["fixed"] - out["variable"]
	return out


# Record finanziario del giorno corrente per una locazione (lo crea se
# assente). Ritorna una REFERENZA al dizionario memorizzato: le mutazioni
# valgono in place.
func _finance_record(loc_id: String) -> Dictionary:
	if not finanze_storico.has(loc_id):
		finanze_storico[loc_id] = []
	var recs: Array = finanze_storico[loc_id]
	for r in recs:
		if int(r["day"]) == day:
			return r
	var rec := {"day": day, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0,
		"maintenance": 0.0, "logistics": 0.0}
	recs.append(rec)
	return rec


# Scarta i record fuori finestra: il giorno è monotono e location_finances
# non può mai leggere più indietro, così il salvataggio resta leggero.
func _prune_finanze() -> void:
	var min_day: int = day - FINANCE_WINDOW_DAYS + 1
	for loc_id in finanze_storico.keys():
		var kept: Array = []
		for r in finanze_storico[loc_id]:
			if int(r["day"]) >= min_day:
				kept.append(r)
		if kept.is_empty():
			finanze_storico.erase(loc_id)
		else:
			finanze_storico[loc_id] = kept


static func _new_hq(level: int) -> Dictionary:
	return {"level": level, "vehicles": 0, "staff": 0, "technicians": 0, "machines": 0}


func owned_hq_ids() -> Array:
	var ids := []
	# Catalogo del mondo in ordine: v2 => 8 lotti, v3/v4 => 8 + 4
	# nuovi; v1 catalogo vuoto => nessuna sede (come prima).
	var catalog := GameData.hq_sites_for_world(world_version)
	for id in catalog:
		if hq_sites.has(id):
			ids.append(id)
	return ids


func has_hq() -> bool:
	return not GameData.hq_sites_for_world(world_version).is_empty() and not hq_sites.is_empty()


func _hq_resource_total(key: String) -> int:
	var total := 0
	for id in owned_hq_ids():
		total += int(hq_sites[id][key])
	return total


func _hq_teams(site: Dictionary) -> int:
	return mini(int(site["vehicles"]), int(site["staff"]))


# Diagnostica squadre (issue #64 follow-up): spiega perché una sede può avere
# risorse ma zero squadre attive. Serve un furgone E un operatore per squadra.
# Stringa corta ("mancano furgoni" / "manca un operatore") o vuota se ok.
func hq_team_shortage(site_id: String) -> String:
	if not has_hq() or not hq_sites.has(site_id):
		return ""
	var site: Dictionary = hq_sites[site_id]
	var vehicles := int(site["vehicles"])
	var staff := int(site["staff"])
	if vehicles > 0 and staff > 0:
		return ""
	if staff > 0 and vehicles <= 0:
		return "mancano furgoni"
	if vehicles > 0 and staff <= 0:
		return "manca un operatore"
	return ""


func hq_team_issue(site_id: String) -> String:
	if not has_hq() or not hq_sites.has(site_id):
		return ""
	var shortage := hq_team_shortage(site_id)
	if shortage.is_empty():
		return ""
	var site: Dictionary = hq_sites[site_id]
	var staff := int(site["staff"])
	var vehicles := int(site["vehicles"])
	if shortage == "mancano furgoni":
		return "%d operatori ma nessun furgone in questa sede: le squadre attive sono 0. Sposta qui un furgone o comprane uno." % staff
	return "%d furgoni ma nessun operatore in questa sede: le squadre attive sono 0. Sposta qui un operatore o assumine uno." % vehicles


func hq_offer(site_id: String) -> Dictionary:
	var catalog := GameData.hq_sites_for_world(world_version)
	if not catalog.has(site_id):
		return {}
	var owned := hq_sites.has(site_id)
	var site: Dictionary = hq_sites.get(site_id, _new_hq(0))
	var level := int(site["level"])
	var upgrade := GameData.hq_upgrade_cost(level)
	var resources := {}
	for key in GameData.HQ_RESOURCE_KEYS:
		resources[key] = int(site[key])
	var resale := 0.0
	if owned:
		var invested := GameData.HQ_LOT_PRICE
		for previous_level in range(1, level):
			invested += GameData.hq_upgrade_cost(previous_level)
		resale = _round2(invested * GameData.HQ_RESALE_FRACTION
			+ int(site["vehicles"]) * GameData.VEHICLE_RESALE
			+ int(site["machines"]) * GameData.MACHINE_WAREHOUSE_RESALE)
	return {
		"owned": owned, "level": level, "max_level": GameData.HQ_MAX_LEVEL,
		"name": catalog[site_id]["name"], "price": GameData.HQ_LOT_PRICE,
		"can_buy": not owned and cash >= GameData.HQ_LOT_PRICE, "resale": resale,
		"upgrade_cost": upgrade, "can_upgrade": upgrade > 0.0 and cash >= upgrade,
		"capacity": GameData.hq_capacity(level), "resources": resources,
		"teams": _hq_teams(site), "daily_cost": hq_site_daily_cost(site_id),
		"radius": GameData.hq_radius(level), "upkeep": GameData.hq_upkeep(level),
	}


func buy_hq(site_id: String) -> bool:
	var offer := hq_offer(site_id)
	if not bool(offer.get("can_buy", false)):
		return false
	hq_sites[site_id] = _new_hq(1)
	_book_cash("invest_hq", -GameData.HQ_LOT_PRICE)
	_log("Sede acquistata: %s (-€%.2f)." % [offer["name"], GameData.HQ_LOT_PRICE])
	_refresh_commerciale_unlock()
	changed.emit()
	return true


func upgrade_hq(site_id: String) -> bool:
	var offer := hq_offer(site_id)
	if not bool(offer.get("can_upgrade", false)):
		return false
	var level := int(offer["level"]) + 1
	hq_sites[site_id]["level"] = level
	_book_cash("invest_hq", -float(offer["upgrade_cost"]))
	_log("%s potenziata al livello %d (raggio %d tile)." % [offer["name"], level, GameData.hq_radius(level)])
	changed.emit()
	return true


func sell_hq(site_id: String) -> bool:
	var offer := hq_offer(site_id)
	if not bool(offer.get("owned", false)):
		return false
	hq_sites.erase(site_id)
	_book_cash("resale", float(offer["resale"]))
	if not has_hq():
		last_delivery_report = {}
	_cancel_commercial_assignment_for_site(site_id, "sede rimossa")
	_log("Sede venduta: %s (+€%.2f)." % [offer["name"], offer["resale"]])
	changed.emit()
	return true


func transfer_hq(from_id: String, to_id: String) -> bool:
	var catalog := GameData.hq_sites_for_world(world_version)
	var trade_in := _round2(GameData.HQ_LOT_PRICE * GameData.HQ_RESALE_FRACTION)
	if not has_hq() or not catalog.has(from_id) or not hq_sites.has(from_id) or hq_sites.has(to_id) \
			or not catalog.has(to_id) or cash < GameData.HQ_LOT_PRICE - trade_in:
		return false
	hq_sites[to_id] = hq_sites[from_id]
	hq_sites.erase(from_id)
	_cancel_commercial_assignment_for_site(from_id, "sede trasferita")
	# Il picco di cassa non deve includere il ricavo transitorio di permuta.
	_accounting["resale"] += trade_in
	_accounting["invest_hq"] += GameData.HQ_LOT_PRICE
	_update_cash(cash - (GameData.HQ_LOT_PRICE - trade_in))
	_log("Sede trasferita da %s a %s (-€%.2f)." % [catalog[from_id]["name"],
		catalog[to_id]["name"], GameData.HQ_LOT_PRICE - trade_in])
	changed.emit()
	return true


func move_hq_resources(from_id: String, to_id: String, amounts: Dictionary, preview := false) -> bool:
	if not has_hq() or from_id == to_id or not hq_sites.has(from_id) or not hq_sites.has(to_id):
		return false
	var source: Dictionary = hq_sites[from_id]
	var target: Dictionary = hq_sites[to_id]
	var capacity := GameData.hq_capacity(int(target["level"]))
	var total := 0
	for key in amounts:
		if not GameData.HQ_RESOURCE_KEYS.has(key) or not amounts[key] is int:
			return false
		var amount := int(amounts[key])
		var limit := int(capacity["storage" if key == "machines" else key])
		if amount < 0 or amount > int(source[key]) or amount > limit - int(target[key]):
			return false
		total += amount
	if not preview and total > 0:
		for key in amounts:
			source[key] -= amounts[key]
			target[key] += amounts[key]
		_refresh_commerciale_unlock()
		changed.emit()
	return true


func hq_site_daily_cost(site_id: String) -> float:
	var site: Dictionary = hq_sites.get(site_id, {})
	if not has_hq() or site.is_empty():
		return 0.0
	return GameData.hq_upkeep(int(site["level"])) + int(site["vehicles"]) * GameData.VEHICLE_UPKEEP \
		+ int(site["staff"]) * GameData.STAFF_WAGE + int(site["technicians"]) * GameData.TECHNICIAN_WAGE


func hq_daily_cost() -> float:
	var total := 0.0
	for id in owned_hq_ids():
		total += hq_site_daily_cost(id)
	# Stipendio del commerciale aziendale: costo ricorrente di sede, senza fee.
	if bool(commerciale.get("hired", false)):
		total += GameData.COMMERCIAL_SALARY
	return total


func warehouse_space(site_id: String) -> int:
	var site: Dictionary = hq_sites.get(site_id, {})
	if not has_hq() or site.is_empty():
		return 0
	return 2 * int(site["level"]) - int(site["machines"])


# Fallback per i chiamanti che non specificano il magazzino: prima sede
# utilizzabile in ordine di catalogo. Il lotto esplicito non fa fallback.
func _warehouse_for_install(site_id: String) -> String:
	for id in owned_hq_ids():
		if (site_id.is_empty() or site_id == id) and int(hq_sites[id]["machines"]) > 0:
			return id
	return ""


func _warehouse_for_return(site_id: String) -> String:
	for id in owned_hq_ids():
		if (site_id.is_empty() or site_id == id) and warehouse_space(id) > 0:
			return id
	return ""

func hq_cost_7d() -> float:
	return float(location_finances(HQ_FINANCE_ID)["maintenance"])


func manage_warehouse(site_id: String, action: String, preview := false) -> bool:
	var site: Dictionary = hq_sites.get(site_id, {})
	if not has_hq() or site.is_empty():
		return false
	var capacity := GameData.hq_capacity(int(site["level"]))
	match action:
		"buy":
			if cash < GameData.MACHINE_COST or site["machines"] >= int(capacity["storage"]):
				return false
			if not preview:
				site["machines"] += 1
				_book_cash("invest_machine", -GameData.MACHINE_COST)
				_log("Distributore acquistato per il magazzino (-€%.2f)." % GameData.MACHINE_COST)
		"sell":
			if site["machines"] <= 0:
				return false
			if not preview:
				site["machines"] -= 1
				_book_cash("resale", GameData.MACHINE_WAREHOUSE_RESALE)
				_log("Distributore venduto dal magazzino (+€%.2f)." % GameData.MACHINE_WAREHOUSE_RESALE)
		_:
			return false
	if not preview:
		changed.emit()
	return true


func manage_hq(site_id: String, action: String, preview := false) -> bool:
	var site: Dictionary = hq_sites.get(site_id, {})
	if not has_hq() or site.is_empty():
		return false
	var capacity := GameData.hq_capacity(int(site["level"]))
	var delta := 0.0
	var category := ""
	var text := ""
	match action:
		"buy_van":
			if site["vehicles"] >= int(capacity["vehicles"]) or cash < GameData.VEHICLE_PRICE:
				return false
			delta = -GameData.VEHICLE_PRICE
			category = "invest_vehicles"
			text = "Furgone acquistato"
			if not preview:
				site["vehicles"] += 1
		"sell_van":
			if site["vehicles"] <= 0:
				return false
			delta = GameData.VEHICLE_RESALE
			category = "resale"
			text = "Furgone venduto"
			if not preview:
				site["vehicles"] -= 1
		"hire":
			# Issue #48: nessun operatore senza furgone. Le squadre sono
			# min(furgoni, operatori): serve un furgone libero, oltre ai posti
			# della sede e alla cassa.
			if site["staff"] >= int(capacity["staff"]) or site["staff"] >= site["vehicles"] \
					or cash < GameData.STAFF_HIRE_COST:
				return false
			delta = -GameData.STAFF_HIRE_COST
			category = "invest_staff"
			text = "Operatore assunto"
			if not preview:
				site["staff"] += 1
		"dismiss":
			if site["staff"] <= 0:
				return false
			text = "Operatore congedato"
			if not preview:
				site["staff"] -= 1
		"hire_tech":
			if site["technicians"] >= int(capacity["technicians"]) or cash < GameData.TECHNICIAN_HIRE_COST:
				return false
			delta = -GameData.TECHNICIAN_HIRE_COST
			category = "invest_techs"
			text = "Tecnico assunto"
			if not preview:
				site["technicians"] += 1
		"dismiss_tech":
			if site["technicians"] <= 0:
				return false
			text = "Tecnico congedato"
			if not preview:
				site["technicians"] -= 1
		_:
			return false
	if not preview:
		_book_cash(category, delta)
		_log("%s (%+.2f €)." % [text, delta])
		_refresh_commerciale_unlock()
		changed.emit()
	return true


# --- Priorità di consegna (v0.8.3) ----------------------------------------------

# Priorità di consegna di una locazione: "high"/"normal"/"low" (default
# "normal"). Locazione sconosciuta o senza voce memorizzata => "normal".
func delivery_priority(location_id: String) -> String:
	if delivery_priorities.has(location_id):
		return String(delivery_priorities[location_id])
	return "normal"


# Imposta la priorità di consegna. Riuscita solo con locazione nota e
# distributore installato; il valore deve essere in DELIVERY_PRIORITIES.
# Ritorna true (ed emette "changed", con autosave) solo se la priorità CAMBIA
# davvero: le chiamate ridondanti sono no-op.
func set_delivery_priority(location_id: String, priority: String) -> bool:
	var loc := _location(location_id)
	if loc.is_empty() or machine_count(location_id) <= 0:
		return false
	if not DELIVERY_PRIORITIES.has(priority):
		return false
	if delivery_priority(location_id) == priority:
		return false
	delivery_priorities[location_id] = priority
	_log("Priorità di consegna per %s: %s." % [loc["name"], _priority_label(priority)])
	changed.emit()
	return true


# Etichetta italiana della priorità (registro only, mai persistita).
static func _priority_label(priority: String) -> String:
	match priority:
		"high":
			return "alta"
		"low":
			return "bassa"
		_:
			return "normale"


# Linee di consegna per una locazione: le unità assegnate alla locazione
# vengono distribuite tra le sue macchine non rotte con scorte
# mancanti, in ordine di slot, ciascuna fino alla capienza
# (MACHINE_CAPACITY). Una macchina rotta non viene rifornita.
func _location_delivery_lines(loc_id: String, units: int, on_day := -1) -> Array:
	var lines: Array = []
	if units <= 0:
		return lines
	var loc := _location(loc_id)
	if loc.is_empty():
		return lines
	var machines: Array = loc["machines"] if loc.has("machines") else []
	var remaining := int(units)
	for i in range(machines.size()):
		if remaining <= 0:
			break
		var m: Dictionary = machines[i]
		if bool(m["broken"]):
			continue
		var stock: int = int(m["stock"])
		if stock >= GameData.MACHINE_CAPACITY:
			continue
		var cap: int = GameData.MACHINE_CAPACITY - stock
		var u: int = mini(cap, remaining)
		if u > 0:
			var prod := GameData.product_by_id(String(m["product_id"]))
			lines.append({"slot": i, "product_id": String(m["product_id"]),
				"units": u, "cost": stock_purchase_cost(prod, u, on_day)})
			remaining -= u
	return lines


# Issue #58: domanda giornaliera prevista di una locazione a scaffali pieni
# (ogni macchina non rotta carica): base del confronto della guardia contro
# gli split minimi costosi. Pura: nessuna mutazione di stato.
func _predicted_daily_sales(loc_id: String, on_day: int) -> int:
	var loc := _location(loc_id)
	if loc.is_empty():
		return 0
	var full_stock := {}
	var machines: Array = loc["machines"] if loc.has("machines") else []
	for i in range(machines.size()):
		if not bool(machines[i]["broken"]):
			full_stock[i] = GameData.MACHINE_CAPACITY
	var total := 0
	var sales := _location_sales(loc, on_day, false, full_stock)
	for slot in sales:
		total += int(sales[slot])
	return total


# Piano teorico in testa (usato nei preventivi), giro finanziabile in
# "effective". Un'insufficienza di cassa annulla il giro intero.
# L'ordine di rifornimento segue la priorità di consegna (alta → normale →
# bassa), a parità di priorità le macchine più povere di scorte, a parità di
# scorte gli id alfabetici. Il cliente ipotetico del preventivo (candidate_id,
# macchina appena installata e vuota) conta come priorità "normal".
# Issue #58: prima di aprire una sosta aggiuntiva per un cliente, la guardia
# contro gli split minimi costosi confronta il residuo con la domanda
# giornaliera prevista della locazione a scaffali pieni (_predicted_daily_sales).
func delivery_capacity(on_day: int, candidate_id := "") -> Dictionary:
	var by_site := _delivery_sites(on_day)
	var teams := 0
	for site in by_site.values():
		teams += int(site["teams"])
	var candidates: Array[Dictionary] = []
	var hypothetical_id := ""
	for loc in locations:
		if not _concession_operates_on(loc, on_day):
			continue
		var machines: Array = loc["machines"] if loc.has("machines") else []
		if machines.is_empty():
			continue
		# Solo le macchine non rotte possono essere rifornite.
		var attivi: Array = []
		for i in range(machines.size()):
			if not bool(machines[i]["broken"]):
				attivi.append(i)
		if attivi.is_empty():
			continue
		# Almeno una macchina non rotta con stock <= metà capacità (soglia
		# attuale): la locazione è candidata al rifornimento.
		var sotto_soglia := false
		for i in attivi:
			if int(machines[i]["stock"]) <= GameData.MACHINE_CAPACITY / 2.0:
				sotto_soglia = true
				break
		if not sotto_soglia:
			continue
		# Macchine non rotte con scorte mancanti: definiscono stock (min)
		# e need (somma delle unità mancanti).
		var stock_min: int = GameData.MACHINE_CAPACITY
		var need: int = 0
		var price: float = 0.0
		for i in attivi:
			var st: int = int(machines[i]["stock"])
			if st < GameData.MACHINE_CAPACITY:
				if st < stock_min:
					stock_min = st
				need += GameData.MACHINE_CAPACITY - st
				if price <= 0.0:
					var prod := GameData.product_by_id(String(machines[i]["product_id"]))
					price = stock_unit_cost(prod, on_day)
		if need <= 0:
			continue
		candidates.append({"id": loc["id"], "name": loc["name"], "stock": stock_min,
			"need": need, "price": price,
			"priority": delivery_priority(String(loc["id"]))})
	# Il preventivo del contratto ipotizza la macchina standard appena
	# installata e vuota, senza comprare il contratto né alterare le scorte.
	if not candidate_id.is_empty():
		var candidate := _location(candidate_id)
		if not candidate.is_empty() and not candidate["unlocked"]:
			hypothetical_id = candidate_id
			candidates.append({"id": candidate_id, "name": candidate["name"], "stock": 0,
				"need": GameData.MACHINE_CAPACITY, "price": stock_unit_cost(GameData.product_by_id("water"), on_day),
				"priority": "normal"})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := DELIVERY_PRIORITIES.find(String(a["priority"]))
		var pb := DELIVERY_PRIORITIES.find(String(b["priority"]))
		if pa != pb:
			return pa < pb
		if int(a["stock"]) != int(b["stock"]):
			return int(a["stock"]) < int(b["stock"])
		return String(a["id"]) < String(b["id"]))
	var stops: Array[Dictionary] = []
	var missed: Array[Dictionary] = []
	var units_total := 0
	var stock_total := 0.0
	var transport_total := 0.0
	var needed := 0
	for customer in candidates:
		var id := String(customer["id"])
		var demand := int(customer["need"])
		needed += demand
		var unassigned := demand
		var pending := _location_delivery_lines(id, demand, on_day) if id != hypothetical_id else [
			{"slot": 0, "product_id": "water", "units": demand,
				"cost": stock_purchase_cost(GameData.product_by_id("water"), demand, on_day)}]
		var choices := []
		var connected_sites := []
		# Una sede può fare al massimo una sosta per cliente. Le chiavi di
		# spareggio non cambiano per le altre sedi dopo ogni assegnazione.
		for site_id in by_site:
			var site: Dictionary = by_site[site_id]
			if int(site["teams"]) == 0:
				continue
			var distance := hq_road_distance(site_id, id)
			if distance < 0:
				continue
			connected_sites.append(site)
			if site["stops"].size() >= int(site["max_stops"]):
				continue
			var efficiency := RoadDistance.efficiency(distance, GameData.hq_radius(int(hq_sites[site_id]["level"])))
			var remaining := float(site["remaining"])
			# Consumo frazionario (unità/efficienza); tolleranza solo per
			# neutralizzare l'errore floating point sui confini interi.
			var available := floori(remaining * efficiency + 1e-8)
			if available > 0:
				choices.append({"site_id": site_id, "distance": distance, "efficiency": efficiency,
					"remaining": remaining, "available": available})
		choices.sort_custom(_delivery_site_precedes)
		var line_index := 0
		var line_used := 0
		# Issue #58: guardia contro gli split minimi costosi. first_units
		# resta -1 finché non esiste una prima sosta reale per il cliente;
		# predicted_demand (domanda giornaliera a scaffali pieni) è calcolata
		# al primo uso della guardia.
		var first_units := -1
		var predicted_demand := -1
		var split_deferred := false
		for choice in choices:
			if unassigned == 0:
				break
			if first_units >= 0 and unassigned <= GameData.SPLIT_GUARD_MAX_UNITS:
				var extra_transport := RoadDistance.transport_cost(int(choice["distance"]))
				if extra_transport > GameData.SPLIT_GUARD_MIN_TRANSPORT:
					if predicted_demand < 0:
						# Il cliente ipotetico del preventivo non è ancora
						# attivo: domanda prevista nulla, ogni sosta minima
						# aggiuntiva è rinviabile.
						predicted_demand = 0 if id == hypothetical_id else _predicted_daily_sales(id, on_day)
					if first_units >= predicted_demand:
						split_deferred = true
						continue
			var units := mini(unassigned, int(choice["available"]))
			var lines := []
			var stock_cost := 0.0
			var to_assign := units
			while to_assign > 0:
				var source: Dictionary = pending[line_index]
				var source_units := int(source["units"])
				var take := mini(to_assign, source_units - line_used)
				var prod := GameData.product_by_id(String(source["product_id"]))
				# Quote cumulative: lo split non altera i centesimi pagati
				# per il totale della riga slot/prodotto.
				var line_cost := _round2(stock_purchase_cost(prod, line_used + take, on_day) \
					- stock_purchase_cost(prod, line_used, on_day))
				lines.append({"slot": source["slot"], "product_id": source["product_id"],
					"units": take, "cost": line_cost})
				stock_cost += line_cost
				to_assign -= take
				line_used += take
				if line_used == source_units:
					line_index += 1
					line_used = 0
			var transport := RoadDistance.transport_cost(int(choice["distance"]))
			var stop := {"id": id, "name": customer["name"], "site_id": choice["site_id"], "units": units,
				"lines": lines, "distance": choice["distance"], "efficiency": choice["efficiency"],
				"stock_cost": _round2(stock_cost), "transport_cost": transport, "cost": _round2(stock_cost + transport)}
			var site: Dictionary = by_site[choice["site_id"]]
			site["remaining"] -= float(units) / float(choice["efficiency"])
			site["stops"].append(stop)
			site["units"] += units
			site["stock_cost"] = _round2(float(site["stock_cost"]) + stock_cost)
			site["transport_cost"] = _round2(float(site["transport_cost"]) + transport)
			stops.append(stop)
			if first_units < 0:
				first_units = units
			unassigned -= units
			units_total += units
			stock_total += stock_cost
			transport_total += transport
		if unassigned > 0:
			var has_stops := false
			for site in connected_sites:
				if site["stops"].size() < int(site["max_stops"]):
					has_stops = true
					break
			var reason := MISS_REASON_LOAD if has_stops else MISS_REASON_STOPS
			if teams == 0:
				reason = MISS_REASON_NO_TEAM
			elif connected_sites.is_empty():
				reason = MISS_REASON_UNREACHABLE
			if split_deferred:
				reason = MISS_REASON_DEFERRED
			missed.append({"id": customer["id"], "name": customer["name"],
				"units": unassigned, "reason": reason})
	for site in by_site.values():
		site.erase("remaining")
	var cost := _round2(stock_total + transport_total)
	var can_afford := cost == 0.0 or cash >= cost
	var plan := {"teams": teams, "max_stops": teams * GameData.VEHICLE_STOPS,
		"max_units": teams * GameData.VEHICLE_CAPACITY, "requested": candidates.size(),
		"covered": candidates.size() - missed.size(), "needed": needed, "stops": stops, "missed": missed,
		"units": units_total, "stock_cost": _round2(stock_total), "transport_cost": _round2(transport_total),
		"cost": cost, "customers": candidates, "sites": by_site, "can_afford": can_afford}
	var effective := plan.duplicate()
	if not can_afford:
		var cash_missed := []
		for customer in candidates:
			cash_missed.append({"id": customer["id"], "name": customer["name"],
				"units": customer["need"], "reason": MISS_REASON_CASH})
		var empty_sites := {}
		for site_id in by_site:
			empty_sites[site_id] = _delivery_site_plan(site_id, int(by_site[site_id]["teams"]))
		effective.merge({"covered": 0, "units": 0, "stock_cost": 0.0, "transport_cost": 0.0,
			"cost": 0.0, "stops": [], "missed": cash_missed, "sites": empty_sites}, true)
	plan["effective"] = effective
	return plan


func hq_road_distance(site_id: String, location_id: String) -> int:
	return RoadDistance.distance(world_version, site_id, location_id, seed)


# Anteprima locale anche per lotti liberi (livello 1); -1 indica assenza
# di collegamento. Non implica che ci sia capacità nel giro corrente.
func hq_service_info(site_id: String, location_id: String) -> Dictionary:
	var distance := hq_road_distance(site_id, location_id)
	var site: Dictionary = hq_sites.get(site_id, {})
	var radius := GameData.hq_radius(int(site.get("level", 1))) \
		if GameData.hq_sites_for_world(world_version).has(site_id) else 0
	return {"distance": distance, "efficiency": RoadDistance.efficiency(distance, radius),
		"transport_cost": RoadDistance.transport_cost(distance), "reachable": distance >= 0, "radius": radius}


# --- Copertura delle sedi (issue #64) ---------------------------------------
# Riassunto puro (nessuna mutazione) della copertura di una sede su tutte le
# locazioni del mondo attivo, con distanza STRADALE reale (RoadDistance) e
# fasce di efficienza 100/85/70/55%. `level_override` > 0 permette le
# anteprime: acquisto (lotto libero a Liv. 1), trasferimento (livello della
# sede di origine) e potenziamento (livello successivo). Per i lotti liberi
# `owned` è false e `teams` 0; `no_teams` segnala una sede posseduta senza
# squadre operative (non consegna).
func hq_coverage(site_id: String, level_override := 0) -> Dictionary:
	var catalog: Dictionary = GameData.hq_sites_for_world(world_version)
	if not catalog.has(site_id):
		return {}
	var owned: bool = hq_sites.has(site_id)
	var base_level := int(hq_sites[site_id]["level"]) if owned else 1
	var level := clampi(level_override if level_override > 0 else base_level, 1, GameData.HQ_MAX_LEVEL)
	var radius := GameData.hq_radius(level)
	var teams := _hq_teams(hq_sites[site_id]) if owned else 0
	var by_location := {}
	var bands := {100: 0, 85: 0, 70: 0, 55: 0}
	var reachable := 0
	for loc in locations:
		var lid := String(loc["id"])
		var dist := hq_road_distance(site_id, lid)
		var eff: float = RoadDistance.efficiency(dist, radius) if dist >= 0 else 0.0
		by_location[lid] = eff
		if eff > 0.0:
			reachable += 1
			var band: int = roundi(eff * 100.0)
			bands[band] = int(bands.get(band, 0)) + 1
	return {
		"site_id": site_id, "name": String(catalog[site_id]["name"]),
		"owned": owned, "level": level, "base_level": base_level,
		"preview": level_override > 0 and level_override != base_level,
		"radius": radius, "teams": teams, "active": owned and teams > 0,
		"no_teams": owned and teams <= 0,
		"by_location": by_location, "bands": bands, "reachable": reachable,
		"locations": locations.size(),
	}


# Anteprima del potenziamento (issue #64): copertura attuale + livello
# successivo, con numero di locazioni che migliorano fascia (`improved`) e
# che entrano nella fascia 100% (`gained_100`). {} se la sede non è
# potenziabile (massimo livello o id ignoto).
func hq_coverage_next(site_id: String) -> Dictionary:
	var current := hq_coverage(site_id)
	if current.is_empty() or int(current["base_level"]) >= GameData.HQ_MAX_LEVEL:
		return {}
	var nxt := hq_coverage(site_id, int(current["base_level"]) + 1)
	var improved := 0
	var gained_100 := 0
	for lid in current["by_location"]:
		var before := float(current["by_location"][lid])
		var after := float(nxt["by_location"].get(lid, 0.0))
		if after > before + 0.001:
			improved += 1
		if after >= 1.0 and before < 1.0:
			gained_100 += 1
	nxt["current"] = current
	nxt["improved"] = improved
	nxt["gained_100"] = gained_100
	return nxt


static func _delivery_site_precedes(a: Dictionary, b: Dictionary) -> bool:
	if a["efficiency"] != b["efficiency"]:
		return a["efficiency"] > b["efficiency"]
	if a["distance"] != b["distance"]:
		return a["distance"] < b["distance"]
	if not is_equal_approx(float(a["remaining"]), float(b["remaining"])):
		return a["remaining"] > b["remaining"]
	return String(a["site_id"]) < String(b["site_id"])


static func _delivery_site_plan(site_id: String, teams: int) -> Dictionary:
	return {"site_id": site_id, "teams": teams, "max_stops": teams * GameData.VEHICLE_STOPS,
		"max_units": teams * GameData.VEHICLE_CAPACITY, "stops": [], "units": 0,
		"stock_cost": 0.0, "transport_cost": 0.0}


func _delivery_sites(on_day: int) -> Dictionary:
	var ids := owned_hq_ids()
	var delta := int(event_modifiers(on_day)["delivery_team_delta"])
	var sites := {}
	for id in ids:
		sites[id] = _delivery_site_plan(id, _hq_teams(hq_sites[id]))
	# Il delta è di rete (non per lotto). Riduci in ordine inverso di
	# catalogo, così un singolo sciopero non toglie una squadra a ogni sede.
	if delta < 0:
		for index in range(ids.size() - 1, -1, -1):
			var id: String = ids[index]
			var teams := int(sites[id]["teams"])
			var removed := mini(teams, -delta)
			sites[id] = _delivery_site_plan(id, teams - removed)
			delta += removed
			if delta == 0:
				break
	elif delta > 0 and not ids.is_empty():
		var id: String = ids[0]
		sites[id] = _delivery_site_plan(id, int(sites[id]["teams"]) + delta)
	for site in sites.values():
		site["remaining"] = float(site["max_units"])
	return sites


# Quota trasporti dei giri automatici degli ultimi 7 giorni.
func hq_delivery_cost_7d() -> float:
	return float(location_finances(HQ_FINANCE_ID)["logistics"])


# Installa un distributore sulla locazione SOLO dal magazzino della sede
# (issue #21): nessun addebito in cassa. L'acquisto dei distributori
# pronti passa da manage_warehouse(site_id, "buy").
# Compatibilità mondo legacy (v1, senza lotti sede né magazzino): resta
# l'acquisto storico in cassa a GameData.MACHINE_COST.
func buy_machine(location_id: String, site_id := "") -> bool:
	var loc := _location(location_id)
	if loc.is_empty() or not loc["unlocked"]:
		return false
	if bool(loc["concessione"]["scaduta"]):
		_log("Concessione sospesa a %s: rinnova prima di piazzare un distributore." % loc["name"])
		changed.emit()
		return false
	var machines: Array = loc["machines"]
	if machines.size() >= _location_max_machines(loc):
		# Limite di distributori della locazione (max_machines da GameData):
		# rifiuto senza addebiti.
		_log("Limite di distributori raggiunto per %s." % loc["name"])
		changed.emit()
		return false
	var from_warehouse := GameData.is_expanded_world(world_version)
	if from_warehouse:
		var warehouse := _warehouse_for_install(site_id)
		if warehouse.is_empty():
			_log("Nessun distributore in magazzino: acquistane uno nella Sede (Magazzino distributori).")
			changed.emit()
			return false
		hq_sites[warehouse]["machines"] -= 1
	else:
		if cash < GameData.MACHINE_COST:
			_log("Fondi insufficienti per il distributore (€%.2f)." % GameData.MACHINE_COST)
			changed.emit()
			return false
		_book_cash("invest_machine", -GameData.MACHINE_COST)
	var m: Dictionary = {
		"product_id": "water",
		"stock": 0,
		"price": 1.00,
		"condition": 100.0,
		"broken": false,
	}
	machines.append(m)
	_sync_machine_alias(loc)
	if from_warehouse:
		_log("Distributore installato dal magazzino a %s. Riforniscilo!" % loc["name"])
	else:
		_log("Nuovo distributore a %s (-€%.2f). Riforniscilo!" % [loc["name"], GameData.MACHINE_COST])
	_refresh_commerciale_unlock()
	changed.emit()
	return true


func set_product(location_id: String, product_id: String, slot := 0) -> void:
	var loc := _location(location_id)
	var m: Dictionary = _machine_at(loc, slot)
	if loc.is_empty() or m.is_empty():
		return
	var prod := GameData.product_by_id(product_id)
	if prod.is_empty():
		return
	m["product_id"] = product_id
	m["price"] = float(prod["price"])
	m["stock"] = 0
	_log("Prodotto impostato: %s. Ricorda di rifornire." % prod["name"])
	changed.emit()


func set_price(location_id: String, price: float, slot := 0) -> void:
	var loc := _location(location_id)
	var m: Dictionary = _machine_at(loc, slot)
	if loc.is_empty() or m.is_empty():
		return
	m["price"] = price
	# Nota: non emettiamo "changed" qui per non far rebuildare la UI ad ogni tick
	# dello slider; il valore è comunque persistito nella macchina.


func restock(location_id: String, slot := 0) -> void:
	var loc := _location(location_id)
	var m: Dictionary = _machine_at(loc, slot)
	if loc.is_empty() or m.is_empty():
		return
	if m["broken"]:
		_log("La macchina di %s è rotta: ripara prima di rifornire." % loc["name"])
		changed.emit()
		return
	var prod := GameData.product_by_id(m["product_id"])
	var missing := GameData.MACHINE_CAPACITY - int(m["stock"])
	if missing <= 0:
		changed.emit()
		return
	var cost := stock_purchase_cost(prod, missing)
	if cash < cost:
		_log("Fondi insufficienti per rifornire (serve €%.2f)." % cost)
		changed.emit()
		return
	_book_cash("stock_cost", -cost)
	# Costo del rifornimento: assegnato al giorno della transazione.
	var rec := _finance_record(String(loc["id"]))
	rec["stock_cost"] = float(rec["stock_cost"]) + cost
	m["stock"] = GameData.MACHINE_CAPACITY
	_log("Rifornito %s: %d unità (-€%.2f)." % [loc["name"], missing, cost])
	changed.emit()


func repair(location_id: String, slot := 0) -> void:
	var loc := _location(location_id)
	var m: Dictionary = _machine_at(loc, slot)
	if loc.is_empty() or m.is_empty():
		return
	if cash < GameData.REPAIR_COST:
		_log("Fondi insufficienti per la riparazione (€%.2f)." % GameData.REPAIR_COST)
		changed.emit()
		return
	_book_cash("maintenance", -GameData.REPAIR_COST)
	# Riparazione: assegnata al giorno della transazione.
	var rec := _finance_record(String(loc["id"]))
	rec["maintenance"] = float(rec["maintenance"]) + GameData.REPAIR_COST
	m["condition"] = 100.0
	m["broken"] = false
	_refresh_commerciale_unlock()
	_log("Macchina riparata a %s (-€%.2f)." % [loc["name"], GameData.REPAIR_COST])
	changed.emit()


# Riparazione automatica dei tecnici (issue #25): ogni tecnico assunto
# ripara UNA macchina guasta al giorno (le prime in ordine di locazione e
# slot), al costo REPAIR_COST in cassa, con la stessa contabilità della
# riparazione manuale (manutenzione della locazione). Se i fondi non
# bastano per la riparazione in corso la catena si interrompe: la cassa non
# va mai in negativo (bancarotta). Nessun tecnico => nessun effetto.
# Ritorna il totale effettivamente addebitato nel giorno (issue #60), per
# il riepilogo: i chiamanti che ignorano il valore restano validi.
func _auto_repair_technicians() -> float:
	var remaining := _hq_resource_total("technicians")
	var paid := 0.0
	for loc in locations:
		if remaining <= 0:
			return paid
		var machines: Array = loc["machines"] if loc.has("machines") else []
		for m in machines:
			if remaining <= 0:
				return paid
			if not bool(m["broken"]):
				continue
			if cash < GameData.REPAIR_COST:
				_log("Fondi insufficienti per la riparazione automatica del tecnico (€%.2f)." % GameData.REPAIR_COST)
				return paid
			_book_cash("maintenance", -GameData.REPAIR_COST)
			var rec := _finance_record(String(loc["id"]))
			rec["maintenance"] = float(rec["maintenance"]) + GameData.REPAIR_COST
			m["condition"] = 100.0
			m["broken"] = false
			_log("Tecnico: macchina riparata a %s (-€%.2f)." % [loc["name"], GameData.REPAIR_COST])
			remaining -= 1
			paid += GameData.REPAIR_COST
	return paid


# --- Simulazione del giorno ------------------------------------------------

# Costo totale delle consegne automatiche del giorno corrente (scorte +
# trasporti), usato solo nel riepilogo del giorno.
var _day_delivery_cost := 0.0


# Rifornimento del mattino: applica il sottopiano effettivo e addebita
# separatamente prodotti (per concessione) e trasporti (conto @sede).
func _auto_deliver() -> void:
	_day_delivery_cost = 0.0
	if not has_hq():
		last_delivery_report = {}
		return
	var theoretical := delivery_capacity(day)
	var plan: Dictionary = theoretical["effective"]
	var total_cost := float(plan["cost"])
	var stock_cost := float(plan["stock_cost"])
	var transport_cost := float(plan["transport_cost"])
	last_delivery_report = {"day": day, "stops": plan["stops"], "missed": plan["missed"],
		"stock_cost": stock_cost, "transport_cost": transport_cost, "cost": total_cost, "sites": plan["sites"]}
	if not bool(theoretical["can_afford"]):
		_log("Consegne sospese: servono €%.2f per scorte e trasporti." % float(theoretical["cost"]))
		return
	if int(plan["teams"]) == 0 and not plan["missed"].is_empty():
		_log("Consegne: nessuna squadra operativa in sede - nessun cliente servito.")
		return
	for delivery in plan["stops"]:
		var id := String(delivery["id"])
		for line in delivery["lines"]:
			var machine := machine_at(id, int(line["slot"]))
			machine["stock"] = int(machine["stock"]) + int(line["units"])
		var rec := _finance_record(id)
		rec["stock_cost"] = _round2(float(rec["stock_cost"]) + float(delivery["stock_cost"]))
		_log("Consegna automatica a %s: +%d unità (-€%.2f incl. trasporto)." % [
			delivery["name"], delivery["units"], delivery["cost"]])
	if not plan["missed"].is_empty():
		_log("Consegne: %d clienti non coperti del tutto." % plan["missed"].size())
	if not plan["stops"].is_empty() or not plan["missed"].is_empty():
		_log("Riepilogo consegne giorno %d: %d soste · %d clienti scoperti · scorte e trasporti €%.2f."
			% [day, plan["stops"].size(), plan["missed"].size(), total_cost])
	if total_cost > 0.0:
		_accounting["stock_cost"] += stock_cost
		_accounting["logistics"] += transport_cost
		_update_cash(cash - total_cost)
	if transport_cost > 0.0:
		var rec := _finance_record(HQ_FINANCE_ID)
		rec["logistics"] = _round2(float(rec.get("logistics", 0.0)) + transport_cost)
	_day_delivery_cost = total_cost


func advance_day() -> void:
	if bankrupt:
		_log("Bancarotta: la partita è terminata.")
		return
	day += 1
	_log_calendar()
	_prune_market_intel()
	# Un solo passaggio al giorno: prima di consegne, vendite e addebiti.
	var before_surprise := cash
	var surprise_news := _apply_surprise(_surprise_for_day(day))
	var surprise_cash := cash - before_surprise
	# Il giro automatico parte dalla sede al mattino, prima delle vendite:
	# le scorte consegnate oggi sono disponibili per la giornata.
	_auto_deliver()
	var revenue := 0.0
	var canone_total := 0.0
	var rent_locs: Array = []
	for loc in locations:
		if not loc["unlocked"]:
			continue
		var c: Dictionary = loc["concessione"]
		var scade_al: int = int(c["scade_al"])
		if bool(c["scaduta"]):
			# Concessione sospesa: nessun incasso, nessun canone.
			if loc["machine"] != null:
				_log("%s: nessuna vendita — concessione sospesa." % loc["name"])
			if day > scade_al + GameData.GRACE_DAYS:
				_release_location(loc)
				_log("Concessione perso: %s. Il distributore è stato rimosso." % loc["name"])
				reputation = clampf(reputation - GameData.REP_LOSS_PENALTY, 0.0, 100.0)
			elif day == scade_al + GameData.GRACE_DAYS:
				_log("Ultimo giorno per rinnovare la concessione di %s!" % loc["name"])
			continue
		if day > scade_al:
			# Difensivo: scadenza già superata senza sospensione (stato
			# forzato o salvataggio datato): sospendi subito, senza
			# recuperare incassi o canoni dei giorni precedenti.
			c["scaduta"] = true
			if loc["machine"] != null:
				_log("%s: nessuna vendita — concessione sospesa." % loc["name"])
			_log("Concessione scaduta: %s. Rinnova entro il giorno %d." \
					% [loc["name"], scade_al + GameData.GRACE_DAYS])
			continue
		if not _concession_operates_on(loc, day):
			continue
		if scade_al - day == 3:
			_log("La concessione di %s scade tra 3 giorni." % loc["name"])
		# Il giorno esatto della scadenza è ancora produttivo: incassi e
		# canone valgono anche per oggi; la sospensione parte da domani.
		if String(loc["tipo"]) == "pubblico":
			canone_total += float(c["canone"])
			# Canone giornaliero: assegnato al giorno (costo ricorrente).
			# Registrato solo se il canone viene pagato (vedi dopo la validazione).
			rent_locs.append(loc)
		var day_revenue := _simulate_location(loc)
		_update_location_prestige(loc, day_revenue)
		revenue += day_revenue
		if day_revenue > 0.0:
			# Incassi: assegnati al giorno della vendita.
			var rev_rec := _finance_record(String(loc["id"]))
			rev_rec["revenue"] = float(rev_rec["revenue"]) + day_revenue
		if day == scade_al:
			c["scaduta"] = true
			_log("Concessione scaduta: %s. Rinnova entro il giorno %d." \
					% [loc["name"], scade_al + GameData.GRACE_DAYS])
	_book_cash("revenue", revenue)
	# Debiti del giorno (canoni + manutenzione sede): se i fondi non bastano,
	# non si applicano (la cassa non può andare in negativo - bancarotta).
	var out_total := canone_total
	var hq_cost := hq_daily_cost()
	if hq_cost > 0.0:
		out_total += hq_cost
	# Issue #60: il riepilogo riporta solo i debiti DAVVERO addebitati: se i
	# fondi non bastano, canoni e sede non entrano né nella voce né nella
	# variazione (la cassa non è mai diventata negativa per quei debiti).
	var charged_rent := canone_total
	var charged_hq := hq_cost
	if out_total > 0.0 and cash < out_total:
		charged_rent = 0.0
		charged_hq = 0.0
		_log("Bancarotta: fondi insufficienti per canoni e sede (cassa %s, servono %s)." % [cash, out_total])
	else:
		if out_total > 0.0:
			_accounting["rent"] += canone_total
			_accounting["hq_cost"] += hq_cost
			_update_cash(cash - out_total)
		for rent_loc in rent_locs:
			var rent_rec := _finance_record(String(rent_loc["id"]))
			rent_rec["rent"] = float(rent_rec["rent"]) + float(rent_loc["concessione"]["canone"])
		if hq_cost > 0.0:
			var hq_record := _finance_record(HQ_FINANCE_ID)
			hq_record["maintenance"] = hq_cost
	# Riparazioni automatiche dei tecnici (issue #25): dopo i debiti del
	# giorno, prima del riepilogo. La cassa non può andare in negativo.
	# Issue #60: il costo rientra nella variazione del riepilogo.
	var repairs_paid := _auto_repair_technicians()
	var fines := _apply_health_inspection()
	_prune_finanze()
	_resolve_commercial_assignment()
	_refresh_commerciale_unlock()
	var hq_line := " · sede €%.2f" % charged_hq if charged_hq > 0.0 else ""
	if _day_delivery_cost > 0.0:
		hq_line += " · consegne €%.2f" % _day_delivery_cost
	if repairs_paid > 0.0:
		hq_line += " · riparazioni €%.2f" % repairs_paid
	if fines > 0.0:
		hq_line += " · multe €%.2f" % fines
	# Il consuntivo resta tra le ultime notizie anche con molte locazioni.
	if not surprise_news.is_empty():
		_log(surprise_news)
	_log("- Giorno %d: incassi €%.2f · canoni €%.2f%s · variazione %+.2f € · saldo €%.2f -" \
			% [day, revenue, charged_rent, hq_line,
				revenue + surprise_cash - charged_rent - charged_hq - _day_delivery_cost - fines - repairs_paid, cash])
	# Bancarotta: se la cassa resta a zero, la partita è dichiarata bancarotta.
	if cash <= 0.0:
		bankrupt = true
		_log("Bancarotta: la cassa è a zero — la partita è terminata.")
	changed.emit()


func _apply_health_inspection() -> float:
	var fine := float(event_modifiers()["fine_per_broken"])
	if fine <= 0.0:
		return 0.0
	var paid := 0.0
	var broken := 0
	for loc in locations:
		for machine in loc["machines"]:
			if not bool(machine["broken"]):
				continue
			broken += 1
			if cash < fine:
				_log("Controllo igienico a %s: multa di €%.2f non addebitata (fondi insufficienti)." % [loc["name"], fine])
				continue
			_book_cash("maintenance", -fine)
			var rec := _finance_record(String(loc["id"]))
			rec["maintenance"] = float(rec["maintenance"]) + fine
			paid += fine
			_log("Controllo igienico a %s: distributore guasto, multa di €%.2f." % [loc["name"], fine])
	if broken == 0:
		_log("Controllo igienico superato: nessun distributore guasto.")
	return paid


func _simulate_machine(loc: Dictionary) -> float:
	var m: Dictionary = loc["machine"]
	if m["broken"]:
		_log("%s: nessuna vendita — distributore guasto." % loc["name"])
		return 0.0
	var prod := GameData.product_by_id(m["product_id"])
	if prod.is_empty():
		return 0.0

	var price: float = maxf(float(m["price"]), 0.01)
	var interested := _machine_interest(loc, prod, m, day, event_modifiers(day, true))
	# Issue #38: le vendite giornaliere sono limitate sia dalle scorte sia dal
	# tetto MACHINE_DAILY_CAP (una macchina con 80 unità non vende più di 40/giorno).
	var sales := clampi(roundi(interested), 0, mini(int(m["stock"]), GameData.MACHINE_DAILY_CAP))

	if sales <= 0:
		var reason := "scorte esaurite" if int(m["stock"]) == 0 else "domanda insufficiente"
		_log("%s: nessuna vendita — %s." % [loc["name"], reason])
		reputation = clampf(reputation - GameData.REP_NOSALE_PENALTY, 0.0, 100.0)
		return 0.0

	var revenue := float(sales) * price
	m["stock"] = int(m["stock"]) - sales
	m["condition"] = clampf(float(m["condition"]) - GameData.WEAR_PER_DAY - float(sales) * GameData.WEAR_PER_SALE, 0.0, 100.0)

	# Rischio guasto legato all'usura (issue #24): la probabilità cresce al
	# calare della condizione POST-usura (nulla sopra BREAKDOWN_SAFE_CONDITION).
	# Il sorteggio è deterministico per (giorno, locazione) — come rival_bid —
	# così la simulazione (e i test headless) è riproducibile: niente randf()
	# globale.
	if _breakdown_roll(String(loc["id"]), float(m["condition"])):
		m["broken"] = true
		_log("La macchina di %s si è rotta! Ripara al più presto." % loc["name"])

	# Andare a sold out segnala domanda alta: reputazione in lieve crescita
	# (delta come costante di GameData, v0.6.0).
	if int(m["stock"]) == 0:
		reputation = clampf(reputation + GameData.REP_SOLD_OUT_BONUS, 0.0, 100.0)

	return revenue


# Simula la locazione (tutte le sue macchine). Con una sola macchina il
# comportamento resta quello storico (_simulate_machine, che legge
# l'alias loc["machine"] == machines[0]). Con più macchine la domanda è
# raggruppata per prodotto con bacino condiviso.
func _simulate_location(loc: Dictionary) -> float:
	var machines: Array = loc["machines"] if loc.has("machines") else []
	if machines.is_empty():
		return 0.0
	if machines.size() == 1:
		return _simulate_machine(loc)
	return _simulate_location_multi(loc)


# Simula una locazione con più macchine. La reputazione entra nel fattore
# di domanda una sola volta per locazione (rep_factor catturato a inizio
# della locazione and a tutte le sue macchine).
func _simulate_location_multi(loc: Dictionary) -> float:
	var machines: Array = loc["machines"]
	# (a) macchina rotta: log attuale; non partecipa alla domanda.
	for i in range(machines.size()):
		if bool(machines[i]["broken"]):
			_log("%s: nessuna vendita — distributore guasto." % loc["name"])
	var sales_of := _location_sales(loc, day, true)
	# Applica le vendite, usura e rottura per macchina (ordine slot).
	var revenue: float = 0.0
	var total_sales: int = 0
	var sold_out := false
	for s in range(machines.size()):
		if not sales_of.has(s):
			continue
		var m: Dictionary = machines[s]
		var sales: int = int(sales_of[s])
		if sales > 0:
			total_sales += sales
			revenue += float(sales) * maxf(float(m["price"]), 0.01)
			m["stock"] = int(m["stock"]) - sales
			m["condition"] = clampf(float(m["condition"]) - GameData.WEAR_PER_DAY - float(sales) * GameData.WEAR_PER_SALE, 0.0, 100.0)
			# Rischio guasto legato all'usura (issue #24): seed per
			# (giorno, locazione, slot), probabilità dalla condizione
			# post-usura della macchina.
			if _breakdown_roll(_machine_breakdown_id(loc, s), float(m["condition"])):
				m["broken"] = true
				_log("La macchina di %s si è rotta! Ripara al più presto." % loc["name"])
		# Issue #60: il sold-out vale solo per una macchina SVUOTATA OGGI
		# (vendite > 0 e scorte a zero); una macchina già vuota prima delle
		# vendite non dà il bonus della domanda alta.
		if sales > 0 and int(m["stock"]) == 0:
			sold_out = true
	# Reputazione/log una volta per locazione.
	if total_sales <= 0:
		reputation = clampf(reputation - GameData.REP_NOSALE_PENALTY, 0.0, 100.0)
		# Issue #60: motivo reale, coerente con il percorso a macchina
		# singola (_simulate_machine).
		var reason := "distributori guasti"
		if not sales_of.is_empty():
			var active_with_stock := false
			for s: int in sales_of.keys():
				if int(machines[s]["stock"]) > 0:
					active_with_stock = true
					break
			reason = "domanda insufficiente" if active_with_stock else "scorte esaurite"
		_log("%s: nessuna vendita — %s." % [loc["name"], reason])
	elif sold_out:
		reputation = clampf(reputation + GameData.REP_SOLD_OUT_BONUS, 0.0, 100.0)
	return revenue


# Allocazione pura, condivisa da simulazione e previsione (slot -> unità).
# stock_add (issue #58): unità extra per slot da sommare alle scorte prima
# del tetto (consegne previste della giornata); vuoto = comportamento base.
func _location_sales(loc: Dictionary, on_day: int, include_surprises := false, stock_add: Dictionary = {}) -> Dictionary:
	var machines: Array = loc["machines"]
	var slots: Array = []
	var interested: Array = []
	var mods := event_modifiers(on_day, include_surprises)
	for i in range(machines.size()):
		var m: Dictionary = machines[i]
		if bool(m["broken"]):
			continue
		var prod := GameData.product_by_id(String(m["product_id"]))
		if prod.is_empty():
			continue
		slots.append(i)
		interested.append(_machine_interest(loc, prod, m, on_day, mods))
	# Raggruppa per product_id (ordine di prima apparizione).
	var order: Array = []
	var groups: Dictionary = {}
	for k in range(slots.size()):
		var pid: String = String(machines[slots[k]]["product_id"])
		if not groups.has(pid):
			groups[pid] = []
			order.append(pid)
		groups[pid].append(k)
	var sales_of: Dictionary = {}
	for pid in order:
		var g: Array = groups[pid]
		if g.size() == 1:
			# Gruppo di una macchina: identico a oggi, con il tetto giornaliero
			# MACHINE_DAILY_CAP (issue #38) oltre alle scorte.
			var s: int = slots[g[0]]
			var m: Dictionary = machines[s]
			var solo_sales: int = clampi(roundi(float(interested[g[0]])), 0, \
					mini(int(m["stock"]) + int(stock_add.get(s, 0)), GameData.MACHINE_DAILY_CAP))
			sales_of[s] = solo_sales
		else:
			# Gruppo con più macchine dello stesso prodotto: bacino
			# condiviso (max interested); totale = clampi(roundi(bacino),
			# 0, somma dei tetti); il tetto per macchina è
			# min(stock, MACHINE_DAILY_CAP) (issue #38); ripartito
			# proporzionalmente a interested, con tetto e ridistribuzione
			# dei resti (metodo dei resti più grandi, slot come spareggio).
			var bacino := 0.0
			for k in g:
				bacino = maxf(bacino, float(interested[k]))
			var caps: Dictionary = {}
			var sum_cap: int = 0
			for k in g:
				var cap_k: int = mini(int(machines[slots[k]]["stock"]) + int(stock_add.get(slots[k], 0)), \
						GameData.MACHINE_DAILY_CAP)
				caps[slots[k]] = cap_k
				sum_cap += cap_k
			var total: int = clampi(roundi(bacino), 0, sum_cap)
			if total <= 0:
				for k in g:
					sales_of[slots[k]] = 0
				continue
			var sum_inter: float = 0.0
			for k in g:
				sum_inter += float(interested[k])
			var raw: Dictionary = {}
			for k in g:
				raw[slots[k]] = float(total) * float(interested[k]) / sum_inter
			var sorted_slots: Array = []
			for k in g:
				sorted_slots.append(slots[k])
			sorted_slots.sort_custom(func(a: int, b: int) -> bool:
				var fa: float = float(raw[a]) - float(int(raw[a]))
				var fb: float = float(raw[b]) - float(int(raw[b]))
				if fa > fb:
					return true
				if fa < fb:
					return false
				return a < b)
			var assigned: int = 0
			var alloc: Dictionary = {}
			for k in sorted_slots:
				var cap: int = int(caps[k])
				var base: int = mini(int(raw[k]), cap)
				alloc[k] = base
				assigned += base
			var left: int = total - assigned
			var guard := 0
			while left > 0 and guard < 1000:
				for k in sorted_slots:
					if left <= 0:
						break
					if int(alloc[k]) < int(caps[k]):
						alloc[k] += 1
						left -= 1
				guard += 1
			for k in sorted_slots:
				sales_of[k] = int(alloc[k])
	return sales_of


# Seed di rotura per una macchina: slot 0 usa l'id della locazione,
# slot > 0 usa "id#slot".
func _machine_breakdown_id(loc: Dictionary, slot: int) -> String:
	if slot <= 0:
		return String(loc["id"])
	return "%s#%d" % [String(loc["id"]), slot]


# Sorteggio guasto deterministico: stesso (giorno, locazione, condizione)
# => stesso esito, così save/load e simulazioni headless sono riproducibili.
# Stessa idea di rival_bid: seed = combinazione di giorno e hash della
# locazione; la probabilità dipende dalla condizione POST-usura della
# macchina (issue #24, GameData.breakdown_chance).
func breakdown_risk(condition: float, on_day := -1) -> float:
	return clampf(GameData.breakdown_chance(condition) * float(event_modifiers(on_day)["breakdown_mult"]), 0.0, 1.0)


func _breakdown_roll(loc_id: String, condition: float, on_day := -1) -> bool:
	var date := day if on_day < 0 else on_day
	var chance := breakdown_risk(condition, date)
	if chance <= 0.0:
		return false
	var rng := RandomNumberGenerator.new()
	var h: int = absi(String(loc_id).hash())
	rng.seed = (date * 7919 + h) % 2147483647
	return rng.randf() < chance


# --- Calendario della città -------------------------------------------------

# Evento, ciclo e (mai in anticipo) imprevisto. Copie per HUD/Gazzetta.
func active_events(on_day: int = -1) -> Array:
	var date := day if on_day == -1 else on_day
	var rows := _scheduled_events(date)
	var surprise := _surprise_for_day(date)
	if not surprise.is_empty():
		rows.append(surprise)
	return rows


func _scheduled_events(date: int) -> Array:
	var rows: Array = []
	var event_id := GameData.city_event_id(seed, date)
	if not event_id.is_empty():
		rows.append(_calendar_entry(event_id, "event", GameData.CITY_EVENTS[event_id], 1))
	var cycle_id := GameData.economic_cycle_id(seed, date)
	if not cycle_id.is_empty():
		var left := GameData.CYCLE_DAYS - posmod(date - 1, GameData.CYCLE_DAYS)
		rows.append(_calendar_entry(cycle_id, "cycle", GameData.ECONOMIC_CYCLES[cycle_id], left))
	return rows


func _surprise_for_day(date: int) -> Dictionary:
	if date > day:
		return {}
	var id := GameData.surprise_id(seed, date)
	if id.is_empty():
		return {}
	# Magnitudine legata alla rarità: livello del blocco (Minore/Maggiore/
	# Eccezionale), effetti e descrizione scalati di conseguenza.
	var tier := GameData.surprise_tier(seed, date)
	var definition: Dictionary = GameData.SURPRISES[id]
	var fx := GameData.surprise_effects(id, tier)
	var row := _calendar_entry(id, "surprise", definition, 1)
	row["effects"] = fx
	row["tier"] = tier
	row["tier_name"] = GameData.surprise_tier_name(tier)
	if tier > 1:
		row["name"] = "%s (%s)" % [definition["name"], row["tier_name"]]
	row["description"] = GameData.surprise_description(id, fx)
	if fx.has("traffic_mult"):
		# La meta non cambia comprando/vendendo una macchina o dopo un load.
		# v2 conserva la scelta storica dalle sole locazioni aggiunte;
		# v1 e v3/v4 scelgono da tutto il rispettivo catalogo.
		var defs := GameData.EXPANDED_LOCATIONS if world_version == GameData.CURRENT_WORLD \
			else GameData.locations_for_world(world_version)
		var loc: Dictionary = defs[GameData.surprise_target_index(seed, date, defs.size())]
		row["loc_ids"] = [loc["id"]]
		row["description"] += " Zona: %s." % loc["name"]
	return row


func _calendar_entry(id: String, kind: String, definition: Dictionary, left: int) -> Dictionary:
	var row := definition.duplicate(true)
	row.merge({"id": id, "kind": kind, "days_left": left})
	return row


func upcoming_events(on_day: int = -1) -> Array:
	var date := day + 1 if on_day == -1 else on_day
	var rows: Array = []
	for row in _scheduled_events(date):
		if row["kind"] == "cycle" and int(row["days_left"]) != GameData.CYCLE_DAYS:
			continue
		row.erase("days_left")
		row["starts_day"] = date
		rows.append(row)
	return rows


# Moltiplicatori globali e per locazione sono distinti; tutti si combinano
# per prodotto. Prodotti/locazioni assenti nella mappa hanno fattore 1.
# Le previsioni (incl. costi e RoutePlanner) usano il calendario annunciato.
func event_modifiers(on_day: int = -1, include_surprises := false) -> Dictionary:
	var date := day if on_day == -1 else on_day
	var mods := {"traffic_mult": 1.0, "loc_traffic_mult": {}, "product_mult": {},
		"cost_mult": 1.0, "price_factor_mult": 1.0, "breakdown_mult": 1.0,
		"delivery_team_delta": 0, "fine_per_broken": 0.0}
	var rows := active_events(date) if include_surprises else _scheduled_events(date)
	for row in rows:
		var fx: Dictionary = row["effects"]
		for key in ["cost_mult", "price_factor_mult", "breakdown_mult"]:
			mods[key] *= float(fx.get(key, 1.0))
		var traffic := float(fx.get("traffic_mult", 1.0))
		if row.has("loc_ids"):
			for id in row["loc_ids"]:
				mods["loc_traffic_mult"][id] = float(mods["loc_traffic_mult"].get(id, 1.0)) * traffic
		else:
			mods["traffic_mult"] *= traffic
		for pid in fx.get("product_mult", {}):
			mods["product_mult"][pid] = float(mods["product_mult"].get(pid, 1.0)) * float(fx["product_mult"][pid])
		mods["delivery_team_delta"] += int(fx.get("delivery_team_delta", 0))
		mods["fine_per_broken"] += float(fx.get("fine_per_broken", 0.0))
	return mods


func stock_unit_cost(product: Dictionary, on_day: int = -1) -> float:
	return float(product.get("cost", 0.0)) * float(event_modifiers(on_day)["cost_mult"])


func stock_purchase_cost(product: Dictionary, units: int, on_day: int = -1) -> float:
	return _round2(maxi(0, units) * stock_unit_cost(product, on_day))


func _log_calendar() -> void:
	for row in upcoming_events(day):
		_log("Oggi — %s: %s" % [row["name"], row["description"]])
	for row in upcoming_events():
		_log("Domani - %s: %s" % [row["name"], row["description"]])


func _apply_surprise(row: Dictionary) -> String:
	if row.is_empty():
		return ""
	var fx: Dictionary = row["effects"]
	var outcome := ""
	if fx.has("cash_delta"):
		var delta := maxf(-cash, float(fx["cash_delta"]))
		_book_cash("resale" if float(fx["cash_delta"]) > 0.0 else "other_expenses", delta)
		outcome = "Cassa: %+.2f €." % delta
	elif fx.has("reputation_delta"):
		var before := reputation
		reputation = clampf(reputation + float(fx["reputation_delta"]), 0.0, 100.0)
		outcome = "Reputazione: %+.1f punti." % (reputation - before)
	elif fx.has("stock_delta") or fx.has("break_count"):
		outcome = _apply_machine_surprise(fx)
	var text := "Imprevisto: %s — %s" % [row["name"], row["description"]]
	if not outcome.is_empty():
		text += " " + outcome
	return text


func _apply_machine_surprise(fx: Dictionary) -> String:
	var stock_delta := int(fx.get("stock_delta", 0))
	var break_count := int(fx.get("break_count", 0))
	var installed: Array = []
	var eligible: Array = []
	# Ordine stabile delle definizioni di città, poi per slot installato.
	for loc in locations:
		var machines: Array = loc["machines"]
		for slot in range(machines.size()):
			var machine: Dictionary = machines[slot]
			var target := {"label": "%s, distributore %d" % [loc["name"], slot + 1], "machine": machine}
			installed.append(target)
			var stock := int(machine["stock"])
			if (stock_delta > 0 and stock < GameData.MACHINE_CAPACITY) \
					or (stock_delta < 0 and stock > 0) \
					or (break_count > 0 and not bool(machine["broken"])):
				eligible.append(target)
	if eligible.is_empty():
		if break_count > 0 or stock_delta <= 0 or installed.is_empty():
			return "Nessun distributore idoneo: nessun effetto."
		eligible = installed  # Omaggio: anche a capienza raggiunta (zero unità).
	if break_count > 0:
		# Imprevisto di magnitudine: colpisce fino a `break_count` distributori
		# funzionanti, scelti in modo deterministico a partire dall'indice
		# estratto (posizioni distinte, ciclo sull'elenco degli idonei).
		var count := mini(break_count, eligible.size())
		var start_idx := GameData.surprise_target_index(seed, day, eligible.size())
		var labels := PackedStringArray()
		for k in range(count):
			var target_break: Dictionary = eligible[(start_idx + k) % eligible.size()]
			var machine_break: Dictionary = target_break["machine"]
			if bool(machine_break["broken"]):
				continue
			machine_break["broken"] = true
			labels.append(String(target_break["label"]))
		if labels.is_empty():
			return "Nessun distributore idoneo: nessun effetto."
		if labels.size() == 1:
			return "%s: guasto." % labels[0]
		return "%s: guasti." % " ; ".join(labels)
	var target: Dictionary = eligible[GameData.surprise_target_index(seed, day, eligible.size())]
	var machine: Dictionary = target["machine"]
	var before := int(machine["stock"])
	machine["stock"] = clampi(before + stock_delta, 0, GameData.MACHINE_CAPACITY)
	var product := GameData.product_by_id(String(machine["product_id"]))
	return "%s: %+d unità di %s." % [target["label"], int(machine["stock"]) - before, product["name"]]


# --- Previsione di domanda (v0.6.0, proposta sola-lettura) ----------------------
# Stima PURE della domanda giornaliera di un prodotto in una locazione:
# replica la formula di domanda di _simulate_machine con una macchina
# "nuova" (stato perfetto => cond_factor = 1.0) al prezzo di listino base
# (curva di prezzo neutra; il fattore economico vale anche a listino).
# È il potenziale di apertura: niente usura, niente aggiustamenti di prezzo,
# nessuna mutazione di stato e nessun RNG (deterministica: dipende solo dal
# stato corrente — calendario, reputazione, preferiti). La vendita è limitata
# dal tetto giornaliero MACHINE_DAILY_CAP (issue #38). Locazione o prodotto
# sconosciuti => zeri.

func forecast_for_product(loc_id: String, product_id: String, on_day := -1) -> Dictionary:
	var zero := {"interested": 0.0, "sales": 0, "revenue": 0.0}
	var loc := _location(loc_id)
	if loc.is_empty():
		return zero
	var prod := GameData.product_by_id(product_id)
	if prod.is_empty():
		return zero
	var price := float(prod["price"])
	if on_day < 0:
		on_day = day + 1
	var interested := _base_interest(loc, prod, on_day, event_modifiers(on_day))
	var sales := clampi(roundi(interested), 0, GameData.MACHINE_DAILY_CAP)
	return {
		"interested": interested,
		"sales": sales,
		"revenue": float(sales) * price,
	}


func _base_interest(loc: Dictionary, prod: Dictionary, on_day: int, mods: Dictionary) -> float:
	var rep_factor := 0.6 + reputation / 125.0
	var pref: Array = loc["preferiti"]
	var pref_mult := GameData.PREFERRED_BONUS if pref.has(prod["id"]) else 1.0
	return float(_traffic_for(loc, on_day, mods)) * float(prod["appeal"]) \
			* rep_factor * GameData.CONVERSION * pref_mult \
			* float(mods["product_mult"].get(prod["id"], 1.0)) * float(mods["price_factor_mult"])


func _machine_interest(loc: Dictionary, prod: Dictionary, machine: Dictionary, on_day: int, mods: Dictionary) -> float:
	var price_factor := _price_factor(prod, machine)
	var cond_factor := 0.3 + 0.7 * (float(machine["condition"]) / 100.0)
	# Usa la domanda prima del tetto: il bacino può alimentare più slot.
	return _base_interest(loc, prod, on_day, mods) * price_factor * cond_factor


func _price_ratio(prod: Dictionary, machine: Dictionary) -> float:
	return maxf(float(machine["price"]), 0.01) / float(prod["price"])


func _price_factor(prod: Dictionary, machine: Dictionary) -> float:
	return clampf(pow(float(prod["price"]) / maxf(float(machine["price"]), 0.01),
			GameData.ELASTICITY), 0.2, 2.5)


# Stima con scorte/reputazione correnti, senza simulare guasti o variazioni
# della reputazione nella giornata. Consegne, riparazioni e multe sui guasti
# noti residui sono costi pianificati, non condizionati alla cassa futura.
# Issue #58: il piano di rifornimento si calcola PER PRIMA, perché il giro
# del mattino precede le vendite della stessa giornata: gli incassi sono
# stimati sulle scorte post-consegna del piano effettivo (quello che la cassa
# permetterà davvero) e deliveries/transport riflettono lo stesso piano.
func forecast_next_day() -> Dictionary:
	var next_day := day + 1
	var income := 0.0
	var rent := 0.0
	var operating := false
	var broken := 0
	var delivery_plan := delivery_capacity(next_day) if has_hq() else {}
	var effective: Dictionary = delivery_plan.get("effective", {})
	# Issue #58: mappa loc_id -> {slot: unità consegnate}; più soste per la
	# stessa locazione si sommano per slot (quote split).
	var delivered := {}
	for stop in effective.get("stops", []):
		var loc_id := String(stop["id"])
		var per_loc: Dictionary = delivered.get(loc_id, {})
		for line in stop["lines"]:
			var slot := int(line["slot"])
			per_loc[slot] = int(per_loc.get(slot, 0)) + int(line["units"])
		delivered[loc_id] = per_loc
	for loc in locations:
		var machines: Array = loc["machines"]
		for machine in machines:
			if bool(machine["broken"]):
				broken += 1
		if not _concession_operates_on(loc, next_day):
			continue
		operating = true
		if String(loc["tipo"]) == "pubblico":
			rent += float(loc["concessione"]["canone"])
		var sales := _location_sales(loc, next_day, false, delivered.get(loc["id"], {}))
		for slot in sales:
			income += float(sales[slot]) * maxf(float(machines[slot]["price"]), 0.01)
	var deliveries := float(effective.get("cost", 0.0))
	var transport := float(effective.get("transport_cost", 0.0))
	var hq_cost := hq_daily_cost()
	var repair_count := mini(_hq_resource_total("technicians"), broken)
	var repairs := repair_count * GameData.REPAIR_COST
	var fines := (broken - repair_count) * float(event_modifiers(next_day)["fine_per_broken"])
	return {
		"income": income, "hq_cost": hq_cost, "rent": rent,
		"deliveries": deliveries, "transport": transport, "repairs": repairs, "fines": fines,
		"delta": income - hq_cost - rent - deliveries - repairs - fines,
		"neutral": bankrupt or not operating,
	}


# Stima per prodotto della domanda in una locazione (issue #10): per ogni
# prodotto di GameData replica forecast_for_product (prezzo di listino,
# macchina nuova, reputazione corrente, traffico del giorno on_day;
# default on_day < 0 => day+1) e conta le macchine non rotte installate
# con quel prodotto.
func location_product_demands(location_id: String, on_day := -1) -> Dictionary:
	var out: Dictionary = {}
	var loc := _location(location_id)
	if loc.is_empty():
		return out
	if on_day < 0:
		on_day = day + 1
	var counts: Dictionary = {}
	if loc.has("machines") and loc["machines"] is Array:
		for m in loc["machines"]:
			if not bool(m["broken"]):
				var pid: String = String(m["product_id"])
				counts[pid] = int(counts.get(pid, 0)) + 1
	for p in GameData.PRODUCTS:
		var pid: String = String(p["id"])
		var forecast := forecast_for_product(location_id, pid, on_day)
		out[pid] = {
			"name": String(p["name"]),
			"interested": forecast["interested"],
			"sales": forecast["sales"],
			"machines": int(counts.get(pid, 0)),
		}
	return out


# --- Analisi di mercato ------------------------------------------------------

func market_intel_cost(loc_id: String) -> float:
	return 0.0 if _location(loc_id).is_empty() or has_market_intel(loc_id) else GameData.MARKET_SURVEY_COST


func has_market_intel(loc_id: String, on_day := -1) -> bool:
	var loc := _location(loc_id)
	if loc.is_empty():
		return false
	var date := day if on_day < 0 else on_day
	return bool(loc["unlocked"]) or reputation >= GameData.MARKET_INTEL_REP_FREE \
			or (market_intel.has(loc_id) and date <= market_intel[loc_id])


func buy_market_intel(loc_id: String) -> bool:
	var cost := market_intel_cost(loc_id)
	if bankrupt or cost <= 0.0 or cash < cost:
		return false
	var expiry := day + GameData.MARKET_INTEL_DAYS
	_book_cash("market_survey", -cost)
	market_intel[loc_id] = expiry
	_log("Indagine di mercato: %s (-€%.2f), visibile fino al giorno %d." \
			% [_location(loc_id)["name"], cost, expiry])
	changed.emit()
	return true


func _prune_market_intel() -> void:
	for id in market_intel.keys():
		if market_intel[id] < day:
			market_intel.erase(id)
		else:
			# Il parser JSON può restituire float a valore intero.
			market_intel[id] = int(market_intel[id])


func city_demand_board() -> Dictionary:
	var products := {}
	var districts := {}
	var board := {"products": products, "locations": districts,
		"potential": 0, "covered": 0, "uncovered": 0, "hidden_count": 0}
	for product in GameData.PRODUCTS:
		products[product["id"]] = {"name": product["name"], "potential": 0, "covered": 0,
			"uncovered": 0, "hidden_locations": 0}
	for loc in locations:
		var id := String(loc["id"])
		var known := has_market_intel(id)
		var demands := location_product_demands(id)
		var district := {"name": loc["name"], "tipo": loc["tipo"], "unlocked": loc["unlocked"],
			"known": known, "total_potential": 0, "covered": 0, "uncovered": 0,
			"demands": demands if known else {}}
		districts[id] = district
		if not known:
			board["hidden_count"] += 1
		for pid in demands:
			var demand: Dictionary = demands[pid]
			var total: Dictionary = products[pid]
			var units := int(demand["sales"])
			if not known:
				if units > 0:
					total["hidden_locations"] += 1
				continue
			var covered := units if int(demand["machines"]) > 0 else 0
			total["potential"] += units
			total["covered"] += covered
			total["uncovered"] += units - covered
			district["total_potential"] += units
			district["covered"] += covered
			district["uncovered"] += units - covered
		board["potential"] += district["total_potential"]
		board["covered"] += district["covered"]
		board["uncovered"] += district["uncovered"]
	return board


# Il giorno 1 è lunedì. Le previsioni e le vendite effettive condividono
# la stessa fonte; le vecchie locazioni mantengono il proprio equilibrio.
func traffic_for_day(loc_id: String, on_day: int) -> int:
	var loc := _location(loc_id)
	return 0 if loc.is_empty() else _traffic_for(loc, on_day, event_modifiers(on_day))


func city_activity(on_day: int, phase: int) -> Dictionary:
	var traffic := {}
	var mods := event_modifiers(on_day)
	var index := clampi(phase, 0, CityRhythm.PHASES.size() - 1)
	for loc in locations:
		var id := String(loc["id"])
		traffic[id] = CityRhythm.split(id, _traffic_for(loc, on_day, mods))[index]
	return traffic


func _traffic_for(loc: Dictionary, on_day: int, mods: Dictionary) -> int:
	var rhythm: Array = loc.get("ritmo", [])
	var rhythm_multiplier := 1.0
	if not rhythm.is_empty():
		var weekday := posmod(on_day - 1, 7)
		rhythm_multiplier = float(rhythm[maxi(0, weekday - 4)])
	return roundi(float(loc["traffic"]) * rhythm_multiplier \
			* GameData.prestige_traffic_multiplier(float(loc["prestige"])) \
			* float(mods["traffic_mult"]) * float(mods["loc_traffic_mult"].get(loc["id"], 1.0)))


func location_prestige(loc_id: String) -> Dictionary:
	var score := float(_location(loc_id).get("prestige", 50.0))
	var multiplier := GameData.prestige_traffic_multiplier(score)
	var label := "Basso" if score < 40.0 else ("Alto" if score >= 60.0 else "Neutro")
	return {"score": score, "multiplier": multiplier, "delta_pct": roundi((multiplier - 1.0) * 100.0),
		"label": label}


# Solo concessioni operative; il voto fotografa il servizio dopo le vendite
# ma prima delle riparazioni dei tecnici. Gli slot difettosi contano una volta
# sola anche se hanno più problemi. Il sold-out è un disservizio locale,
# indipendentemente dal bonus alla reputazione globale.
func _update_location_prestige(loc: Dictionary, revenue: float) -> void:
	var delta := -1.5
	if revenue > 0.0:
		var machines: Array = loc["machines"]
		var preferred: Array = loc["preferiti"]
		var covered := {}
		var problems := 0
		for machine in machines:
			var pid := String(machine["product_id"])
			var product := GameData.product_by_id(pid)
			if product.is_empty() or bool(machine["broken"]) or int(machine["stock"]) == 0 \
					or _price_ratio(product, machine) > HIGH_PRICE_RATIO:
				problems += 1
			elif preferred.has(pid):
				covered[pid] = true
		var coverage := float(covered.size()) / maxi(1, preferred.size())
		delta = 0.5 + coverage if problems == 0 else -0.5 - float(problems) / machines.size()
	loc["prestige"] = clampf(float(loc["prestige"]) + delta, 0.0, 100.0)


# --- Commerciale aziendale ---------------------------------------------------
# Unico commerciale dell'impresa. Sblocco permanente quando la rete ha una
# sede operativa, >= COMMERCIAL_MIN_MACHINES macchine attive (non guaste) e
# >= COMMERCIAL_MIN_CONCESSIONS concessioni operative. Stipendio ricorrente
# addebitato in hq_daily_cost senza fee. Un incarico alla volta: parte da una
# sede posseduta, confronta due concessioni candidate non attive e raggiungibili
# lungo la rete stradale e matura al prossimo advance_day. Le stime riusano
# forecast_for_product, canone/patto, stock_unit_cost e trasporto stradale;
# l'indagine di mercato manuale non viene toccata.

static func _new_commerciale() -> Dictionary:
	return {"unlocked": false, "hired": false, "assignment": {}, "last_report": {}}


func _serialize_commerciale() -> Dictionary:
	return _normalize_commerciale(commerciale)


func _normalize_commerciale(data: Variant) -> Dictionary:
	if data == null or typeof(data) != TYPE_DICTIONARY:
		return _new_commerciale()
	var d: Dictionary = data
	return {
		"unlocked": bool(d.get("unlocked", false)),
		"hired": bool(d.get("hired", false)),
		"assignment": _normalize_commercial_assignment(d.get("assignment", {})),
		"last_report": _normalize_commercial_assignment(d.get("last_report", {})),
	}


func _normalize_commercial_assignment(raw: Variant) -> Dictionary:
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = raw
	if d.is_empty():
		return {}
	var candidates: Array = []
	var raw_candidates: Variant = d.get("candidates", [])
	if typeof(raw_candidates) == TYPE_ARRAY:
		for entry in raw_candidates:
			if typeof(entry) == TYPE_DICTIONARY:
				candidates.append(_normalize_commercial_candidate(entry))
	return {
		"site_id": String(d.get("site_id", "")),
		"site_name": String(d.get("site_name", "")),
		"started_day": int(d.get("started_day", 0)),
		"due_day": int(d.get("due_day", 0)),
		"day": int(d.get("day", 0)),
		"resolved_day": int(d.get("resolved_day", 0)),
		"ready": bool(d.get("ready", false)),
		"completed": bool(d.get("completed", false)),
		"reason": String(d.get("reason", "")),
		"guaranteed": false,
		"disclaimer": String(d.get("disclaimer", "")),
		"recommended_id": String(d.get("recommended_id", "")),
		"recommended_accessible": bool(d.get("recommended_accessible", false)),
		"recommended_contract_affordable": bool(d.get("recommended_contract_affordable", false)),
		"alternative_accessible": bool(d.get("alternative_accessible", false)),
		"recommendation_note": String(d.get("recommendation_note", "")),
		"alternative_reason": String(d.get("alternative_reason", "")),
		"considered": int(d.get("considered", candidates.size())),
		"candidates": candidates,
	}


func _normalize_commercial_candidate(raw: Variant) -> Dictionary:
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = raw
	var assumptions_raw: Dictionary = {}
	if typeof(d.get("assumptions", null)) == TYPE_DICTIONARY:
		assumptions_raw = d["assumptions"]
	var demand_raw: Dictionary = {}
	if typeof(d.get("demand", null)) == TYPE_DICTIONARY:
		demand_raw = d["demand"]
	var demand := {}
	for product in GameData.PRODUCTS:
		var pid := String(product["id"])
		if demand_raw.has(pid) and typeof(demand_raw[pid]) == TYPE_DICTIONARY:
			var item: Dictionary = demand_raw[pid]
			demand[pid] = {
				"interested": snappedf(float(item.get("interested", 0.0)), 0.0001),
				"sales": int(item.get("sales", 0)),
				"revenue": _round2(float(item.get("revenue", 0.0))),
			}
	var assumptions := {
		"day": int(assumptions_raw.get("day", 0)),
		"rent_basis": String(assumptions_raw.get("rent_basis", "")),
		"price_basis": String(assumptions_raw.get("price_basis", "")),
		"stock_cost_basis": String(assumptions_raw.get("stock_cost_basis", "")),
		"transport_basis": String(assumptions_raw.get("transport_basis", "")),
		"break_even_formula": String(assumptions_raw.get("break_even_formula", "")),
		"excluded_costs": String(assumptions_raw.get("excluded_costs", "")),
		"entry_cost_basis": String(assumptions_raw.get("entry_cost_basis", "")),
		"cash_basis": String(assumptions_raw.get("cash_basis", "")),
		"daily_rent": _round2(float(assumptions_raw.get("daily_rent", 0.0))),
		"transport_cost": _round2(float(assumptions_raw.get("transport_cost", 0.0))),
		"sale_price": _round2(float(assumptions_raw.get("sale_price", 0.0))),
		"stock_unit_cost": _round2(float(assumptions_raw.get("stock_unit_cost", 0.0))),
		"unit_margin": _round2(float(assumptions_raw.get("unit_margin", 0.0))),
		"guaranteed": false,
	}
	var break_even: Variant = null
	var be_raw: Variant = d.get("break_even_sales", null)
	if typeof(be_raw) == TYPE_INT or typeof(be_raw) == TYPE_FLOAT:
		break_even = _round2(float(be_raw))
	var break_units: Variant = null
	var bu_raw: Variant = d.get("break_even_units", null)
	if typeof(bu_raw) == TYPE_INT or typeof(bu_raw) == TYPE_FLOAT:
		break_units = int(bu_raw)
	return {
		"id": String(d.get("id", "")),
		"name": String(d.get("name", "")),
		"tipo": String(d.get("tipo", "")),
		"distance": int(d.get("distance", 0)),
		"efficiency": _round2(float(d.get("efficiency", 0.0))),
		"transport_cost": _round2(float(d.get("transport_cost", 0.0))),
		"canone_base": _round2(float(d.get("canone_base", 0.0))),
		"patto": _round2(float(d.get("patto", 0.0))),
		"durata": int(d.get("durata", 0)),
		"rep_min": int(d.get("rep_min", 0)),
		"max_machines": int(d.get("max_machines", 1)),
		"daily_rent": _round2(float(d.get("daily_rent", 0.0))),
		# entry_cost resta il costo di riferimento del contratto (compatibilità:
		# pubblico = canone_base, privato = patto). I campi seguenti distinguono
		# contratto e macchina e dichiarano la cassa realmente necessaria.
		"entry_cost": _round2(float(d.get("entry_cost", 0.0))),
		"contract_cost": _round2(float(d.get("contract_cost", d.get("entry_cost", 0.0)))),
		"machine_cost": _round2(float(d.get("machine_cost", 0.0))),
		"total_entry_cost": _round2(float(d.get("total_entry_cost", 0.0))),
		"minimum_winning_bid": _round2(float(d.get("minimum_winning_bid", 0.0))),
		"contract_cash_required": _round2(float(d.get("contract_cash_required", d.get("entry_cost", 0.0)))),
		"total_cash_required": _round2(float(d.get("total_cash_required", 0.0))),
		"cash_available": _round2(float(d.get("cash_available", 0.0))),
		"cash_shortfall": _round2(float(d.get("cash_shortfall", 0.0))),
		"affordable_contract": bool(d.get("affordable_contract", false)),
		"affordable_total": bool(d.get("affordable_total", false)),
		"product_id": String(d.get("product_id", "")),
		"product_name": String(d.get("product_name", "")),
		"sale_price": _round2(float(d.get("sale_price", 0.0))),
		"stock_unit_cost": _round2(float(d.get("stock_unit_cost", 0.0))),
		"unit_margin": _round2(float(d.get("unit_margin", 0.0))),
		"estimated_sales": int(d.get("estimated_sales", 0)),
		"estimated_revenue": _round2(float(d.get("estimated_revenue", 0.0))),
		"estimated_stock_cost": _round2(float(d.get("estimated_stock_cost", 0.0))),
		"estimated_daily_cost": _round2(float(d.get("estimated_daily_cost", 0.0))),
		"estimated_daily_margin": _round2(float(d.get("estimated_daily_margin", 0.0))),
		"break_even_sales": break_even,
		"break_even_units": break_units,
		"guaranteed": false,
		"demand": demand,
		"assumptions": assumptions,
	}


func _commercial_candidate_estimate(site_id: String, loc: Dictionary, target_day: int) -> Dictionary:
	var loc_id := String(loc["id"])
	var service := hq_service_info(site_id, loc_id)
	var distance := int(service["distance"])
	var efficiency := float(service["efficiency"])
	var transport := float(service["transport_cost"])
	var durata := int(loc["durata"])
	var tipo := String(loc["tipo"])
	var canone_base := float(loc.get("canone_base", 0.0))
	var patto := float(loc.get("patto", 0.0))
	var rep_min := int(loc.get("rep_min", 0))
	var max_machines := _location_max_machines(loc)
	var daily_rent := 0.0
	var entry_cost := 0.0
	var rent_basis := ""
	var minimum_winning_bid := 0.0
	var contract_cash_required := 0.0
	var valid_duration := durata > 0
	if tipo == "pubblico":
		# Definizione pubblica invariata: entry_cost = canone_base di
		# riferimento. Cassa e margine simulano invece la stessa offerta.
		entry_cost = snappedf(canone_base, 0.01)
		minimum_winning_bid = _round2(_rival_bid_on_day(loc_id, target_day))
		contract_cash_required = minimum_winning_bid
		daily_rent = minimum_winning_bid
		rent_basis = "Canone di riferimento (canone_base): €%.2f/g. La stima usa un'offerta pari al rivale del giorno del rapporto (€%.2f/g); paghi l'offerta che presenti se vinci." \
				% [entry_cost, minimum_winning_bid]
	else:
		entry_cost = snappedf(patto, 0.01)
		contract_cash_required = entry_cost
		if valid_duration:
			daily_rent = snappedf(patto / float(durata), 0.01)
			rent_basis = "patto una tantum / durata del contratto"
		else:
			rent_basis = "non dichiarabile: durata del contratto non valida"
	var demand := {}
	var best_pid := ""
	var best_product := {}
	var best_sales := 0
	var best_cost := 0.0
	var best_contribution := -INF
	for product in GameData.PRODUCTS:
		var pid := String(product["id"])
		var forecast := forecast_for_product(loc_id, pid, target_day)
		var price := _round2(float(product["price"]))
		var cost := _round2(stock_unit_cost(product, target_day))
		var sales := int(forecast["sales"])
		demand[pid] = {
			"interested": float(forecast["interested"]),
			"sales": sales,
			"revenue": float(forecast["revenue"]),
		}
		var contribution := float(sales) * (price - cost)
		if best_pid.is_empty() or contribution > best_contribution + 1e-9:
			best_pid = pid
			best_product = product
			best_sales = sales
			best_cost = cost
			best_contribution = contribution
	if best_product.is_empty():
		best_product = GameData.product_by_id("water")
		best_pid = "water"
		best_cost = stock_unit_cost(best_product, target_day)
	var sale_price := float(best_product.get("price", 0.0))
	var unit_margin := sale_price - best_cost
	var estimated_revenue := snappedf(float(best_sales) * sale_price, 0.01)
	var estimated_stock_cost := snappedf(float(best_sales) * best_cost, 0.01)
	var estimated_daily_cost := snappedf(daily_rent + transport + estimated_stock_cost, 0.01)
	var estimated_daily_margin := snappedf(estimated_revenue - estimated_daily_cost, 0.01)
	var contract_cost := snappedf(entry_cost, 0.01)
	var machine_cost := _round2(GameData.MACHINE_COST)
	var total_entry_cost := snappedf(contract_cost + machine_cost, 0.01)
	var total_cash_required := snappedf(contract_cash_required + machine_cost, 0.01)
	var cash_available := _round2(cash)
	var affordable_contract := cash_available + 0.001 >= snappedf(contract_cash_required, 0.01)
	var affordable_total := cash_available + 0.001 >= total_cash_required
	var cash_shortfall := snappedf(maxf(0.0, total_cash_required - cash_available), 0.01)
	var break_formula := "non derivabile: margine unitario <= 0 o ipotesi non dichiarabili"
	var break_even: Variant = null
	var break_units: Variant = null
	var assumptions_ok := not best_pid.is_empty() and distance >= 0 and unit_margin > 0.0 \
			and is_finite(daily_rent) and is_finite(transport) and is_finite(unit_margin)
	if tipo != "pubblico" and not valid_duration:
		assumptions_ok = false
	if assumptions_ok:
		var daily_fixed := daily_rent + transport
		if daily_fixed <= 0.0:
			break_even = 0.0
			break_units = 0
		else:
			break_even = snappedf(daily_fixed / unit_margin, 0.01)
			break_units = int(ceili(daily_fixed / unit_margin - 1e-9))
		break_formula = "ceil((daily_rent + transport_cost) / unit_margin), con un viaggio di rifornimento al giorno"
	return _normalize_commercial_candidate({
		"id": loc_id,
		"name": String(loc["name"]),
		"tipo": tipo,
		"distance": distance,
		"efficiency": efficiency,
		"transport_cost": transport,
		"canone_base": canone_base,
		"patto": patto,
		"durata": durata,
		"rep_min": rep_min,
		"max_machines": max_machines,
		"daily_rent": daily_rent,
		"entry_cost": entry_cost,
		"contract_cost": contract_cost,
		"machine_cost": machine_cost,
		"total_entry_cost": total_entry_cost,
		"minimum_winning_bid": minimum_winning_bid,
		"contract_cash_required": snappedf(contract_cash_required, 0.01),
		"total_cash_required": total_cash_required,
		"cash_available": cash_available,
		"cash_shortfall": cash_shortfall,
		"affordable_contract": affordable_contract,
		"affordable_total": affordable_total,
		"product_id": best_pid,
		"product_name": String(best_product.get("name", "")),
		"sale_price": sale_price,
		"stock_unit_cost": best_cost,
		"unit_margin": unit_margin,
		"estimated_sales": best_sales,
		"estimated_revenue": estimated_revenue,
		"estimated_stock_cost": estimated_stock_cost,
		"estimated_daily_cost": estimated_daily_cost,
		"estimated_daily_margin": estimated_daily_margin,
		"break_even_sales": break_even,
		"break_even_units": break_units,
		"guaranteed": false,
		"demand": demand,
		"assumptions": {
			"day": target_day,
			"rent_basis": rent_basis,
			"price_basis": "prezzo di listino del prodotto, macchina nuova, senza sconti",
			"stock_cost_basis": "costo di acquisto delle scorte, inclusi gli eventi previsti per il giorno del rapporto",
			"transport_basis": "un viaggio di rifornimento al giorno lungo la rete stradale dalla sede scelta",
			"break_even_formula": break_formula,
			"excluded_costs": "Le stime non includono ammortamento del distributore, stipendi (commerciale e sede), imprevisti e investimenti.",
			"entry_cost_basis": ("entry_cost = canone_base di riferimento del bando (primo canone dell'offerta di riferimento); il costo del contratto da vincere è l'offerta minima vincente ≥ rivale (€%.2f)" % minimum_winning_bid) if tipo == "pubblico" else "entry_cost = patto una tantum (costo del contratto); il canone giornaliero stimato è patto / durata",
			"cash_basis": "cassa necessaria = costo del contratto da versare (offerta minima vincente del bando o patto) + una macchina nuova (€%.2f); se un distributore è già in magazzino non serve acquistarlo" % machine_cost,
			"daily_rent": daily_rent,
			"transport_cost": transport,
			"sale_price": sale_price,
			"stock_unit_cost": best_cost,
			"unit_margin": unit_margin,
			"guaranteed": false,
		},
	})


# Controllo leggero (niente stime): almeno due concessioni non attive
# raggiungibili via strada dalla sede scelta. Usato all'avvio dell'incarico.
func _commercial_has_two_candidates(site_id: String) -> bool:
	var found := 0
	for loc in locations:
		if bool(loc["unlocked"]):
			continue
		if reputation < float(loc.get("rep_min", 0)):
			continue
		if hq_road_distance(site_id, String(loc["id"])) >= 0:
			found += 1
			if found >= 2:
				return true
	return false


# Ordinamento canonico delle stime: margine decrescente, ricavo decrescente,
# id crescente (parità deterministica, indipendente dall'ordine del catalogo).
static func _commercial_candidate_before(a: Dictionary, b: Dictionary) -> bool:
	var margin_a := float(a["estimated_daily_margin"])
	var margin_b := float(b["estimated_daily_margin"])
	if not is_equal_approx(margin_a, margin_b):
		return margin_a > margin_b
	var revenue_a := float(a["estimated_revenue"])
	var revenue_b := float(b["estimated_revenue"])
	if not is_equal_approx(revenue_a, revenue_b):
		return revenue_a > revenue_b
	return String(a["id"]) < String(b["id"])


func _commercial_candidates_for_site(site_id: String, target_day: int) -> Array:
	var options: Array = []
	for loc in locations:
		if bool(loc["unlocked"]):
			continue
		if reputation < float(loc.get("rep_min", 0)):
			continue
		var loc_id := String(loc["id"])
		var service := hq_service_info(site_id, loc_id)
		if not bool(service["reachable"]):
			continue
		options.append(_commercial_candidate_estimate(site_id, loc, target_day))
	options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _commercial_candidate_before(a, b))
	return options


# Confronto per l'alternativa a minore esborso iniziale: totale cassa
# richiesto crescente, poi margine decrescente, poi id crescente.
static func _commercial_lower_outlay_before(a: Dictionary, b: Dictionary) -> bool:
	var cost_a := float(a.get("total_cash_required", 0.0))
	var cost_b := float(b.get("total_cash_required", 0.0))
	if not is_equal_approx(cost_a, cost_b):
		return cost_a < cost_b
	var margin_a := float(a.get("estimated_daily_margin", 0.0))
	var margin_b := float(b.get("estimated_daily_margin", 0.0))
	if not is_equal_approx(margin_a, margin_b):
		return margin_a > margin_b
	return String(a.get("id", "")) < String(b.get("id", ""))


# Confronto per l'alternativa più vicina: distanza crescente, poi margine
# decrescente, poi id crescente.
static func _commercial_closer_before(a: Dictionary, b: Dictionary) -> bool:
	var dist_a := int(a.get("distance", 0))
	var dist_b := int(b.get("distance", 0))
	if dist_a != dist_b:
		return dist_a < dist_b
	var margin_a := float(a.get("estimated_daily_margin", 0.0))
	var margin_b := float(b.get("estimated_daily_margin", 0.0))
	if not is_equal_approx(margin_a, margin_b):
		return margin_a > margin_b
	return String(a.get("id", "")) < String(b.get("id", ""))


# Sceglie le due opportunità del report: la prima è sempre la migliore
# stima (opzioni[0]); la seconda è un'alternativa che rappresenti una
# decisione reale:
#   1. minore esborso iniziale (totale cassa contratto + macchina), tra le
#      candidate con margine stimato positivo e cassa richiesta strettamente
#      inferiore alla migliore;
#   2. altrimenti più vicina (distanza minore), tra quelle con margine
#      positivo;
#   3. altrimenti fallback alla seconda migliore stima in ordine canonico.
# La motivazione è restituita in "alternative_reason".
func _commercial_select_pair(options: Array) -> Dictionary:
	if options.is_empty():
		return {"candidates": [], "alternative_reason": ""}
	var best: Dictionary = options[0]
	if options.size() < 2:
		return {"candidates": [best], "alternative_reason": ""}
	var rest: Array = options.slice(1)
	var best_cost := float(best.get("total_cash_required", 0.0))
	var lower: Array = []
	for raw in rest:
		var entry: Dictionary = raw
		var margin := float(entry.get("estimated_daily_margin", 0.0))
		var cost := float(entry.get("total_cash_required", 0.0))
		if margin > 0.0 and cost < best_cost - 0.005:
			lower.append(entry)
	if not lower.is_empty():
		lower.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _commercial_lower_outlay_before(a, b))
		var alt: Dictionary = lower[0]
		return {
			"candidates": [best, alt],
			"alternative_reason": "minore esborso iniziale: €%.2f contro €%.2f (contratto + macchina)" \
					% [float(alt["total_cash_required"]), best_cost],
		}
	var best_distance := int(best.get("distance", -1))
	var closer: Array = []
	if best_distance >= 0:
		for raw in rest:
			var entry: Dictionary = raw
			var margin := float(entry.get("estimated_daily_margin", 0.0))
			var distance := int(entry.get("distance", -1))
			if margin > 0.0 and distance >= 0 and distance < best_distance:
				closer.append(entry)
	if not closer.is_empty():
		closer.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _commercial_closer_before(a, b))
		var alt_closer: Dictionary = closer[0]
		return {
			"candidates": [best, alt_closer],
			"alternative_reason": "più vicina: %d tile contro %d" \
					% [int(alt_closer["distance"]), best_distance],
		}
	var fallback: Dictionary = rest[0]
	return {
		"candidates": [best, fallback],
		"alternative_reason": "seconda migliore stima (nessuna alternativa con margine positivo a minore esborso iniziale o più vicina)",
	}


# Nota di trasparenza sulla raccomandazione: non spaccia mai per accessibile
# una stima che la cassa attuale non copre.
func _commercial_recommendation_note(best: Dictionary, alt: Dictionary) -> String:
	var cash_now := float(best.get("cash_available", 0.0))
	var contract := float(best.get("contract_cash_required", 0.0))
	var machine := float(best.get("machine_cost", 0.0))
	var total := float(best.get("total_cash_required", 0.0))
	var shortfall := float(best.get("cash_shortfall", 0.0))
	var alt_text := ""
	if not alt.is_empty() and bool(alt.get("affordable_total", false)):
		alt_text = " Alternativa accessibile con la cassa attuale: %s." \
				% String(alt.get("name", alt.get("id", "")))
	if bool(best.get("affordable_total", false)):
		return "Migliore stima accessibile con la cassa attuale (€%.2f): copre contratto €%.2f + macchina nuova €%.2f (totale €%.2f).%s" \
				% [cash_now, contract, machine, total, alt_text]
	if bool(best.get("affordable_contract", false)):
		return "Migliore stima non del tutto accessibile con la cassa attuale (€%.2f): copre il contratto €%.2f ma non la macchina nuova €%.2f; mancano €%.2f (totale €%.2f).%s" \
				% [cash_now, contract, machine, shortfall, total, alt_text]
	return "Migliore stima non accessibile con la cassa attuale (€%.2f): servono €%.2f (contratto €%.2f + macchina nuova €%.2f); mancano €%.2f.%s" \
			% [cash_now, total, contract, machine, shortfall, alt_text]


func _commerciale_requirements() -> Dictionary:
	var operational_sites := 0
	for id in owned_hq_ids():
		if _hq_teams(hq_sites[id]) > 0:
			operational_sites += 1
	var concessions := 0
	var machines := 0
	for loc in locations:
		if not _concession_operates_on(loc, day):
			continue
		var loc_machines: Array = loc["machines"] if loc.has("machines") else []
		var has_active_machine := false
		for machine in loc_machines:
			if not bool(machine["broken"]):
				machines += 1
				has_active_machine = true
		# Una concessione conta solo se copre almeno una macchina attiva:
		# una concessione vuota non basta a raggiungere il requisito.
		if has_active_machine:
			concessions += 1
	var met := operational_sites > 0 and machines >= GameData.COMMERCIAL_MIN_MACHINES \
			and concessions >= GameData.COMMERCIAL_MIN_CONCESSIONS
	return {
		"operational_hq": operational_sites > 0,
		"operational_hq_count": operational_sites,
		"active_machines": machines,
		"active_concessions": concessions,
		"machines_required": GameData.COMMERCIAL_MIN_MACHINES,
		"concessions_required": GameData.COMMERCIAL_MIN_CONCESSIONS,
		"met": met,
	}


func _refresh_commerciale_unlock(announce := true) -> bool:
	if bool(commerciale.get("unlocked", false)):
		return false
	var req := _commerciale_requirements()
	if not bool(req["met"]):
		return false
	commerciale["unlocked"] = true
	if announce:
		_log("Commerciale sbloccato: sede operativa e rete di almeno %d macchine in %d concessioni attive." \
				% [GameData.COMMERCIAL_MIN_MACHINES, GameData.COMMERCIAL_MIN_CONCESSIONS])
	return true


func _commercial_site_issue(site_id: String) -> String:
	if not hq_sites.has(site_id) or not GameData.hq_sites_for_world(world_version).has(site_id):
		return "sede non più posseduta"
	if _hq_teams(hq_sites[site_id]) <= 0:
		return "sede non più operativa"
	return ""


func _apply_commerciale(data: Variant) -> void:
	commerciale = _normalize_commerciale(data)
	var assignment: Dictionary = commerciale["assignment"]
	if not assignment.is_empty():
		var issue := _commercial_site_issue(String(assignment.get("site_id", "")))
		if not issue.is_empty():
			var canceled := _normalize_commercial_assignment(assignment)
			canceled["ready"] = true
			canceled["completed"] = false
			canceled["day"] = day
			canceled["resolved_day"] = day
			canceled["reason"] = issue
			commerciale["last_report"] = canceled
			commerciale["assignment"] = {}


# Stato pronto per UI/report: tutte le copie sono difensive. Chiavi:
#   unlocked, hired, eligible, can_hire, can_fire, salary (tariffa),
#   daily_salary (addebito giornaliero se assunto), fee (0.0), requirements,
#   missing, owned_sites, active_assignment, report, report_ready.
# L'incarico attivo e' solo in attesa (candidates vuoto): le due candidate e
# le stime sono calcolate al momento della risoluzione e messe in report.
# Le stime non sono mai garantite.
func commerciale_status() -> Dictionary:
	var unlocked := bool(commerciale.get("unlocked", false))
	var hired := bool(commerciale.get("hired", false))
	var req := _commerciale_requirements()
	var assignment: Dictionary = {}
	if typeof(commerciale.get("assignment", null)) == TYPE_DICTIONARY:
		assignment = commerciale["assignment"]
	var report: Dictionary = {}
	if typeof(commerciale.get("last_report", null)) == TYPE_DICTIONARY:
		report = commerciale["last_report"]
	var missing: Array = []
	if not bool(req["operational_hq"]):
		missing.append("serve una sede operativa (furgone e operatore)")
	if int(req["active_machines"]) < GameData.COMMERCIAL_MIN_MACHINES:
		missing.append("servono almeno %d macchine attive" % GameData.COMMERCIAL_MIN_MACHINES)
	if int(req["active_concessions"]) < GameData.COMMERCIAL_MIN_CONCESSIONS:
		missing.append("servono almeno %d concessioni attive" % GameData.COMMERCIAL_MIN_CONCESSIONS)
	return {
		"unlocked": unlocked,
		"hired": hired,
		"eligible": bool(req["met"]),
		"can_hire": not bankrupt and not hired and (unlocked or bool(req["met"])),
		"can_fire": hired,
		"salary": GameData.COMMERCIAL_SALARY,
		"daily_salary": GameData.COMMERCIAL_SALARY if hired else 0.0,
		"fee": 0.0,
		"requirements": req,
		"missing": missing,
		"owned_sites": owned_hq_ids().duplicate(),
		"active_assignment": assignment.duplicate(true),
		"report": report.duplicate(true),
		"report_ready": not report.is_empty() and bool(report.get("ready", false)),
	}


func assumi_commerciale() -> bool:
	if bankrupt or bool(commerciale.get("hired", false)):
		return false
	if not bool(commerciale.get("unlocked", false)):
		if not _refresh_commerciale_unlock():
			return false
	commerciale["hired"] = true
	_log("Commerciale assunto: stipendio €%.2f/giorno, nessun costo di ingresso." % GameData.COMMERCIAL_SALARY)
	changed.emit()
	return true


func licenzia_commerciale() -> bool:
	if not bool(commerciale.get("hired", false)):
		return false
	commerciale["hired"] = false
	_cancel_commercial_assignment("commerciale licenziato")
	_log("Commerciale licenziato: stipendio sospeso, sblocco conservato.")
	changed.emit()
	return true


func avvia_incarico_commerciale(site_id: String) -> bool:
	if bankrupt or not bool(commerciale.get("hired", false)):
		return false
	var active: Variant = commerciale.get("assignment", {})
	if typeof(active) != TYPE_DICTIONARY or not (active as Dictionary).is_empty():
		return false
	if not owned_hq_ids().has(site_id):
		return false
	if _commercial_site_issue(site_id) != "":
		return false
	# Controllo leggero all'avvio: nessuna stima e nessun nome di candidato
	# nel log. La selezione delle due concessioni avviene alla risoluzione.
	if not _commercial_has_two_candidates(site_id):
		return false
	var target_day := day + 1
	var catalog := GameData.hq_sites_for_world(world_version)
	var raw_site: Variant = catalog.get(site_id, null)
	var site_info: Dictionary = raw_site if typeof(raw_site) == TYPE_DICTIONARY else {}
	var site_name := String(site_info.get("name", site_id))
	var assignment := _normalize_commercial_assignment({
		"site_id": site_id,
		"site_name": site_name,
		"started_day": day,
		"due_day": target_day,
		"day": target_day,
		"resolved_day": 0,
		"ready": false,
		"completed": false,
		"reason": "",
		"guaranteed": false,
		"disclaimer": COMMERCIAL_DISCLAIMER,
		"recommended_id": "",
		"considered": 0,
		"candidates": [],
	})
	commerciale["assignment"] = assignment
	_log("Incarico commerciale avviato da %s: esito il giorno %d." % [site_name, target_day])
	changed.emit()
	return true


func _resolve_commercial_assignment() -> void:
	var active: Variant = commerciale.get("assignment", {})
	if typeof(active) != TYPE_DICTIONARY or (active as Dictionary).is_empty():
		return
	var assignment: Dictionary = active
	if int(assignment.get("due_day", 0)) > day:
		return
	var site_id := String(assignment.get("site_id", ""))
	var issue := _commercial_site_issue(site_id)
	if not issue.is_empty():
		_cancel_commercial_assignment(issue)
		return
	# Selezione al momento della risoluzione: eventuali lotti diventati attivi
	# nel frattempo sono esclusi e si ricalcolano le stime sul giorno corrente.
	var options := _commercial_candidates_for_site(site_id, day)
	if options.size() < 2:
		_cancel_commercial_assignment("meno di 2 concessioni candidate non attive raggiungibili")
		return
	var catalog := GameData.hq_sites_for_world(world_version)
	var raw_site: Variant = catalog.get(site_id, null)
	var site_info: Dictionary = raw_site if typeof(raw_site) == TYPE_DICTIONARY else {}
	var site_name := String(site_info.get("name", site_id))
	var selection := _commercial_select_pair(options)
	var picked: Array = selection["candidates"]
	var best: Dictionary = picked[0]
	var alt: Dictionary = picked[1] if picked.size() > 1 else {}
	var rec_accessible := bool(best.get("affordable_total", false))
	var report := _normalize_commercial_assignment({
		"site_id": site_id,
		"site_name": site_name,
		"started_day": int(assignment.get("started_day", day)),
		"due_day": int(assignment.get("due_day", day)),
		"day": day,
		"resolved_day": day,
		"ready": true,
		"completed": true,
		"reason": "",
		"guaranteed": false,
		"disclaimer": COMMERCIAL_DISCLAIMER,
		"recommended_id": String(best["id"]),
		"recommended_accessible": rec_accessible,
		"recommended_contract_affordable": bool(best.get("affordable_contract", false)),
		"alternative_accessible": not alt.is_empty() and bool(alt.get("affordable_total", false)),
		"recommendation_note": _commercial_recommendation_note(best, alt),
		"alternative_reason": String(selection.get("alternative_reason", "")),
		"considered": options.size(),
		"candidates": picked,
	})
	commerciale["last_report"] = report
	commerciale["assignment"] = {}
	var access_note := "" if rec_accessible else " (non accessibile con la cassa attuale)"
	_log("Incarico commerciale concluso (giorno %d): %s — confronto pronto, migliore stima: %s%s." \
			% [day, site_name, String(best["name"]), access_note])


func _cancel_commercial_assignment_for_site(site_id: String, reason: String) -> bool:
	var active: Variant = commerciale.get("assignment", {})
	if typeof(active) != TYPE_DICTIONARY or (active as Dictionary).is_empty():
		return false
	if String((active as Dictionary).get("site_id", "")) != site_id:
		return false
	return _cancel_commercial_assignment(reason)


func _cancel_commercial_assignment(reason: String) -> bool:
	var active: Variant = commerciale.get("assignment", {})
	if typeof(active) != TYPE_DICTIONARY or (active as Dictionary).is_empty():
		return false
	var report := _normalize_commercial_assignment(active)
	report["ready"] = true
	report["completed"] = false
	report["day"] = day
	report["resolved_day"] = day
	report["reason"] = reason
	commerciale["last_report"] = report
	commerciale["assignment"] = {}
	_log("Incarico commerciale annullato: %s." % reason)
	return true


# --- Gazzetta e decisioni ----------------------------------------------------

func price_advice(loc_id: String, slot := 0) -> Dictionary:
	var loc := _location(loc_id)
	var machine := _machine_at(loc, slot)
	var result := {"too_high": false, "ratio": 1.0, "text": ""}
	if machine.is_empty():
		return result
	var product := GameData.product_by_id(String(machine["product_id"]))
	if product.is_empty():
		return result
	var ratio := _price_ratio(product, machine)
	result["ratio"] = ratio
	if ratio > HIGH_PRICE_RATIO:
		# Isola l'effetto del prezzo: stesso potenziale, senza scorte/usura.
		var forecast := forecast_for_product(loc_id, String(product["id"]))
		var at_price := mini(roundi(float(forecast["interested"]) * _price_factor(product, machine)),
				GameData.MACHINE_DAILY_CAP)
		if at_price < int(forecast["sales"]):
			result["too_high"] = true
			result["text"] = "%s: %s troppo caro (stima %d/%d)." \
					% [loc["name"], product["name"], at_price, int(forecast["sales"])]
	return result


func pending_decisions() -> Array:
	var out: Array = []
	var can_install := false
	for loc in locations:
		if not bool(loc["unlocked"]):
			continue
		var id := String(loc["id"])
		var name := String(loc["name"])
		var concession: Dictionary = loc["concessione"]
		var remaining := int(concession["scade_al"]) - day
		if bool(concession["scaduta"]) or (bool(concession["attiva"]) and remaining < 0):
			out.append(_decision("expired", id, "%s: rinnovo €%.2f." % [name, renew_cost(id)], 100))
			continue
		if not _concession_operates_on(loc, day):
			continue
		var machines: Array = loc["machines"]
		can_install = can_install or machines.size() < _location_max_machines(loc)
		var broken := false
		var empty := false
		var low_stock := false
		for machine in machines:
			broken = broken or bool(machine["broken"])
			empty = empty or int(machine["stock"]) == 0
			low_stock = low_stock or float(machine["stock"]) <= GameData.MACHINE_CAPACITY / 4.0
		if broken:
			out.append(_decision("broken", id, "%s: ripara il distributore." % name, 80))
		elif empty:
			out.append(_decision("empty", id, "%s: distributore vuoto." % name, 70))
		elif remaining <= 3:
			var when := "oggi" if remaining == 0 else ("domani" if remaining == 1 else "tra %d giorni" % remaining)
			out.append(_decision("expiring", id, "%s: concessione in scadenza %s." % [name, when], 60))
		elif low_stock:
			out.append(_decision("low_stock", id, "%s: scorte basse." % name, 50))
	var stall := stall_indicator()
	if bool(stall["stuck"]):
		out.append(_decision("stall", "", "Cassa in stallo: servono €%.2f." % float(stall["needed"]), 90))
	if _hq_resource_total("machines") > 0 and can_install:
		out.append(_decision("warehouse", "", "Installa un distributore dal magazzino.", 40))
	if has_hq():
		var teams := 0
		for id in owned_hq_ids():
			teams += _hq_teams(hq_sites[id])
		if teams == 0:
			out.append(_decision("hq_no_team", "", "Nessuna squadra consegne operativa.", 30))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["priority"] != b["priority"]:
			return a["priority"] > b["priority"]
		return String(a["loc_id"]) < String(b["loc_id"]))
	return out


func _decision(kind: String, loc_id: String, text: String, priority: int) -> Dictionary:
	return {"kind": kind, "loc_id": loc_id, "text": text, "priority": priority}


func daily_briefing() -> Dictionary:
	var date := day - 1
	var result: Dictionary = _finance_rows(date, date)[0]
	# Non stimare il venduto per prodotto: lo storico salva incassi aggregati
	# per locazione e il prodotto/il prezzo corrente potrebbero essere diversi.
	result.merge({"available": day > 1, "best": {}, "weakest": {},
		"top_product": {}, "worst_product": {}, "notes": []})
	if day <= 1:
		return result
	for loc in locations:
		var id := String(loc["id"])
		var revenue := 0.0
		for record in finanze_storico.get(id, []):
			if int(record["day"]) == date:
				revenue += float(record["revenue"])
		var entry := {"loc_id": id, "name": loc["name"], "revenue": revenue}
		if revenue > float(result["best"].get("revenue", 0.0)):
			result["best"] = entry
		var machines: Array = loc["machines"]
		if _concession_operates_on(loc, day) and not machines.is_empty():
			if revenue < float(result["weakest"].get("revenue", INF)):
				result["weakest"] = entry
	for decision in pending_decisions():
		result["notes"].append(decision["text"])
	for loc in locations:
		if not _concession_operates_on(loc, day):
			continue
		var id := String(loc["id"])
		for slot in range(machine_count(id)):
			var advice := price_advice(id, slot)
			if bool(advice["too_high"]) and not result["notes"].has(advice["text"]):
				result["notes"].append(advice["text"])
	return result


# --- Indicatore di stallo (v0.3.0, proposta sola-lettura) ----------------------
# "Cassa senza operazioni": la situazione in cui il giocatore non può
# sostenere ALCUNA operazione capace di generare incassi — tutte le macchine
# attive sono guaste o senza scorte e la cassa non basta per la riparazione /
# rifornimento / nuovo distributore più economico.
# v0.3 ESPONE SOLO un indicatore di sola lettura (nessun effetto collaterale,
# nessun win/loss modificato): v0.4 l'orchestratore deciderà se e come
# mostrarlo o aggiungere condizioni di perdita.
# Non considerati: concessioni scadute (il rinnovo è una scelta separata, la
# UI già la segnala) e i canoni di domani (la pressione di cassa non entra
# nell'indicatore).

func stall_indicator() -> Dictionary:
	var result := {"stuck": false, "needed": 0.0, "cash": cash, "reason": ""}
	var active := 0
	var selling := false
	var needed := INF
	var stored := _hq_resource_total("machines")
	for loc in locations:
		if not bool(loc["unlocked"]) or bool(loc["concessione"]["scaduta"]):
			continue
		active += 1
		var machines: Array = loc["machines"] if loc.has("machines") else []
		if machines.is_empty():
			var machine_cost := 0.0 if stored > 0 else GameData.MACHINE_COST
			if GameData.is_expanded_world(world_version) and not has_hq():
				machine_cost += GameData.HQ_LOT_PRICE
			needed = minf(needed, machine_cost + _cheapest_restock())
			continue
		# Locazione con macchine: vende se almeno una non rotta con scorta.
		for m in machines:
			if not bool(m["broken"]) and int(m["stock"]) > 0:
				selling = true
			if bool(m["broken"]):
				needed = minf(needed, GameData.REPAIR_COST)
			else:
				var missing: int = GameData.MACHINE_CAPACITY - int(m["stock"])
				var prod := GameData.product_by_id(String(m["product_id"]))
				if missing > 0 and not prod.is_empty():
					needed = minf(needed, stock_purchase_cost(prod, missing))
	# C'è almeno una macchina che venderà domani: non c'è stallo.
	if selling or active == 0:
		return result
	# Il manuale non paga trasporto. Un giro automatico parziale può
	# sbloccare la situazione a minor costo, ma solo pagando l'intero piano.
	if has_hq():
		var plan := delivery_capacity(day + 1)
		if int(plan["units"]) > 0:
			needed = minf(needed, float(plan["cost"]))
	# Nessuna macchina vende e non si può pagare l'operazione più economica.
	if needed == INF or cash >= needed:
		return result
	result["stuck"] = true
	result["needed"] = needed
	result["reason"] = "Cassa insufficiente per l'operazione più economica (€%.2f): nessun incasso previsto." % needed
	return result


# Costo del rifornimento pieno del prodotto più economico disponibile.
func _cheapest_restock() -> float:
	var best := INF
	for p in GameData.PRODUCTS:
		best = minf(best, stock_purchase_cost(p, GameData.MACHINE_CAPACITY))
	return best


# --- Utilità ---------------------------------------------------------------

func _log(text: String) -> void:
	log_lines.append(text)
	if log_lines.size() > MAX_LOG_LINES:
		log_lines.pop_front()
