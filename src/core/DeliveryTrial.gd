extends RefCounted

# Banco di prova deterministico, indipendente dalla partita e dai frame.
# I minuti sono assoluti: alle 08:00 il deposito è già carico.
const START := 8 * 60
const END := 10 * 60
const UNLOAD := 8
# Default dello scenario demo autonomo. Chi costruisce il config dalla partita
# (RoutePlanner, issue #38) passa "max_stock" = GameData.MACHINE_CAPACITY e
# "load" = capienza veicoli, così la prova strada usa gli stessi limiti del gioco.
const MAX_STOCK := 40
const LOAD := 60
const UNIT_COST := 0.50
const COST_PER_KM := 0.40
const DEFAULT_KM_PER_MINUTE := 0.45
const UNREACHABLE := 1_000_000
const DEPOT := "garage"
const SITES := ["station", "gym", "office"]
const NAMES := {"garage": "Sede", "station": "Stazione", "gym": "Palestra", "office": "Uffici"}
const PRICE := {"station": 2.0, "gym": 1.5, "office": 2.2}
const POINTS := {
	"garage": Vector2(0.13, 0.57), "west": Vector2(0.36, 0.57),
	"east": Vector2(0.67, 0.57), "station": Vector2(0.87, 0.31),
	"gym": Vector2(0.31, 0.83), "office": Vector2(0.79, 0.81),
	"north_w": Vector2(0.36, 0.32), "north_e": Vector2(0.67, 0.32),
}
# Incroci e tempi stradali (minuti), con due attraversamenti del fiume.
const ROADS := [
	["garage", "west", 6], ["west", "east", 7], ["east", "station", 9],
	["west", "gym", 13], ["east", "office", 12], ["west", "north_w", 7],
	["north_w", "north_e", 16], ["north_e", "station", 5],
]

var minute := START
var cargo := LOAD
var priority := ""
var stock := {"station": 8, "gym": 12, "office": 15}
var sold := {"station": 0, "gym": 0, "office": 0}
var lost := {"station": 0, "gym": 0, "office": 0}
var delivered: Dictionary = {}
var reasons: Dictionary = {}
var events: Array[String] = []
var revenue := 0.0
var travel_cost := 0.0
var distance_km := 0.0
var travel_minutes := 0
var supply_cost := 0.0
var return_at := START
var stops: Array[Dictionary] = []
var clients: Dictionary = {}
var roads: Array = ROADS
var depot := DEPOT
var limit := END
var capacity := LOAD
var max_stock := MAX_STOCK
var start := START

var current := DEPOT
var destination := ""
var route: Array = []
var driving_since := START
var arrive_at := START
var unload_until := START
var state := "ready"


func _init(config: Dictionary = {}) -> void:
	start = int(config.get("start", START))
	limit = int(config.get("end", END))
	minute = start
	return_at = start
	capacity = int(config.get("load", LOAD))
	cargo = capacity
	max_stock = int(config.get("max_stock", MAX_STOCK))
	depot = String(config.get("depot", DEPOT))
	current = depot
	roads = config.get("roads", ROADS.duplicate(true))
	var customer_data: Array = config.get("clients", [])
	if not config.has("clients"):
		for id in SITES:
			customer_data.append({
				"id": id, "node": id, "name": NAMES[id], "stock": stock[id],
				"price": PRICE[id], "demand": 6 if id == "station" else (5 if id == "gym" else 4),
				"peak": {"from": 510, "to": 540, "demand": 14} if id == "station" else {},
			})
	stock.clear()
	sold.clear()
	lost.clear()
	for customer in customer_data:
		var id := String(customer["id"])
		clients[id] = customer.duplicate(true)
		stock[id] = int(customer["stock"])
		sold[id] = 0
		lost[id] = 0
	set_priority(String(config.get("priority", "")))


func set_priority(id: String) -> void:
	if (id.is_empty() or clients.has(id) and not delivered.has(id)) and state not in ["returning", "done"]:
		priority = id


