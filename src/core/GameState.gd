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
# Trasferimento sede (issue #44): hq_offer(site_id) espande i campi per il
# trasferimento (trade_in, transfer_due, excess, transfer_fits,
# can_transfer) quando si possiede un'ALTRA sede; transfer_hq(site_id)
# cambia lotto in un'unica operazione conservando flotta, personale,
# tecnici, magazzino, priorità e distributori installati. Conguaglio =
# prezzo nuova sede − 70% del prezzo della sede attuale (HQ_RESALE_FRACTION,
# GameData): il valore di permuta è SOLO il lotto (furgoni/magazzino non
# si vendono); se il 70% supera il prezzo la differenza entra in cassa.
# Verso una sede più piccola il trasferimento è BLOCCATO finché le
# eccedenze (furgoni/operatori/tecnici/magazzino) non sono ridotte:
# nessuna azione distruttiva automatica. buy_hq resta possibile solo
# senza sede. Nessun campo nuovo nello snapshot: SCHEMA_VERSION resta 1.
# ---------------------------------------------------------------------------

signal changed
signal save_failed(error: Error)

const MAX_LOG_LINES := 60
const CityRhythm := preload("res://src/core/CityRhythm.gd")
# Finestra mobile di location_finances: ultimi N giorni, giorno corrente incluso.
const FINANCE_WINDOW_DAYS := 7
const HQ_FINANCE_ID := "@sede"
const FINANCE_COLUMNS := ["revenue", "stock_cost", "rent", "maintenance"]
const HIGH_PRICE_RATIO := 1.25
const OPERATING_COUNTERS := ["revenue", "resale", "stock_cost", "rent", "maintenance",
	"hq_cost", "market_survey", "other_expenses"]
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
const MISS_REASON_CASH := "cassa insufficiente per acquistare le scorte"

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
var hq_site_id := ""
var hq_vehicles := 0
var hq_staff := 0
# Tecnici (issue #25): ogni tecnico ripara automaticamente UNA macchina
# guasta al giorno (costo REPAIR_COST in cassa). Posti limitati dalla sede
# (GameData.HQ_SITES[...].technicians); azzerati alla vendita della sede.
var hq_technicians := 0
# Distributori pronti in magazzino (issue #21/#22): limitati dai posti del
# lotto sede (GameData.HQ_SITES[...].storage) e persistiti nel campo
# "hq_machines" dello snapshot. I distributori si aggiungono alle locazioni
# SOLO da qui: buy_machine() installa dal magazzino (nessun addebito in
# cassa) e remove_machine() riporta la macchina rimossa in magazzino (serve
# una sede con posto libero, nessun rimborso). L'acquisto/vendita dei
# distributori pronti passa da manage_warehouse (€250 / +€175).
var hq_machines := 0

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
# {id,name,units}, "missed": Array di {id,name,units,reason}, "cost":
# float}. Vuoto finché non c'è stata una sessione con sede; si svuota a
# nuova partita, al caricamento e nei giorni senza sede.
var last_delivery_report: Dictionary = {}

