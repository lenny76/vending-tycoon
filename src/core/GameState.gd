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
# ---------------------------------------------------------------------------

signal changed

var cash := 600.0
var day := 1
var reputation := 50.0

var locations: Array = []
var log_lines: Array[String] = []


func _ready() -> void:
	_init_locations()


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
	_log("— Giorno %d: incassi €%.2f · canoni €%.2f · saldo €%.2f —" \
			% [day, revenue, canone_total, cash])
	changed.emit()


func _simulate_machine(loc: Dictionary) -> float:
	var m: Dictionary = loc["machine"]
	if m["broken"]:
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
		# Macchina vuota o rotta: la reputazione scende leggermente.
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
	if log_lines.size() > 60:
		log_lines.pop_front()