func advance_to(target: int) -> void:
	target = clampi(target, minute, limit)
	while minute < target:
		if state == "ready":
			_dispatch()
		minute += 1
		if state in ["driving", "returning"]:
			travel_minutes += 1
			if minute == arrive_at:
				current = String(route.back()[1]) if not route.is_empty() else current
				if state == "returning":
					state = "done"
					return_at = minute
					_note("Furgone rientrato in sede.")
				else:
					state = "unloading"
					unload_until = minute + UNLOAD
		if state == "unloading" and minute == unload_until:
			_deliver()
			state = "ready"
		# Scorte in arrivo al minuto del picco sono già disponibili.
		if minute % 15 == 0:
			_sell()
		if state == "ready":
			_dispatch()


func _dispatch() -> void:
	var best := ""
	var best_time := UNREACHABLE
	var best_value := -1.0
	var best_path: Dictionary = {}
	var order := clients.keys()
	order.sort()
	if not priority.is_empty():
		order.erase(priority)
		order.push_front(priority)
	for id in order:
		if delivered.has(id):
			continue
		if cargo == 0:
			reasons[id] = "Carico esaurito"
			continue
		var node := String(clients[id]["node"])
		var path := _path(current, node, roads)
		var back := _path(node, depot, roads)
		var time := int(path["minutes"])
		var completion := minute + time + UNLOAD
		if completion + int(back["minutes"]) > limit:
			continue
		var saved_sales := _sales_saved(id, completion)
		if saved_sales <= 0 and id != priority:
			continue
		var value := saved_sales * float(clients[id]["price"]) / float(time + UNLOAD)
		if id == priority or value > best_value or (is_equal_approx(value, best_value) and time < best_time):
			best = id
			best_time = time
			best_value = value
			best_path = path
			if id == priority:
				break
	if not best.is_empty():
		_start_trip(best, best_path, "driving")
		_note("Partenza verso %s." % _name(best))
		return
	for id in order:
		if not delivered.has(id) and not reasons.has(id):
			var node := String(clients[id]["node"])
			var out := int(_path(current, node, roads)["minutes"])
			var back := int(_path(node, depot, roads)["minutes"])
			if out == UNREACHABLE or back == UNREACHABLE:
				reasons[id] = "Nessun collegamento stradale"
			elif minute + out + UNLOAD + back > limit:
				reasons[id] = "Non c’è tempo per fermata e rientro"
			else:
				reasons[id] = "Consegna non utile per le vendite rimanenti"
	if current == depot:
		state = "done"
		return_at = minute
	else:
		_start_trip(depot, _path(current, depot, roads), "returning")
		_note("Rientro in sede.")


func _start_trip(id: String, path: Dictionary, mode: String) -> void:
	destination = id
	route = path["legs"]
	state = mode
	driving_since = minute
	arrive_at = minute + int(path["minutes"])
	distance_km += float(path["km"])
	travel_cost = distance_km * COST_PER_KM
	if mode == "driving" and route.is_empty():
		state = "unloading"
		unload_until = minute + UNLOAD


func _deliver() -> void:
	var id := destination
	var missing := maxi(0, max_stock - int(stock[id]))
	var units := mini(cargo, missing)
	cargo -= units
	stock[id] += units
	supply_cost += units * UNIT_COST
	delivered[id] = units
	stops.append({"id": id, "name": _name(id), "depart": driving_since, "arrival": arrive_at,
		"delivered_at": minute, "units": units, "route": route.duplicate(true)})
	if units < missing:
		reasons[id] = "Consegna parziale: carico esaurito"
	_note("%s: consegnate %d unità." % [_name(id), units])


func _sell() -> void:
	for id in clients:
		var demand := _demand(id, minute)
		var sales := mini(int(stock[id]), demand)
		stock[id] -= sales
		sold[id] += sales
		lost[id] += demand - sales
		revenue += sales * float(clients[id]["price"])


func _name(id: String) -> String:
	return String(clients[id].get("name", id))