# Storico finanziario mobile per locazione (v0.3.0). Chiave: id locazione;
# valore: Array di record giornalieri, uno per giorno con attività:
#   {"day": int, "revenue": float, "stock_cost": float, "rent": float,
#    "maintenance": float}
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
	var previous_hq := hq_site_id
	var previous_vehicles := hq_vehicles
	var previous_staff := hq_staff
	var previous_technicians := hq_technicians
	var previous_machines := hq_machines
	var previous_priorities: Dictionary = delivery_priorities.duplicate()
	var previous_intel: Dictionary = market_intel.duplicate()
	var previous_report: Dictionary = last_delivery_report.duplicate(true)
	_reset_state()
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
		hq_site_id = previous_hq
		hq_vehicles = previous_vehicles
		hq_staff = previous_staff
		hq_technicians = previous_technicians
		hq_machines = previous_machines
		delivery_priorities = previous_priorities
		market_intel = previous_intel
		last_delivery_report = previous_report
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
# [0, 2147483647]; lo 0 resta riservato al layout predefinito/legacy.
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
	hq_site_id = String(snapshot.get("hq_site_id", ""))
	hq_vehicles = int(snapshot.get("hq_vehicles", 0))
	hq_staff = int(snapshot.get("hq_staff", 0))
	# Tecnici (issue #25): campo OPZIONALE. Assente (salvataggi precedenti
	# alla slice tecnici) => 0.
	hq_technicians = int(snapshot.get("hq_technicians", 0))
	# Distributori pronti in magazzino: campo OPZIONALE (assente => 0,
	# salvataggi precedenti alla slice "magazzino").
	hq_machines = int(snapshot.get("hq_machines", 0))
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
	hq_site_id = ""
	hq_vehicles = 0
	hq_staff = 0
	hq_technicians = 0
	hq_machines = 0
	delivery_priorities.clear()
	market_intel.clear()
	last_delivery_report = {}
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
		"hq_site_id": hq_site_id,
		"hq_vehicles": hq_vehicles,
		"hq_staff": hq_staff,
		"hq_technicians": hq_technicians,
		"hq_machines": hq_machines,
		"locations": locs,
		"market_intel": market_intel.duplicate(),
		"finanze": _serialize_finanze(),
		"priorita": _serialize_priorities(),
		"log_lines": log_lines.duplicate(),
	}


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
	market_intel = snapshot.get("market_intel", {}).duplicate()
	_prune_market_intel()
	# Il consuntivo delle consegne vive solo in memoria (non si persiste):
	# dopo un caricamento non c'è un giro di oggi da mostrare, e il primo
	# advance_day lo riscrive.
	last_delivery_report = {}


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
	var definitions := GameData.LOCATIONS
	if world_version == GameData.CURRENT_WORLD:
		definitions = GameData.LOCATIONS + GameData.EXPANDED_LOCATIONS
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
# per cassa resta gestita da manage_warehouse("sell")).
# Compatibilità mondo legacy (v1, senza lotti sede né magazzino): resta il
# comportamento storico del rimborso in cassa.
func remove_machine(location_id: String, slot := 0) -> bool:
	var loc := _location(location_id)
	if loc.is_empty() or not loc.has("machines") or not loc["machines"] is Array:
		return false
	if slot < 0 or slot >= int(loc["machines"].size()):
		return false
	if world_version != GameData.CURRENT_WORLD:
		var legacy_machines: Array = loc["machines"]
		legacy_machines.remove_at(slot)
		_sync_machine_alias(loc)
		_book_cash("resale", GameData.MACHINE_WAREHOUSE_RESALE)
		_log("Distributore rimosso da %s (+€%.2f)." % [loc["name"], GameData.MACHINE_WAREHOUSE_RESALE])
		changed.emit()
		return true
	var offer := hq_offer(hq_site_id)
	if offer.is_empty():
		_log("Serve una sede con posto in magazzino per riporre il distributore: acquistane una nella Sede.")
		changed.emit()
		return false
	if hq_machines >= int(offer["storage"]):
		_log("Magazzino pieno: vendi un distributore dal magazzino o libera un posto nella sede.")
		changed.emit()
		return false
	var machines: Array = loc["machines"]
	machines.remove_at(slot)
	_sync_machine_alias(loc)
	hq_machines += 1
	_log("Distributore rimosso da %s: torna in magazzino." % loc["name"])
	changed.emit()
	return true


# --- Concessioni: bando (pubblico) e accordo (privato) ----------------------

func rival_bid(loc_id: String) -> float:
	# Offerta del concorrente per il bando: deterministica per (giorno,
	# locazione), così chiudere e riaprire il bando non cambia il numero.
	var loc := _location(loc_id)
	if loc.is_empty():
		return 0.0
	var rng := RandomNumberGenerator.new()
	var h: int = absi(str(loc_id).hash())
	rng.seed = (day * 7919 + h) % 2147483647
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
			+ float(out["maintenance"]) + float(out["hq_cost"]) \
			+ float(out["market_survey"]) + float(out["other_expenses"]) + investments
	var site: Dictionary = GameData.HQ_SITES.get(hq_site_id, {})
	var residual := 0.0
	if not site.is_empty():
		residual = _round2(float(site["price"]) * GameData.HQ_RESALE_FRACTION) \
				+ hq_machines * GameData.MACHINE_WAREHOUSE_RESALE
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
		"hq_name": String(site.get("name", "")),
	})
	return out

