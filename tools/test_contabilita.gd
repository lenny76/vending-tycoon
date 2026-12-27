extends SceneTree

const GameStateScript := preload("res://src/core/GameState.gd")
var _failures := 0
var _games: Array[Node] = []
var _save_path := ""


func _init() -> void:
	print("=== Test contabilità, bancarotta e previsione ===")
	_save_path = "user://vt_test_contabilita_%d.json" % Time.get_ticks_usec()
	SaveSystem.save_path = _save_path
	_test_mondi()
	_test_partita()
	_test_persistenza()
	_test_previsione()
	for game in _games:
		game.free()
	for suffix in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(_save_path + suffix)
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


func _new_game():
	var game := GameStateScript.new()
	game._ready()
	game._reset_state()
	_games.append(game)
	return game


# Issue #73: helper dei mondi e contratto della nuova partita. Le fixture
# restano v2 (_reset_state), le NUOVE partite usano LATEST_WORLD.
func _test_mondi() -> void:
	print("-- mondi: helper GameData e contratto nuova partita --")
	_check(GameData.LEGACY_WORLD == 1 and GameData.CURRENT_WORLD == 2 \
			and GameData.LATEST_WORLD == 5, "costanti mondo: legacy 1, fixture 2, ultima 5")
	_check(GameData.is_expanded_world(2) and GameData.is_expanded_world(3) \
			and GameData.is_expanded_world(4) and GameData.is_expanded_world(5) \
			and not GameData.is_expanded_world(0) and not GameData.is_expanded_world(1) \
			and not GameData.is_expanded_world(6), "is_expanded_world: vero solo per 2, 3, 4 e 5")
	_check(GameData.locations_for_world(1).size() == 6 \
			and GameData.locations_for_world(2).size() == 48 \
			and GameData.locations_for_world(3).size() == 72, "locations_for_world: 6 / 48 / 72")
	_check(GameData.locations_for_world(4) == GameData.locations_for_world(3) \
			and GameData.locations_for_world(5) == GameData.locations_for_world(3) \
			and GameData.locations_for_world(999) == GameData.LOCATIONS,
			"catalogo locazioni v4/v5 uguale a v3, fallback v1")
	var hq1: Dictionary = GameData.hq_sites_for_world(1)
	var hq2: Dictionary = GameData.hq_sites_for_world(2)
	var hq3: Dictionary = GameData.hq_sites_for_world(3)
	_check(hq1.is_empty() and hq2.size() == 8 and hq3.size() == 12, "hq_sites_for_world: 0 / 8 / 12")
	_check(GameData.hq_sites_for_world(4) == hq3 and GameData.hq_sites_for_world(5) == hq3 \
			and GameData.hq_sites_for_world(999).is_empty(),
			"catalogo sedi v4/v5 uguale a v3, fallback vuoto")
	var v2_intatto := true
	for id in hq2:
		if not hq3.has(id) or hq3[id] != hq2[id]:
			v2_intatto = false
	_check(v2_intatto and hq3.has("hq_nord") and hq3.has("hq_lungofiume") \
			and hq3.has("hq_sud_d") and hq3.has("hq_sud_e"), \
			"catalogo v3 = otto lotti v2 invariati + hq_nord/lungofiume/sud_d/sud_e")
	_check(GameData.location_def("station").get("id", "") == "station" \
			and GameData.location_def("stadium").get("id", "") == "stadium" \
			and GameData.location_def("airport").get("id", "") == "airport" \
			and GameData.location_def("inesistente").is_empty(), \
			"location_def copre tutti i cataloghi e rifiuta id ignoti")
	# Fixture: _reset_state resta il mondo v2 con 48 locazioni.
	var g = _new_game()
	_check(g.world_version == GameData.CURRENT_WORLD and g.locations.size() == 48, \
			"_reset_state: fixture v2 con 48 locazioni")
	_check(g.hq_offer("hq_nord").is_empty(), "fixture v2: hq_nord fuori dal catalogo v2")
	# Contratto nuova partita: mondo più recente, 72 locazioni, catalogo v3.
	_check(g.start_new_game(77) == OK, "start_new_game: OK")
	_check(g.world_version == GameData.LATEST_WORLD and g.locations.size() == 72, \
			"nuova partita: mondo v5 con 72 locazioni")
	_check(not g.hq_offer("hq_nord").is_empty() and g.owned_hq_ids().is_empty(), \
			"nuova partita: hq_nord offeribile e nessuna sede posseduta")
	# Ogni locazione v3 ha la definizione completa (contratto dati). Il campo
	# "ritmo" esiste dai mondi espansi: le 6 locazioni legacy non lo hanno.
	var defs_ok := true
	for def in GameData.locations_for_world(GameData.LATEST_WORLD):
		for key in ["id", "name", "traffic", "max_machines", "tipo", "durata", "rep_min", "preferiti"]:
			if not def.has(key):
				defs_ok = false
	for def in GameData.V3_LOCATIONS:
		if not def.has("ritmo") or (def["ritmo"] as Array).size() != 3:
			defs_ok = false
	_check(defs_ok, "tutte le 72 locazioni espongono il contratto dati (ritmo sulle 24 nuove)")


