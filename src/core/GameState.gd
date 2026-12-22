extends Node

# ---------------------------------------------------------------------------
# GameState (autoload "Game"): contiene tutto lo stato della partita e la
# logica di economia. Emitted "changed" a ogni mutazione così la UI si aggiorna.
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
			"rent": float(loc["rent"]),
			"unlock_cost": float(loc["unlock"]),
			"unlocked": int(loc["unlock"]) == 0,
			"machine": null,
		})


# --- Accessori -------------------------------------------------------------

func _location(id: String) -> Dictionary:
	for loc in locations:
		if loc["id"] == id:
			return loc
	return {}


# --- Azioni del giocatore --------------------------------------------------

func unlock_location(id: String) -> void:
	var loc := _location(id)
	if loc.is_empty() or loc["unlocked"]:
		return
	var cost := float(loc["unlock_cost"])
	if cash < cost:
		_log("Fondi insufficienti per sbloccare %s (serve €%.2f)." % [loc["name"], cost])
		changed.emit()
		return
	cash -= cost
	loc["unlocked"] = true
	_log("Sbloccata locazione: %s (-€%.2f)." % [loc["name"], cost])
	changed.emit()


func buy_machine(location_id: String) -> void:
	var loc := _location(location_id)
	if loc.is_empty() or not loc["unlocked"] or loc["machine"] != null:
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
	var rent_total := 0.0
	for loc in locations:
		if not loc["unlocked"]:
			continue
		rent_total += float(loc["rent"])
		if loc["machine"] != null:
			revenue += _simulate_machine(loc)
	cash += revenue
	cash -= rent_total
	_log("— Giorno %d: incassi €%.2f · affitti €%.2f · saldo €%.2f —" % [day, revenue, rent_total, cash])
	changed.emit()


func _simulate_machine(loc: Dictionary) -> float:
	var m: Dictionary = loc["machine"]
	if m["broken"]:
		return 0.0
	var prod := GameData.product_by_id(m["product_id"])
	if prod.is_empty():
		return 0.0

	# Domanda: traffico x appeal x prezzo x reputazione x stato.
	var price: float = maxf(float(m["price"]), 0.01)
	var price_factor := clampf(pow(float(prod["price"]) / price, GameData.ELASTICITY), 0.2, 2.5)
	var rep_factor := 0.6 + reputation / 125.0
	var cond_factor := 0.3 + 0.7 * (float(m["condition"]) / 100.0)
	var interested := float(loc["traffic"]) * float(prod["appeal"]) * price_factor * rep_factor * cond_factor * GameData.CONVERSION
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