# Riepilogo finanziario MOBILE degli ultimi FINANCE_WINDOW_DAYS giorni
# (giorno corrente incluso) per una locazione. Chiavi numeriche:
#   revenue     incassi delle vendite;
#   stock_cost  costo dei rifornimenti (giorno della transazione);
#   rent        canoni giornalieri (solo luoghi pubblici, giorno per giorno);
#   maintenance costo di riparazioni e multe igieniche (giorno della transazione);
#   net         revenue - stock_cost - rent - maintenance.
# Solo costi OPERATIVI: acquisto distributori, patti e rinnovi sono
# investimenti una tantum e restano fuori dal margine. Un id sconosciuto
# (o senza storico) restituisce zeri.
func location_finances(id: String) -> Dictionary:
	var out := {"revenue": 0.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0, "net": 0.0}
	if not finanze_storico.has(id):
		return out
	var min_day: int = day - FINANCE_WINDOW_DAYS + 1
	for r in finanze_storico[id]:
		if int(r["day"]) < min_day or int(r["day"]) > day:
			continue
		out["revenue"] = float(out["revenue"]) + float(r["revenue"])
		out["stock_cost"] = float(out["stock_cost"]) + float(r["stock_cost"])
		out["rent"] = float(out["rent"]) + float(r["rent"])
		out["maintenance"] = float(out["maintenance"]) + float(r["maintenance"])
	out["net"] = float(out["revenue"]) - float(out["stock_cost"]) - float(out["rent"]) - float(out["maintenance"])
	return out


# Giorni consecutivi, anche senza movimenti (compresi quelli prima dell'apertura).
# Il conto sede registra il mantenimento in maintenance, mentre il carburante
# resta in stock_cost insieme alle scorte.
func _finance_rows(first_day: int, last_day: int) -> Array:
	var rows: Array = []
	for date in range(first_day, last_day + 1):
		rows.append({"day": date, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0,
			"maintenance": 0.0, "hq_cost": 0.0, "net": 0.0})
	for id in finanze_storico:
		for record in finanze_storico[id]:
			var date := int(record["day"])
			if date < first_day or date > last_day:
				continue
			var row: Dictionary = rows[date - first_day]
			for key in FINANCE_COLUMNS:
				var column := "hq_cost" if id == HQ_FINANCE_ID and key == "maintenance" else String(key)
				row[column] += float(record[key])
	for row in rows:
		row["net"] = row["revenue"] - row["stock_cost"] - row["rent"] - row["maintenance"] - row["hq_cost"]
	return rows


func weekly_balance() -> Dictionary:
	var rows := _finance_rows(day - FINANCE_WINDOW_DAYS + 1, day)
	var out := {"days": rows, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0,
		"hq_cost": hq_cost_7d()}
	for row in rows:
		for key in FINANCE_COLUMNS:
			out[key] += row[key]
	out["fixed"] = out["rent"] + out["hq_cost"]
	out["variable"] = out["stock_cost"] + out["maintenance"]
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
	var rec := {"day": day, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0}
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


# --- Azioni del giocatore ---------------------------------------------------