func _test_partita() -> void:
	var g = _new_game()
	var bid: float = g.rival_bid("station")
	g.submit_bid("station", bid)
	_check(g.buy_hq("hq_centro"), "acquisto sede")
	_check(g.manage_warehouse("hq_centro", "buy"), "acquisto distributore")
	_check(g.buy_machine("station"), "installazione dal magazzino")
	_check(g.manage_hq("hq_centro", "buy_van") and g.manage_hq("hq_centro", "hire") and g.manage_hq("hq_centro", "hire_tech"), "acquisto furgone, assunzione operatore e tecnico")
	g.restock("station")
	g.repair("station")
	_check_identity(g, "dopo acquisti, installazione, rifornimento e riparazione")
	g.advance_day()
	_check_identity(g, "dopo il primo giorno di vendite e canoni")
	var water := GameData.product_by_id("water")
	var machine: Dictionary = g.machine_at("station")
	machine["stock"] = 1  # assicura una consegna nel giorno successivo
	var projected: Dictionary = g.forecast_next_day()
	var before: Dictionary = g.accounting_summary()
	g.advance_day()
	var totals: Dictionary = g.accounting_summary()
	_check(_near(totals["stock_cost"], GameData.MACHINE_CAPACITY * float(water["cost"]) + projected["deliveries"] - projected["transport"]) \
			and projected["deliveries"] > 0.0, "scorte manuali e automatiche")
	_check(_near(totals["logistics"], projected["transport"]) and projected["transport"] > 0.0, "trasporti separati dalle scorte")
	_check(_near(totals["hq_cost"], 2 * g.hq_daily_cost()) and _near(totals["rent"], 2.0 * bid), "costi sede e canoni pagati")
	_check(totals["revenue"] > before["revenue"], "vendite cumulate su più giorni")
	machine["broken"] = true
	g.advance_day()
	_check(_near(g.accounting_summary()["maintenance"], 2.0 * GameData.REPAIR_COST), "riparazioni manuali e automatiche")
	_check_identity(g, "dopo le consegne e il tecnico")
	_check(g.manage_hq("hq_centro", "sell_van"), "rivendita furgone")
	var transfer: Dictionary = g.hq_offer("hq_quartiere")
	_check(g.transfer_hq("hq_centro", "hq_quartiere"), "trasferimento sede")
	_check_identity(g, "dopo la permuta")
	var sale: Dictionary = g.hq_offer("hq_quartiere")
	_check(g.sell_hq("hq_quartiere"), "vendita sede")
	g.sign_agreement("gym")
	g._location("station")["concessione"]["scaduta"] = true
	var renewal: float = g.renew_cost("station")
	g.renew_concession("station")
	var summary: Dictionary = g.accounting_summary()
	var detail: Dictionary = summary["invest_detail"]
	_check(_near(summary["resale"], GameData.VEHICLE_RESALE + GameData.HQ_LOT_PRICE * GameData.HQ_RESALE_FRACTION + sale["resale"]), "rivendite e permuta, senza doppio conteggio")
	_check(detail == {
		"invest_hq": GameData.HQ_LOT_PRICE + transfer["price"],
		"invest_machine": GameData.MACHINE_COST, "invest_vehicles": GameData.VEHICLE_PRICE,
		"invest_staff": GameData.STAFF_HIRE_COST, "invest_techs": GameData.TECHNICIAN_HIRE_COST,
		"invest_contracts": bid + float(g._location("gym")["patto"]) + renewal,
	}, "dettaglio delle sei classi di investimento")
	_check(summary["active_concessions"] == 2 and summary["machines"] == 1 \
			and summary["hq_name"].is_empty() and _near(summary["residual_value"], GameData.MACHINE_WAREHOUSE_RESALE), "dati impresa e residuo del solo distributore installato")
	_check(_near(summary["avg_income"] * summary["days"], summary["income_total"]) \
			and _near(summary["avg_expenses"] * summary["days"], summary["expenses_total"]), "medie per giorno di gioco")
	_check_identity(g, "dopo vendita sede, patto e rinnovo")
	detail["invest_hq"] = 0.0
	summary["revenue"] = 0.0
	_check(g.accounting_summary()["revenue"] > 0.0 and g.accounting_summary()["invest_detail"]["invest_hq"] > 0.0, "riepilogo restituito per valore")
	var restored = _new_game()
	_check(SaveSystem.write_snapshot(g._build_snapshot()) == OK and restored.load_saved_game() == OK \
			and restored.accounting_summary() == g.accounting_summary(), "round-trip di tutte le categorie dopo la simulazione")

	var warehouse = _new_game()
	_check(warehouse.buy_hq("hq_centro") and warehouse.manage_warehouse("hq_centro", "buy"), "acquisto in magazzino")
	var residual: float = GameData.HQ_LOT_PRICE * GameData.HQ_RESALE_FRACTION + GameData.MACHINE_WAREHOUSE_RESALE
	_check(_near(warehouse.accounting_summary()["residual_value"], residual), "residuo di sede e magazzino")
	_check(warehouse.manage_warehouse("hq_centro", "sell"), "rivendita in magazzino")
	_check(_near(warehouse.accounting_summary()["resale"], GameData.MACHINE_WAREHOUSE_RESALE), "rimborso da magazzino")
	_check_identity(warehouse, "dopo rivendita in magazzino")
	var legacy = _new_game()
	legacy.world_version = GameData.LEGACY_WORLD
	legacy.submit_bid("station", legacy.rival_bid("station"))
	_check(legacy.buy_machine("station") and legacy.remove_machine("station"), "acquisto e rimborso macchina legacy")
	_check(_near(legacy.accounting_summary()["resale"], GameData.MACHINE_WAREHOUSE_RESALE), "rimborso legacy")
	_check_identity(legacy, "dopo rimborso legacy")