func _demand(id: String, at: int) -> int:
	var customer: Dictionary = clients[id]
	var peak: Dictionary = customer.get("peak", {})
	if not peak.is_empty() and at >= int(peak["from"]) and at <= int(peak["to"]):
		return int(peak["demand"])
	return int(customer["demand"])


# Beneficio del prossimo scarico rispetto a non passare: conta solo la
# domanda ancora recuperabile. Non accredita vendite perse prima dell'arrivo.
func _sales_saved(id: String, completion: int) -> int:
	var available := int(stock[id])
	var demand_after := 0
	for at in range(minute + (15 - minute % 15), limit + 1, 15):
		if at < completion:
			available = maxi(0, available - _demand(id, at))
		else:
			demand_after += _demand(id, at)
	return mini(mini(cargo, maxi(0, max_stock - available)), maxi(0, demand_after - available))


func report() -> Dictionary:
	var by_client := {}
	for id in clients:
		by_client[id] = {"name": _name(id), "sold": sold[id], "lost": lost[id], "stock": stock[id],
			"delivered": delivered.get(id, 0), "reason": reasons.get(id, "")}
	return {
		"depot": depot, "start": start, "end": limit, "cargo_left": cargo,
		"return_at": return_at if state == "done" else null,
		"return_slack_minutes": limit - return_at if state == "done" else null,
		"travel_minutes": travel_minutes, "distance_km": snappedf(distance_km, 0.01),
		"revenue": snappedf(revenue, 0.01), "supply_cost": snappedf(supply_cost, 0.01),
		"travel_cost": snappedf(travel_cost, 0.01),
		"net": snappedf(revenue - supply_cost - travel_cost, 0.01),
		"clients": by_client, "stops": stops.duplicate(true), "events": events.duplicate(),
	}


func _note(text: String) -> void:
	events.append("%s · %s" % [clock(minute), text])


static func clock(at: int) -> String:
	@warning_ignore("integer_division")
	return "%02d:%02d" % [at / 60, at % 60]


# Grafo piccolo: costo e geometria provengono dallo stesso itinerario.
static func shortest_path(from: String, to: String) -> Dictionary:
	return _path(from, to, ROADS)


static func _path(from: String, to: String, network: Array) -> Dictionary:
	var nodes := {from: true, to: true}
	for road in network:
		nodes[road[0]] = true
		nodes[road[1]] = true
	var pending := nodes.keys()
	var costs := {from: 0}
	var parents := {}
	while not pending.is_empty():
		var next := ""
		var cost := UNREACHABLE
		for node in pending:
			var candidate := int(costs.get(node, 10000))
			if candidate < cost:
				next = node
				cost = candidate
		if next.is_empty() or next == to:
			break
		pending.erase(next)
		for road in network:
			var other: String = road[1] if road[0] == next else (road[0] if road[1] == next else "")
			if other.is_empty() or other not in pending or cost + int(road[2]) >= int(costs.get(other, UNREACHABLE)):
				continue
			costs[other] = cost + int(road[2])
			var km := float(road[3]) if road.size() > 3 else int(road[2]) * DEFAULT_KM_PER_MINUTE
			parents[other] = [next, int(road[2]), km]
	var legs := []
	var node := to
	var distance := 0.0
	while parents.has(node):
		var parent: Array = parents[node]
		legs.push_front([parent[0], node, parent[1]])
		distance += float(parent[2])
		node = parent[0]
	return {"minutes": int(costs.get(to, UNREACHABLE)), "legs": legs, "km": distance}


func truck_position(fraction: float) -> Vector2:
	if state not in ["driving", "returning"]:
		return POINTS[current]
	var elapsed := float(minute - driving_since) + clampf(fraction, 0.0, 1.0)
	for leg in route:
		var duration := float(leg[2])
		if elapsed <= duration:
			return (POINTS[leg[0]] as Vector2).lerp(POINTS[leg[1]], elapsed / duration)
		elapsed -= duration
	return POINTS[destination]