func hq_offer(site_id: String) -> Dictionary:
	if world_version != GameData.CURRENT_WORLD:
		return {}
	var site: Dictionary = GameData.HQ_SITES.get(site_id, {})
	if site.is_empty():
		return {}
	var offer := site.duplicate()
	offer["owned"] = hq_site_id == site_id
	offer["can_buy"] = hq_site_id.is_empty() and cash >= float(site["price"])
	offer["resale"] = _round2(float(site["price"]) * GameData.HQ_RESALE_FRACTION)
	if offer["owned"]:
		offer["resale"] += hq_vehicles * GameData.VEHICLE_RESALE
		offer["resale"] += hq_machines * GameData.MACHINE_WAREHOUSE_RESALE
	# Trasferimento sede (issue #44): campi validi solo quando si possiede
	# un'ALTRA sede e il lotto richiesto esiste (non è posseduto). Il valore
	# di permuta è SOLO il lotto attuale (70% del prezzo): furgoni, personale,
	# tecnici e magazzino NON si vendono e restano al giocatore.
	#   trade_in      permuta del lotto attuale (0 senza sede / lotto posseduto);
	#   transfer_due  conguaglio = prezzo nuova − trade_in (negativo = rimborso
	#                 a favore del giocatore, che entra in cassa);
	#   excess        eccedenze verso la nuova sede: max(0, posseduti - limiti),
	#                 tutte a zero se la nuova sede è capiente;
	#   transfer_fits tutte le eccedenze a zero;
	#   can_transfer  possesso di una sede && lotto non posseduto && fits &&
	#                 cassa sufficiente (cash >= max(0, transfer_due)).
	var trade_in := 0.0
	var transfer_due := 0.0
	var excess := {"vehicles": 0, "staff": 0, "technicians": 0, "machines": 0}
	var transfer_fits := false
	var can_transfer := false
	if not hq_site_id.is_empty() and not bool(offer["owned"]):
		var current: Dictionary = GameData.HQ_SITES.get(hq_site_id, {})
		if not current.is_empty():
			trade_in = _round2(float(current["price"]) * GameData.HQ_RESALE_FRACTION)
			transfer_due = _round2(float(site["price"]) - trade_in)
			excess["vehicles"] = maxi(0, hq_vehicles - int(site["vehicles"]))
			excess["staff"] = maxi(0, hq_staff - int(site["staff"]))
			excess["technicians"] = maxi(0, hq_technicians - int(site["technicians"]))
			excess["machines"] = maxi(0, hq_machines - int(site["storage"]))
			transfer_fits = int(excess["vehicles"]) == 0 and int(excess["staff"]) == 0 \
					and int(excess["technicians"]) == 0 and int(excess["machines"]) == 0
			can_transfer = transfer_fits and cash >= maxf(0.0, transfer_due)
	offer["trade_in"] = trade_in
	offer["transfer_due"] = transfer_due
	offer["excess"] = excess
	offer["transfer_fits"] = transfer_fits
	offer["can_transfer"] = can_transfer
	return offer


func buy_hq(site_id: String) -> bool:
	var offer := hq_offer(site_id)
	if offer.is_empty() or not bool(offer["can_buy"]):
		return false
	hq_site_id = site_id
	_book_cash("invest_hq", -float(offer["price"]))
	_log("Sede acquistata: %s (-€%.2f)." % [offer["name"], offer["price"]])
	changed.emit()
	return true


func sell_hq(site_id: String) -> bool:
	if hq_site_id != site_id:
		return false
	var offer := hq_offer(site_id)
	if offer.is_empty():
		return false
	hq_site_id = ""
	hq_vehicles = 0
	hq_staff = 0
	hq_technicians = 0
	hq_machines = 0
	# Consuntivo consegne: senza sede non c'è giro, mai un riepilogo obsoleto.
	last_delivery_report = {}
	_book_cash("resale", float(offer["resale"]))
	_log("Sede venduta: %s (+€%.2f)." % [offer["name"], offer["resale"]])
	changed.emit()
	return true


# Trasferimento sede (issue #44): cambia lotto SENZA vendere flotta, personale,
# tecnici e magazzino. Validazione atomica: se il trasferimento non è possibile
# (nessuna sede, lotto sconosciuto o già posseduto, eccedenze verso una sede
# più piccola, cassa insufficiente per il conguaglio) lo stato NON viene
# toccato (neanche il log) e la funzione ritorna false. Se valido: la cassa
# riceve il conguaglio (prezzo nuova sede − permuta del lotto attuale, vedi
# hq_offer; negativo = rimborso a favore del giocatore), hq_site_id diventa il
# nuovo lotto e il vecchio torna libero; restano invariati hq_vehicles,
# hq_staff, hq_technicians, hq_machines, delivery_priorities,
# last_delivery_report, distributori installati e concessioni. Dal giorno
# successivo il giro automatico e RoutePlanner usano il nuovo depot
# (parametrizzato su hq_site_id). Ritorna true solo se il trasferimento è
# avvenuto (con "changed" emesso una volta).
func transfer_hq(site_id: String) -> bool:
	var offer := hq_offer(site_id)
	if offer.is_empty() or not bool(offer["can_transfer"]):
		return false
	var old_name := ""
	var old_site: Dictionary = GameData.HQ_SITES.get(hq_site_id, {})
	if not old_site.is_empty():
		old_name = String(old_site["name"])
	var trade_in := float(offer["trade_in"])
	var price := float(offer["price"])
	# Conguaglio: la permuta del lotto attuale entra in cassa e il prezzo del
	# nuovo lotto ne esce (arrotondamento a 2 decimali come la valuta).
	_accounting["resale"] += trade_in
	_accounting["invest_hq"] += price
	_update_cash(_round2(cash + trade_in - price))
	hq_site_id = site_id
	var due := float(offer["transfer_due"])
	if due >= 0.0:
		_log("Sede trasferita: %s → %s (conguaglio €%.2f)." % [old_name, offer["name"], due])
	else:
		_log("Sede trasferita: %s → %s (rimborso €%.2f)." % [old_name, offer["name"], -due])
	changed.emit()
	return true