func _test_persistenza() -> void:
	var g = _new_game()
	_check(g.start_new_game(42) == OK, "nuova partita persistita")
	g.submit_bid("station", g.rival_bid("station"))
	var m := {"product_id": "water", "stock": 1, "price": 100.0, "condition": 100.0, "broken": false}
	var loc: Dictionary = g._location("station")
	loc["machines"].append(m)
	g._sync_machine_alias(loc)
	var before_cash: float = g.cash
	var predicted: Dictionary = g.forecast_next_day()
	g.advance_day()
	_check(before_cash + predicted["income"] > GameData.STARTING_CASH and \
			_near(g.accounting_summary()["peak_cash"], before_cash + predicted["income"]), "picco dopo incasso, prima del pagamento")
	g.cash = 0.0
	_check(not g.is_bankrupt() and not g.forecast_next_day()["neutral"], "a cassa zero non ancora fallita")
	var rent_paid: float = g.accounting_summary()["rent"]
	g.advance_day()
	_check(g.is_bankrupt() and g.forecast_next_day()["neutral"], "fallimento dichiarato a fine giornata, previsione neutra")
	_check(_near(g.accounting_summary()["rent"], rent_paid), "canone non pagato escluso dai costi cumulativi")
	var restored = _new_game()
	_check(restored.load_saved_game() == OK and restored.is_bankrupt(), "round-trip del flag bankrupt")
	_check(restored.accounting_summary() == g.accounting_summary(), "round-trip contatori")
	var saved_day: int = restored.day
	restored.cash = 1.0
	restored.advance_day()
	_check(restored.is_bankrupt() and restored.day == saved_day, "partita caricata fallita non avanza nemmeno con cassa positiva")
	var original: Dictionary = g.accounting_summary()
	SaveSystem.save_path = _save_path + "/file.json"
	_check(g.start_new_game(43) != OK and g.is_bankrupt() and original == g.accounting_summary(), "se la nuova partita non si salva, bancarotta e contatori restano invariati")
	SaveSystem.save_path = _save_path
	var snapshot: Dictionary = g._build_snapshot()
	for invalid in [null, [], {"revenue": "10"}, {"peak_cash": -1.0}, {"stock_cost": INF}, {"resale": NAN}]:
		snapshot["contabilita"] = invalid
		_check(SaveSystem.validate_snapshot(snapshot) == ERR_FILE_CORRUPT, "contabilità invalida: %s" % str(invalid))
	snapshot.erase("contabilita")
	for invalid in [null, 1, "true"]:
		snapshot["bankrupt"] = invalid
		_check(SaveSystem.validate_snapshot(snapshot) == ERR_FILE_CORRUPT, "flag invalido: %s" % str(invalid))
	snapshot.erase("bankrupt")
	_check(SaveSystem.write_snapshot(snapshot) == OK and restored.load_saved_game() == OK, "caricamento legacy privo di entrambi i campi")
	var legacy_summary: Dictionary = restored.accounting_summary()
	_check(not restored.is_bankrupt() and _near(legacy_summary["income_total"], 0.0) \
			and _near(legacy_summary["expenses_total"], 0.0) and _near(legacy_summary["peak_cash"], 0.0), "legacy: contatori azzerati, flag falso")
	_check(g.start_new_game(43) == OK and not g.is_bankrupt() and _near(g.accounting_summary()["expenses_total"], 0.0) \
			and _near(g.accounting_summary()["peak_cash"], GameData.STARTING_CASH), "nuova partita azzera contatori e flag, ripristina picco iniziale")


