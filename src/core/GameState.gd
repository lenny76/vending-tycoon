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
# ---------------------------------------------------------------------------

signal changed
signal save_failed(error: Error)

const MAX_LOG_LINES := 60

var cash := 600.0
var day := 1
var reputation := 50.0

var locations: Array = []
var log_lines: Array[String] = []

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
func start_new_game() -> Error:
	var previous_cash := cash
	var previous_day := day
	var previous_reputation := reputation
	var previous_locations := locations.duplicate()
	var previous_log := log_lines.duplicate()
	_reset_state()
	var err := SaveSystem.write_snapshot(_build_snapshot())
	if err != OK:
		cash = previous_cash
		day = previous_day
		reputation = previous_reputation
		locations = previous_locations
		log_lines.assign(previous_log)
		save_failed.emit(err)
		return err
	_session_active = true
	_autosave_suspended = true
	changed.emit()  # la UI si aggiorna allo stato nuovo, senza raddoppiare il salvataggio
	_autosave_suspended = false
	return OK


# Riprende la partita salvata: valida prima di cambiare stato; solo se la
# validazione passa applica lo snapshot ed emette "changed". In caso di
# errore lo stato corrente non viene toccato.
func load_saved_game() -> Error:
	var result: Dictionary = SaveSystem.load_snapshot()
	var err: Error = result["error"]
	if err != OK:
		return err
	var snapshot: Dictionary = result["snapshot"]
	day = int(snapshot["day"])
	cash = float(snapshot["cash"])
	reputation = clampf(float(snapshot["reputation"]), 0.0, 100.0)
	_apply_snapshot(snapshot)
	_session_active = true
	_autosave_suspended = true
	changed.emit()
	_autosave_suspended = false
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


func _reset_state() -> void:
	cash = 600.0
	day = 1
	reputation = 50.0
	log_lines.clear()
	_init_locations()