func hq_cost_7d() -> float:
	return float(location_finances(HQ_FINANCE_ID)["maintenance"])


func hq_daily_cost() -> float:
	var offer := hq_offer(hq_site_id)
	return float(offer.get("upkeep", 0.0)) + hq_vehicles * GameData.VEHICLE_UPKEEP \
			+ hq_staff * GameData.STAFF_WAGE + hq_technicians * GameData.TECHNICIAN_WAGE


func manage_warehouse(action: String, preview := false) -> bool:
	var offer := hq_offer(hq_site_id)
	if offer.is_empty():
		return false
	match action:
		"buy":
			if cash < GameData.MACHINE_COST or hq_machines >= int(offer["storage"]):
				return false
			if not preview:
				hq_machines += 1
				_book_cash("invest_machine", -GameData.MACHINE_COST)
				_log("Distributore acquistato per il magazzino (-€%.2f)." % GameData.MACHINE_COST)
		"sell":
			if hq_machines <= 0:
				return false
			if not preview:
				hq_machines -= 1
				_book_cash("resale", GameData.MACHINE_WAREHOUSE_RESALE)
				_log("Distributore venduto dal magazzino (+€%.2f)." % GameData.MACHINE_WAREHOUSE_RESALE)
		_:
			return false
	if not preview:
		changed.emit()
	return true


# Posti liberi del magazzino della sede posseduta (helper di sola lettura
# per la UI, issue #21): 0 se non c'è sede (o il lotto non è noto),
# altrimenti capienza del lotto meno i distributori già in magazzino.
func warehouse_space() -> int:
	var offer := hq_offer(hq_site_id)
	if offer.is_empty():
		return 0
	return maxi(0, int(offer["storage"]) - hq_machines)


func manage_hq(action: String, preview := false) -> bool:
	var offer := hq_offer(hq_site_id)
	if offer.is_empty():
		return false
	var delta := 0.0
	var category := ""
	var text := ""
	match action:
		"buy_van":
			if hq_vehicles >= int(offer["vehicles"]) or cash < GameData.VEHICLE_PRICE:
				return false
			delta = -GameData.VEHICLE_PRICE
			category = "invest_vehicles"
			text = "Furgone acquistato"
			if not preview:
				hq_vehicles += 1
		"sell_van":
			if hq_vehicles <= 0:
				return false
			delta = GameData.VEHICLE_RESALE
			category = "resale"
			text = "Furgone venduto"
			if not preview:
				hq_vehicles -= 1
		"hire":
			# Issue #48: nessun operatore senza furgone. Le squadre sono
			# min(furgoni, operatori): serve un furgone libero, oltre ai posti
			# della sede e alla cassa.
			if hq_staff >= int(offer["staff"]) or hq_staff >= hq_vehicles \
					or cash < GameData.STAFF_HIRE_COST:
				return false
			delta = -GameData.STAFF_HIRE_COST
			category = "invest_staff"
			text = "Operatore assunto"
			if not preview:
				hq_staff += 1
		"dismiss":
			if hq_staff <= 0:
				return false
			text = "Operatore congedato"
			if not preview:
				hq_staff -= 1
		"hire_tech":
			if hq_technicians >= int(offer["technicians"]) or cash < GameData.TECHNICIAN_HIRE_COST:
				return false
			delta = -GameData.TECHNICIAN_HIRE_COST
			category = "invest_techs"
			text = "Tecnico assunto"
			if not preview:
				hq_technicians += 1
		"dismiss_tech":
			if hq_technicians <= 0:
				return false
			text = "Tecnico congedato"
			if not preview:
				hq_technicians -= 1
		_:
			return false
	if not preview:
		_book_cash(category, delta)
		_log("%s (%+.2f €)." % [text, delta])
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