func _test_previsione() -> void:
	var g = _new_game()
	_check(g.forecast_next_day()["neutral"], "previsione neutra senza concessioni")
	var bid: float = g.rival_bid("station")
	g.submit_bid("station", bid)
	_check(g.buy_hq("hq_centro") and g.manage_hq("hq_centro", "hire_tech"), "sede con un tecnico")
	var loc: Dictionary = g._location("station")
	loc["concessione"]["scade_al"] = g.day + 1
	# Stesso prodotto: la prima macchina è limitata dalle scorte e più
	# usurata; insieme non possono superare la domanda della seconda.
	loc["machines"] = [
		{"product_id": "water", "stock": 1, "price": 1.0, "condition": 95.0, "broken": false},
		{"product_id": "water", "stock": GameData.MACHINE_CAPACITY, "price": 1.0, "condition": 100.0, "broken": false},
	]
	g._sync_machine_alias(loc)
	var other: Dictionary = g._location("gym")
	other["machines"].append({
		"product_id": "water", "stock": 3, "price": 1.0, "condition": 0.0, "broken": true,
	})
	g._sync_machine_alias(other)
	var state: Dictionary = g._build_snapshot()
	var before: float = g.cash
	var forecast: Dictionary = g.forecast_next_day()
	_check(forecast == g.forecast_next_day() and state == g._build_snapshot(), "previsione pura e deterministica")
	_check(not forecast["neutral"] and _near(forecast["rent"], bid) \
			and _near(forecast["hq_cost"], g.hq_daily_cost()) and _near(forecast["repairs"], GameData.REPAIR_COST) \
			and _near(forecast["deliveries"], 0.0), "giorno di scadenza incluso, tecnico pianificato e nessuna squadra")
	var product_sales: int = g.forecast_for_product("station", "water")["sales"]
	_check(product_sales > 0 and product_sales < GameData.MACHINE_DAILY_CAP \
			and _near(forecast["income"], product_sales), "domanda condivisa, non sommata per macchina")
	g.advance_day()
	_check(_near(forecast["income"], g.accounting_summary()["revenue"]) \
			and _near(forecast["delta"], g.cash - before), "previsione coerente con incassi e cassa effettivi")
	var suspended: Dictionary = g.forecast_next_day()
	_check(suspended["neutral"] and _near(suspended["income"], 0.0) and _near(suspended["rent"], 0.0), "sospensione: niente canoni né vendite")

	var delivery = _new_game()
	delivery.submit_bid("station", delivery.rival_bid("station"))
	_check(delivery.buy_hq("hq_centro") and delivery.manage_hq("hq_centro", "buy_van") and delivery.manage_hq("hq_centro", "hire"), "squadra operativa")
	_check(delivery.manage_warehouse("hq_centro", "buy") and delivery.buy_machine("station"), "candidato con macchina vuota")
	var plan: Dictionary = delivery.delivery_capacity(delivery.day + 1)
	var delivery_state: Dictionary = delivery._build_snapshot()
	var expected: Dictionary = delivery.forecast_next_day()
	_check(expected["deliveries"] > 0.0 and _near(expected["deliveries"], plan["cost"]) \
			and expected["income"] > 0.0, "consegne dal piano, incassi stimati sulle scorte post-consegna")
	_check(expected == delivery.forecast_next_day() and delivery_state == delivery._build_snapshot(), \
			"previsione pura anche con il piano di rifornimento")
	delivery.advance_day()
	_check(_near(delivery.accounting_summary()["stock_cost"] + delivery.accounting_summary()["logistics"], expected["deliveries"]), "consegna prevista uguale all'addebito reale")
	_check(_near(expected["income"], delivery.accounting_summary()["revenue"]), \
			"incasso previsto uguale all'incasso reale sulle scorte consegnate")
	# Cassa insufficiente per il giro: il piano effettivo è annullato e gli
	# incassi restano stimati sulle sole scorte correnti (zero, macchina vuota).
	var broke = _new_game()
	broke.submit_bid("station", broke.rival_bid("station"))
	_check(broke.buy_hq("hq_centro") and broke.manage_hq("hq_centro", "buy_van") and broke.manage_hq("hq_centro", "hire"), "squadra operativa per il giro bloccato")
	_check(broke.manage_warehouse("hq_centro", "buy") and broke.buy_machine("station"), "candidato con macchina vuota per il giro bloccato")
	var broke_plan: Dictionary = broke.delivery_capacity(broke.day + 1)
	broke.cash = broke_plan["cost"] - 0.01
	var broke_state: Dictionary = broke._build_snapshot()
	var broke_forecast: Dictionary = broke.forecast_next_day()
	_check(broke_forecast["deliveries"] == 0.0 and broke_forecast["transport"] == 0.0 \
			and _near(broke_forecast["income"], 0.0) and broke_state == broke._build_snapshot(), \
			"cassa insufficiente: nessuna consegna prevista, incassi sulle sole scorte correnti")


func _check_identity(g, label: String) -> void:
	var s: Dictionary = g.accounting_summary()
	var expected: float = GameData.STARTING_CASH + s["revenue"] + s["resale"] - s["stock_cost"] \
			- s["rent"] - s["logistics"] - s["maintenance"] - s["hq_cost"] - s["market_survey"] \
			- s["other_expenses"] - s["investments"]
	_check(_near(s["cash"], expected), "identità contabile %s: %.2f = %.2f" % [label, s["cash"], expected])


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.005


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  OK: ", label)
	else:
		_failures += 1
		print("  FAIL: ", label)
