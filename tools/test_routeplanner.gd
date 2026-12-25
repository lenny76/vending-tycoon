extends SceneTree

const RoutePlanner := preload("res://src/core/RoutePlanner.gd")
const Trial := preload("res://src/core/DeliveryTrial.gd")
const MapData := preload("res://src/map/MapData.gd")
const GameData := preload("res://src/core/GameData.gd")

var failed := 0


class FakeGame:
	extends Node
	var sites := {}
	var day := 1
	var locations: Array = []

	func _init(hq_id: String = "", locs: Array = []) -> void:
		if not hq_id.is_empty():
			sites[hq_id] = 1
		locations = locs

	func owned_hq_ids() -> Array:
		return sites.keys()

	func hq_offer(site_id: String) -> Dictionary:
		return {"level": sites.get(site_id, 0)}


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: ", message)
	else:
		failed += 1
		push_error(message)


func _loc(id: String, name: String, traffic: int, preferiti: Array, opts: Dictionary = {}) -> Dictionary:
	var product_id := String(opts.get("product_id", "coffee"))
	var machine = null
	if bool(opts.get("has_machine", true)):
		machine = {
			"product_id": product_id,
			"stock": int(opts.get("stock", 10)),
			"price": float(opts.get("price", 2.0)),
			"condition": 100.0,
			"broken": bool(opts.get("broken", false)),
		}
	var attiva := bool(opts.get("attiva", true))
	var scaduta := bool(opts.get("scaduta", false))
	return {
		"id": id,
		"name": name,
		"traffic": traffic,
		"ritmo": opts.get("ritmo", []),
		"preferiti": preferiti,
		"unlocked": bool(opts.get("unlocked", true)),
		"machine": machine,
		"concessione": {
			"attiva": attiva,
			"scaduta": scaduta,
			"canone": 10.0,
			"scade_al": 30,
			"rinnovi": 0,
		},
	}


func _base_game() -> FakeGame:
	# 3 clienti su district v2 noti, servibili.
	return _new_game("hq_centro", [
		_loc("station", "Stazione", 120, ["coffee", "snack"], {"stock": 8, "price": 2.0, "product_id": "coffee"}),
		_loc("park", "Parco", 60, ["water", "snack"], {"stock": 12, "price": 1.5, "product_id": "water"}),
		_loc("gym", "Palestra", 55, ["water", "energy"], {"stock": 5, "price": 2.5, "product_id": "energy"}),
	])


var _games: Array = []


func _new_game(hq_id: String, locs: Array) -> FakeGame:
	var g := FakeGame.new(hq_id, locs)
	_games.append(g)
	return g