# Piano aggregato: nessuna distanza o tappa stradale influenza le consegne.
# L'ordine di rifornimento segue la priorità di consegna (alta → normale →
# bassa), a parità di priorità le macchine più povere di scorte, a parità di
# scorte gli id alfabetici. Il cliente ipotetico del preventivo (candidate_id,
# macchina appena installata e vuota) conta come priorità "normal".
func delivery_capacity(on_day: int, candidate_id := "") -> Dictionary:
	var teams := maxi(0, mini(hq_vehicles, hq_staff) + int(event_modifiers(on_day)["delivery_team_delta"]))
	var max_stops := teams * GameData.VEHICLE_STOPS
	var max_units := teams * GameData.VEHICLE_CAPACITY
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
	var used := 0
	var cost := 0.0
	var needed := 0
	for customer in candidates:
		var demand := int(customer["need"])
		needed += demand
		var units := mini(demand, max_units - used) if stops.size() < max_stops else 0
		if units > 0:
			var id := String(customer["id"])
			var lines: Array
			if id == hypothetical_id:
				lines = [{"slot": 0, "product_id": "water", "units": units,
					"cost": stock_purchase_cost(GameData.product_by_id("water"), units, on_day)}]
			else:
				lines = _location_delivery_lines(id, units, on_day)
			stops.append({"id": customer["id"], "name": customer["name"], "units": units, "lines": lines})
			used += units
			for l in lines:
				cost += float(l["cost"])
		if units < demand:
			# Ragione del buco (v0.8.3): senza soste il giro ha saturato le
			# fermate, altrimenti ha finito il carico disponibile.
			var reason := MISS_REASON_STOPS if stops.size() >= max_stops else MISS_REASON_LOAD
			missed.append({"id": customer["id"], "name": customer["name"],
				"units": demand - units, "reason": reason})
	return {"teams": teams, "max_stops": max_stops, "max_units": max_units, "requested": candidates.size(),
		"needed": needed, "stops": stops, "missed": missed, "units": used, "cost": _round2(cost),
		"customers": candidates}


# Costo del carburante dei giri automatici negli ultimi 7 giorni (voce
# "scorte" del conto sede: non è mantenimento, ma è costo operativo).
func hq_delivery_cost_7d() -> float:
	return float(location_finances(HQ_FINANCE_ID)["stock_cost"])


# Installa un distributore sulla locazione SOLO dal magazzino della sede
# (issue #21): nessun addebito in cassa, serve hq_machines > 0. L'acquisto
# dei distributori pronti passa da manage_warehouse("buy") nella Sede.
# Compatibilità mondo legacy (v1, senza lotti sede né magazzino): resta
# l'acquisto storico in cassa a GameData.MACHINE_COST.
func buy_machine(location_id: String) -> bool:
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
	var from_warehouse := world_version == GameData.CURRENT_WORLD
	if from_warehouse:
		if hq_machines <= 0:
			_log("Nessun distributore in magazzino: acquistane uno nella Sede (Magazzino distributori).")
			changed.emit()
			return false
		hq_machines -= 1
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
	_log("Macchina riparata a %s (-€%.2f)." % [loc["name"], GameData.REPAIR_COST])
	changed.emit()