# Snapshot dello stato mutabile: le definizioni statiche (GameData) NON
# vengono serializzate, vengono ricostruite in _apply_snapshot.
func _build_snapshot() -> Dictionary:
	var locs: Array = []
	for loc in locations:
		var machine = null
		if loc["machine"] != null:
			var m: Dictionary = loc["machine"]
			machine = {
				"product_id": String(m["product_id"]),
				"stock": int(m["stock"]),
				"price": float(m["price"]),
				"condition": float(m["condition"]),
				"broken": bool(m["broken"]),
			}
		var c: Dictionary = loc["concessione"]
		locs.append({
			"id": String(loc["id"]),
			"unlocked": bool(loc["unlocked"]),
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
		"reputation": reputation,
		"locations": locs,
		"log_lines": log_lines.duplicate(),
	}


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
		var c: Dictionary = loc["concessione"]
		var ec: Dictionary = entry["concessione"]
		c["attiva"] = bool(ec["attiva"])
		c["scaduta"] = bool(ec["scaduta"])
		c["canone"] = float(ec["canone"])
		c["scade_al"] = int(ec["scade_al"])
		c["rinnovi"] = int(ec["rinnovi"])
		if entry["machine"] != null:
			var em: Dictionary = entry["machine"]
			loc["machine"] = {
				"product_id": String(em["product_id"]),
				"stock": int(em["stock"]),
				"price": float(em["price"]),
				"condition": float(em["condition"]),
				"broken": bool(em["broken"]),
			}
	log_lines.clear()
	for line in snapshot["log_lines"]:
		log_lines.append(String(line))
	while log_lines.size() > MAX_LOG_LINES:
		log_lines.pop_front()


func _init_locations() -> void:
	locations.clear()
	for loc in GameData.LOCATIONS:
		locations.append({
			"id": loc["id"],
			"name": loc["name"],
			"traffic": int(loc["traffic"]),
			"tipo": String(loc["tipo"]),
			"canone_base": float(loc.get("canone", 0.0)),
			"patto": float(loc.get("patto", 0.0)),
			"rep_min": int(loc.get("rep_min", 0)),
			"preferiti": loc["preferiti"],
			"durata": int(loc["durata"]),
			"unlocked": false,
			"machine": null,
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
	if reputation < float(loc["rep_min"]):
		_log("Bando di %s: requisiti non soddisfatti (reputazione %d < %d)." \
				% [loc["name"], int(reputation), int(loc["rep_min"])])
		changed.emit()
		return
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
	cash -= offer
	_activate_concession(loc, int(loc["durata"]))
	var c: Dictionary = loc["concessione"]
	c["canone"] = offer
	_log("🏛 Bando vinto: %s — canone €%.2f/giorno per %d giorni." \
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
	cash -= patto
	_activate_concession(loc, int(loc["durata"]))
	_log("🤝 Accordo firmato: %s — patto una tantum €%.2f, contratto %d giorni." \
			% [loc["name"], patto, int(loc["durata"])])
	changed.emit()


func _activate_concession(loc: Dictionary, durata: int) -> void:
	loc["unlocked"] = true
	var c: Dictionary = loc["concessione"]
	c["attiva"] = true
	c["scaduta"] = false
	c["scade_al"] = day + durata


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
	cash -= fee
	var c: Dictionary = loc["concessione"]
	c["scaduta"] = false
	c["scade_al"] = day + int(loc["durata"])
	c["rinnovi"] = int(c["rinnovi"]) + 1
	_log("🔄 Concessione rinnovata: %s (-€%.2f) — valida fino al giorno %d." \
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
	loc["machine"] = null
	var c: Dictionary = loc["concessione"]
	c["attiva"] = false
	c["scaduta"] = false
	c["canone"] = 0.0
	c["scade_al"] = 0


# --- Azioni del giocatore ---------------------------------------------------

func buy_machine(location_id: String) -> void:
	var loc := _location(location_id)
	if loc.is_empty() or not loc["unlocked"] or loc["machine"] != null:
		return
	if bool(loc["concessione"]["scaduta"]):
		_log("Concessione sospesa a %s: rinnova prima di piazzare un distributore." % loc["name"])
		changed.emit()
		return
	if cash < GameData.MACHINE_COST:
		_log("Fondi insufficienti per il distributore (€%.2f)." % GameData.MACHINE_COST)
		changed.emit()
		return
	cash -= GameData.MACHINE_COST
	loc["machine"] = {
		"product_id": "water",
		"stock": 0,
		"price": 1.00,
		"condition": 100.0,
		"broken": false,
	}
	_log("Nuovo distributore a %s (-€%.2f). Riforniscilo!" % [loc["name"], GameData.MACHINE_COST])
	changed.emit()


func set_product(location_id: String, product_id: String) -> void:
	var loc := _location(location_id)
	if loc.is_empty() or loc["machine"] == null:
		return
	var prod := GameData.product_by_id(product_id)
	if prod.is_empty():
		return
	loc["machine"]["product_id"] = product_id
	loc["machine"]["price"] = float(prod["price"])
	loc["machine"]["stock"] = 0
	_log("Prodotto impostato: %s. Ricorda di rifornire." % prod["name"])
	changed.emit()


func set_price(location_id: String, price: float) -> void:
	var loc := _location(location_id)
	if loc.is_empty() or loc["machine"] == null:
		return
	loc["machine"]["price"] = price
	# Nota: non emettiamo "changed" qui per non far rebuildare la UI ad ogni tick
	# dello slider; il valore è comunque persistito nella macchina.


func restock(location_id: String) -> void:
	var loc := _location(location_id)
	if loc.is_empty() or loc["machine"] == null:
		return
	var m: Dictionary = loc["machine"]
	if m["broken"]:
		_log("La macchina di %s è rotta: ripara prima di rifornire." % loc["name"])
		changed.emit()
		return
	var prod := GameData.product_by_id(m["product_id"])
	var missing := GameData.MACHINE_CAPACITY - int(m["stock"])
	if missing <= 0:
		changed.emit()
		return
	var cost := float(missing) * float(prod["cost"])
	if cash < cost:
		_log("Fondi insufficienti per rifornire (serve €%.2f)." % cost)
		changed.emit()
		return
	cash -= cost
	m["stock"] = GameData.MACHINE_CAPACITY
	_log("Rifornito %s: %d unità (-€%.2f)." % [loc["name"], missing, cost])
	changed.emit()


func repair(location_id: String) -> void:
	var loc := _location(location_id)
	if loc.is_empty() or loc["machine"] == null:
		return
	var m: Dictionary = loc["machine"]
	if cash < GameData.REPAIR_COST:
		_log("Fondi insufficienti per la riparazione (€%.2f)." % GameData.REPAIR_COST)
		changed.emit()
		return
	cash -= GameData.REPAIR_COST
	m["condition"] = 100.0
	m["broken"] = false
	_log("Macchina riparata a %s (-€%.2f)." % [loc["name"], GameData.REPAIR_COST])
	changed.emit()


# --- Simulazione del giorno ------------------------------------------------

func advance_day() -> void:
	day += 1
	var revenue := 0.0
	var canone_total := 0.0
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
				_log("❌ Concessione perso: %s. Il distributore è stato rimosso." % loc["name"])
				reputation = clampf(reputation - 2.0, 0.0, 100.0)
			elif day == scade_al + GameData.GRACE_DAYS:
				_log("⚠ Ultimo giorno per rinnovare la concessione di %s!" % loc["name"])
			continue
		if day > scade_al:
			# Difensivo: scadenza già superata senza sospensione (stato
			# forzato o salvataggio datato): sospendi subito, senza
			# recuperare incassi o canoni dei giorni precedenti.
			c["scaduta"] = true
			if loc["machine"] != null:
				_log("%s: nessuna vendita — concessione sospesa." % loc["name"])
			_log("⚠ Concessione scaduta: %s. Rinnova entro il giorno %d." \
					% [loc["name"], scade_al + GameData.GRACE_DAYS])
			continue
		if scade_al - day == 3:
			_log("⚠ La concessione di %s scade tra 3 giorni." % loc["name"])
		# Il giorno esatto della scadenza è ancora produttivo: incassi e
		# canone valgono anche per oggi; la sospensione parte da domani.
		if String(loc["tipo"]) == "pubblico":
			canone_total += float(c["canone"])
		if loc["machine"] != null:
			revenue += _simulate_machine(loc)
		if day == scade_al:
			c["scaduta"] = true
			_log("⚠ Concessione scaduta: %s. Rinnova entro il giorno %d." \
					% [loc["name"], scade_al + GameData.GRACE_DAYS])
	cash += revenue
	cash -= canone_total
	_log("— Giorno %d: incassi €%.2f · canoni €%.2f · variazione %+.2f € · saldo €%.2f —" \
			% [day, revenue, canone_total, revenue - canone_total, cash])
	changed.emit()


func _simulate_machine(loc: Dictionary) -> float:
	var m: Dictionary = loc["machine"]
	if m["broken"]:
		_log("%s: nessuna vendita — distributore guasto." % loc["name"])
		return 0.0
	var prod := GameData.product_by_id(m["product_id"])
	if prod.is_empty():
		return 0.0

	# Domanda: traffico x appeal x prezzo x reputazione x stato x preferenze.
	var price: float = maxf(float(m["price"]), 0.01)
	var price_factor := clampf(pow(float(prod["price"]) / price, GameData.ELASTICITY), 0.2, 2.5)
	var rep_factor := 0.6 + reputation / 125.0
	var cond_factor := 0.3 + 0.7 * (float(m["condition"]) / 100.0)
	var pref: Array = loc["preferiti"]
	var pref_mult := GameData.PREFERRED_BONUS if pref.has(String(m["product_id"])) else 1.0
	var interested := float(loc["traffic"]) * float(prod["appeal"]) * price_factor \
			* rep_factor * cond_factor * GameData.CONVERSION * pref_mult
	var sales := clampi(roundi(interested), 0, int(m["stock"]))

	if sales <= 0:
		var reason := "scorte esaurite" if int(m["stock"]) == 0 else "domanda insufficiente"
		_log("%s: nessuna vendita — %s." % [loc["name"], reason])
		reputation = clampf(reputation - 0.5, 0.0, 100.0)
		return 0.0

	var revenue := float(sales) * price
	m["stock"] = int(m["stock"]) - sales
	m["condition"] = clampf(float(m["condition"]) - GameData.WEAR_PER_DAY - float(sales) * GameData.WEAR_PER_SALE, 0.0, 100.0)

	# Rischio guasto quando la macchina è molto consumata.
	if float(m["condition"]) < 25.0 and randf() < 0.15:
		m["broken"] = true
		_log("⚠ La macchina di %s si è rotta! Ripara al più presto." % loc["name"])

	# Andare a sold out segnala domanda alta: reputazione in lieve crescita.
	if int(m["stock"]) == 0:
		reputation = clampf(reputation + 0.3, 0.0, 100.0)

	return revenue


# --- Utilità ---------------------------------------------------------------

func _log(text: String) -> void:
	log_lines.append(text)
	if log_lines.size() > MAX_LOG_LINES:
		log_lines.pop_front()