func _run() -> void:
	var layout: Dictionary = MapData.generate_layout(12345, 2)

	# -- caso base v2 --
	var game := _base_game()
	var config := RoutePlanner.build_config(layout, game)
	_check(not config.has("error"), "config base senza errore: %s" % str(config.get("error", "")))
	_check(String(config.get("depot", "")) == "hq_centro", "depot == hq_centro")
	var client_ids: Array = []
	for c in config.get("clients", []):
		client_ids.append(String(c["id"]))
	client_ids.sort()
	_check(client_ids == ["gym", "park", "station"], "clients contengono gli id servibili")
	_check((config.get("roads", []) as Array).size() > 0, "roads non vuoto")
	_check(config.has("points") and typeof(config["points"]) == TYPE_DICTIONARY, "points presente per il disegno")
	_check((config["points"] as Dictionary).has("hq_centro"), "points contiene il depot")
	for id in ["station", "park", "gym"]:
		_check((config["points"] as Dictionary).has(id), "points contiene cliente %s" % id)

	# ogni client raggiungibile dal depot (via DeliveryTrial path / simulazione)
	var trial := Trial.new(config)
	_check(trial.depot == "hq_centro", "DeliveryTrial usa il depot corretto")
	for c in config.get("clients", []):
		var id := String(c["id"])
		var path := Trial._path(String(config["depot"]), String(c.get("node", id)), config["roads"])
		_check(int(path.get("minutes", 1000000)) < 1000000, "percorso dal depot a %s esiste (%s min)" % [id, str(path.get("minutes"))])
	trial.advance_to(trial.limit)
	var report: Dictionary = trial.report()
	var by_client: Dictionary = report.get("clients", {})
	for id in ["station", "park", "gym"]:
		var reason := String(by_client.get(id, {}).get("reason", ""))
		_check(reason != "Nessun collegamento stradale", "%s raggiungibile (nessun 'Nessun collegamento stradale')" % id)
	_check(int(report.get("travel_minutes", 0)) > 0, "il furgone viaggia (travel_minutes > 0)")

	# I clienti più a sud restano raggiungibili senza prolungare i ponti.
	var south := _new_game("hq_centro", [
		_loc("theater", "Teatro", 88, ["soda"], {}),
		_loc("spa", "Terme", 80, ["water"], {}),
	])
	var south_config := RoutePlanner.build_config(layout, south)
	var south_clients: Array = south_config.get("clients", [])
	_check(south_clients.size() == 2, "pianificazione: un cliente per ognuna delle fasce C e D")
	for client in south_clients:
		var id := String(client["node"])
		var path := Trial._path(String(south_config["depot"]), id, south_config["roads"])
		_check(int(path.get("minutes", 1000000)) < 1000000, "percorso dal deposito al nuovo lotto %s" % id)

	# -- determinismo --
	var config2 := RoutePlanner.build_config(layout, game)
	var trial2 := Trial.new(config2)
	trial2.advance_to(trial2.limit)
	_check(str(config) == str(config2), "stesso input => stesso config (determinismo)")
	_check(trial.report() == trial2.report(), "stesso input => stesso report (determinismo)")

	# -- senza sede --
	var no_hq := _new_game("", game.locations)
	var err_no_hq := RoutePlanner.build_config(layout, no_hq)
	_check(err_no_hq.has("error") and String(err_no_hq["error"]).length() > 0, "senza sede => errore chiaro")

	# -- senza clienti servibili --
	var no_clients := _new_game("hq_centro", [])
	var err_no_clients := RoutePlanner.build_config(layout, no_clients)
	_check(err_no_clients.has("error"), "senza clienti servibili => errore")

	# -- location escluse: senza macchina, rotta, scaduta, bloccata --
	var mixed := _new_game("hq_centro", [
		_loc("station", "Stazione", 120, ["coffee"], {"stock": 8, "price": 2.0, "product_id": "coffee"}),
		_loc("park", "Parco", 60, ["water"], {"has_machine": false}), # no macchina
		_loc("gym", "Palestra", 55, ["energy"], {"broken": true}), # rotta
		_loc("school", "Scuola", 100, ["snack"], {"unlocked": false}), # non sbloccata
		_loc("office", "Ufficio", 85, ["coffee"], {"scaduta": true, "attiva": false}), # scaduta
	])
	var config_mixed := RoutePlanner.build_config(layout, mixed)
	_check(not config_mixed.has("error"), "config mixed senza errore")
	var mixed_ids: Array = []
	for c in config_mixed.get("clients", []):
		mixed_ids.append(String(c["id"]))
	_check(mixed_ids == ["station"], "solo location servibile inclusa (station)")

	# -- vehicle_capacity --
	_check(RoutePlanner.vehicle_capacity("hq_centro") == GameData.VEHICLE_CAPACITY, "vehicle_capacity hq_centro = 1*VEHICLE_CAPACITY")
	game.sites["hq_quartiere"] = 3
	_check(RoutePlanner.vehicle_capacity("hq_quartiere", game) == 3 * GameData.VEHICLE_CAPACITY,
		"vehicle_capacity usa il livello posseduto")
	_check(RoutePlanner.vehicle_capacity("hq_periferia", game) == GameData.VEHICLE_CAPACITY,
		"un lotto libero mostra capacità livello 1")
	_check(RoutePlanner.build_config(layout, game).has("error"), "multi-sede: scelta obbligatoria")
	var selected := RoutePlanner.build_config(layout, game, {"site_id": "hq_quartiere"})
	_check(selected.get("depot") == "hq_quartiere" and selected.get("load") == 3 * GameData.VEHICLE_CAPACITY,
		"multi-sede: lotto scelto e capacità di livello applicati")
	_check(RoutePlanner.build_config(layout, game, {"site_id": "hq_est"}).has("error"),
		"non si può scegliere un lotto libero")
	game.sites.erase("hq_quartiere")
	_check(RoutePlanner.vehicle_capacity("sconosciuta") == 0, "vehicle_capacity sconosciuta = 0")

	# -- load da opzioni / default da sede --
	var config_load := RoutePlanner.build_config(layout, game, {"load": 99, "priority": "gym", "start": 480, "end": 600})
	_check(int(config_load.get("load", 0)) == 99, "load esplicito rispettato")
	_check(String(config_load.get("priority", "")) == "gym", "priority passata")
	_check(int(config_load.get("start", 0)) == 480 and int(config_load.get("end", 0)) == 600, "start/end passati")
	var config_default_load := RoutePlanner.build_config(layout, game)
	_check(int(config_default_load.get("load", 0)) == GameData.VEHICLE_CAPACITY, "load default = capacita' veicoli sede")
	# Issue #38: la prova strada usa la capienza reale del distributore (80), non
	# il default demo 40: con stock 0 il furgone consegna fino a MACHINE_CAPACITY.
	_check(int(config_default_load.get("max_stock", 0)) == GameData.MACHINE_CAPACITY,
			"max_stock del config = MACHINE_CAPACITY (issue #38)")
	var cap_trial := Trial.new({
		"start": 480, "end": 600, "depot": "A", "load": GameData.VEHICLE_CAPACITY,
		"max_stock": int(config_default_load.get("max_stock", 0)),
		"roads": [["A", "B", 5, 2.0]],
		"clients": [{"id": "B", "node": "B", "stock": 0, "price": 1.0, "demand": 5}],
	})
	cap_trial.advance_to(cap_trial.limit)
	_check(int(cap_trial.delivered.get("B", -1)) == GameData.MACHINE_CAPACITY,
			"prova strada: da stock 0 consegna MACHINE_CAPACITY unita' (issue #38)")

	# Issue #35: la stima autonoma della prova strada applica il moltiplicatore
	# di prestigio (50 neutro, 100 = +12%).
	var loc_p: Dictionary = _loc("station", "Stazione", 200, ["coffee"], {"stock": 8, "price": 2.0, "product_id": "coffee"})
	loc_p["prestige"] = 50.0
	var demand_neutral := RoutePlanner._estimate_demand(loc_p, "coffee", 2.0)
	loc_p["prestige"] = 100.0
	var demand_high := RoutePlanner._estimate_demand(loc_p, "coffee", 2.0)
	_check(demand_high > demand_neutral,
			"prestigio alto aumenta la domanda stimata nella prova strada (issue #35): %d → %d" % [demand_neutral, demand_high])

	# -- mappa v1 legacy funziona anche --
	var layout_v1: Dictionary = MapData.generate_layout(0, 1)
	# v1 non ha hq_sites: deve dare errore sede non presente (corretto)
	var v1_err := RoutePlanner.build_config(layout_v1, game)
	_check(v1_err.has("error"), "layout v1 senza hq_sites => errore sede non presente")

	print("")
	print("Fallimenti: %d" % failed)
	for g in _games:
		g.free()
	_games.clear()
	quit(1 if failed > 0 else 0)