# Riparazione automatica dei tecnici (issue #25): ogni tecnico assunto
# ripara UNA macchina guasta al giorno (le prime in ordine di locazione e
# slot), al costo REPAIR_COST in cassa, con la stessa contabilità della
# riparazione manuale (manutenzione della locazione). Se i fondi non
# bastano per la riparazione in corso la catena si interrompe: la cassa non
# va mai in negativo (bancarotta). Nessun tecnico => nessun effetto.
func _auto_repair_technicians() -> void:
	if hq_technicians <= 0:
		return
	var remaining := hq_technicians
	for loc in locations:
		if remaining <= 0:
			return
		var machines: Array = loc["machines"] if loc.has("machines") else []
		for m in machines:
			if remaining <= 0:
				return
			if not bool(m["broken"]):
				continue
			if cash < GameData.REPAIR_COST:
				_log("Fondi insufficienti per la riparazione automatica del tecnico (€%.2f)." % GameData.REPAIR_COST)
				return
			_book_cash("maintenance", -GameData.REPAIR_COST)
			var rec := _finance_record(String(loc["id"]))
			rec["maintenance"] = float(rec["maintenance"]) + GameData.REPAIR_COST
			m["condition"] = 100.0
			m["broken"] = false
			_log("Tecnico: macchina riparata a %s (-€%.2f)." % [loc["name"], GameData.REPAIR_COST])
			remaining -= 1


# --- Simulazione del giorno ------------------------------------------------

# Costo totale delle consegne automatiche del giorno corrente (scorte +
# carburante), usato solo nel riepilogo del giorno.
var _day_delivery_cost := 0.0


# Rifornimento del mattino entro la capacità aggregata delle squadre.
# Applica solo scorte e costi; le vendite restano quelle di _simulate_machine.
# Costruisce inoltre last_delivery_report (v0.8.3): il consuntivo del giro
# (day, soste, clienti scoperti con ragione in italiano, costo reale). È
# esposto anche senza squadre purché ci sia una sede; si svuota nei giorni
# senza sede, così la UI non mostra mai un riepilogo obsoleto.
func _auto_deliver() -> void:
	_day_delivery_cost = 0.0
	if hq_site_id.is_empty() or world_version != GameData.CURRENT_WORLD:
		# Giorno senza sede: nessun giro, nessun consuntivo.
		last_delivery_report = {}
		return
	var plan := delivery_capacity(day)
	var customers: Array = plan["customers"]
	var total_cost := float(plan["cost"])
	var summary := {"day": day, "stops": [], "missed": [], "cost": 0.0}
	if int(plan["teams"]) <= 0:
		# Nessuna squadra operativa: nessuno serve nessuno, tutti i clienti
		# restano scoperti con le unità che avevano richiesto.
		for customer in customers:
			summary["missed"].append({"id": String(customer["id"]), "name": String(customer["name"]),
				"units": int(customer["need"]), "reason": MISS_REASON_NO_TEAM})
		last_delivery_report = summary
		if not summary["missed"].is_empty():
			_log("Consegne: nessuna squadra operativa in sede — nessun cliente servito.")
		return
	if total_cost > 0.0 and cash < total_cost:
		# I fondi bloccano tutto il piano: 0 consegne reali, tutti i clienti
		# scoperti con le unità richieste.
		for customer in customers:
			summary["missed"].append({"id": String(customer["id"]), "name": String(customer["name"]),
				"units": int(customer["need"]), "reason": MISS_REASON_CASH})
		last_delivery_report = summary
		_log("Consegne sospese: servono €%.2f per acquistare le scorte." % total_cost)
		return
	for delivery in plan["stops"]:
		var loc := _location(String(delivery["id"]))
		var units := int(delivery["units"])
		var delivered_cost := 0.0
		for line in delivery["lines"]:
			# Le unità della fermata vanno alle macchine giuste
			# (slot indicati dalle linee), non alla macchina unica.
			var m: Dictionary = machine_at(String(delivery["id"]), int(line["slot"]))
			if m.is_empty():
				continue
			m["stock"] = int(m["stock"]) + int(line["units"])
			delivered_cost += float(line["cost"])
		var rec := _finance_record(String(loc["id"]))
		rec["stock_cost"] = float(rec["stock_cost"]) + delivered_cost
		_log("Consegna automatica a %s: +%d unità (-€%.2f)." % [loc["name"], units, delivered_cost])
		summary["stops"].append({"id": String(delivery["id"]), "name": String(delivery["name"]), "units": units})
	for missed in plan["missed"]:
		summary["missed"].append({"id": String(missed["id"]), "name": String(missed["name"]),
			"units": int(missed["units"]), "reason": String(missed["reason"])})
	summary["cost"] = _round2(total_cost)
	last_delivery_report = summary
	if not plan["missed"].is_empty():
		_log("Consegne: %d distributori non coperti del tutto." % plan["missed"].size())
	if not summary["stops"].is_empty() or not summary["missed"].is_empty():
		_log("Riepilogo consegne giorno %d: %d soste · %d clienti scoperti · scorte €%.2f." \
				% [day, summary["stops"].size(), summary["missed"].size(), total_cost])
	_book_cash("stock_cost", -total_cost)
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
	if out_total > 0.0 and cash < out_total:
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
	_auto_repair_technicians()
	var fines := _apply_health_inspection()
	_prune_finanze()
	var hq_line := " · sede €%.2f" % hq_cost if hq_cost > 0.0 else ""
	if _day_delivery_cost > 0.0:
		hq_line += " · consegne €%.2f" % _day_delivery_cost
	if fines > 0.0:
		hq_line += " · multe €%.2f" % fines
	# Il consuntivo resta tra le ultime notizie anche con molte locazioni.
	if not surprise_news.is_empty():
		_log(surprise_news)
	_log("- Giorno %d: incassi €%.2f · canoni €%.2f%s · variazione %+.2f € · saldo €%.2f -" \
			% [day, revenue, canone_total, hq_line,
				revenue + surprise_cash - canone_total - hq_cost - _day_delivery_cost - fines, cash])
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
		if int(m["stock"]) == 0:
			sold_out = true
	# Reputazione/log una volta per locazione.
	if total_sales <= 0:
		reputation = clampf(reputation - GameData.REP_NOSALE_PENALTY, 0.0, 100.0)
		_log("%s: nessuna vendita — motivo." % loc["name"])
	elif sold_out:
		reputation = clampf(reputation + GameData.REP_SOLD_OUT_BONUS, 0.0, 100.0)
	return revenue


# Allocazione pura, condivisa da simulazione e previsione (slot -> unità).
func _location_sales(loc: Dictionary, on_day: int, include_surprises := false) -> Dictionary:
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
					mini(int(m["stock"]), GameData.MACHINE_DAILY_CAP))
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
				var cap_k: int = mini(int(machines[slots[k]]["stock"]), GameData.MACHINE_DAILY_CAP)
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
		# La città legacy sceglie fra le sole locazioni disponibili.
		var defs := GameData.EXPANDED_LOCATIONS if world_version == GameData.CURRENT_WORLD else GameData.LOCATIONS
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
func forecast_next_day() -> Dictionary:
	var next_day := day + 1
	var income := 0.0
	var rent := 0.0
	var operating := false
	var broken := 0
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
		var sales := _location_sales(loc, next_day)
		for slot in sales:
			income += float(sales[slot]) * maxf(float(machines[slot]["price"]), 0.01)
	var deliveries := 0.0
	if world_version == GameData.CURRENT_WORLD and not hq_site_id.is_empty() \
			and mini(hq_vehicles, hq_staff) > 0:
		deliveries = float(delivery_capacity(next_day)["cost"])
	var hq_cost := hq_daily_cost()
	var repair_count := mini(hq_technicians, broken)
	var repairs := repair_count * GameData.REPAIR_COST
	var fines := (broken - repair_count) * float(event_modifiers(next_day)["fine_per_broken"])
	return {
		"income": income, "hq_cost": hq_cost, "rent": rent,
		"deliveries": deliveries, "repairs": repairs, "fines": fines,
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
	if hq_machines > 0 and can_install:
		out.append(_decision("warehouse", "", "Installa un distributore dal magazzino.", 40))
	if not hq_site_id.is_empty() and mini(hq_staff, hq_vehicles) == 0:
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
	for loc in locations:
		if not bool(loc["unlocked"]) or bool(loc["concessione"]["scaduta"]):
			continue
		active += 1
		var machines: Array = loc["machines"] if loc.has("machines") else []
		if machines.is_empty():
			needed = minf(needed, (0.0 if hq_machines > 0 else GameData.MACHINE_COST) + _cheapest_restock())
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
