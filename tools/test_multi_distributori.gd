extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del core multi-distributori (issue #10).
# Eseguire con:
#   godot --headless --path . --script tools/test_multi_distributori.gd
# Copre:
#  1. Limite max_machines (station 2, university 4), alias machine/machines[0].
#  2. Domanda con prodotti diversi (ognuna macchina vende la formula piena).
#  3. Domanda con stesso prodotto (bacino condiviso, niente raddoppio).
#  4. Reputazione: sold-out bonus e penalità una sola volta per locazione.
#  5. Guasto deterministico per slot (slot 0 usa _breakdown_roll(id),
#     slot > 0 usa _breakdown_roll("id#slot")).
#  6. set_product/set_price/restock/repair per slot; remove_machine (issue
#     #22: la macchina torna in magazzino della sede, nessun rimborso).
#  7. Consegne multi-macchina (una sosta per locazione, linee per slot).
#  8. location_product_demands vs forecast_for_product.
#  9. Snapshot con "machines" e legacy con solo "machine".
# 10. Perdita concessione con più macchine e stall_indicator.
# ---------------------------------------------------------------------------

var _failures := 0
var _instances: Array = []
var _save_path := ""


func _init() -> void:
	_save_path = "user://test_multi_distributori_%d.json" % OS.get_process_id()
	SaveSystem.save_path = _save_path
	_cleanup_files()
	_test_limite_max_machines()
	_test_legacy_fallback()
	_test_domanda_prodotti_diversi()
	_test_domanda_stesso_prodotto()
	_test_reputazione()
	_test_giusto_deterministico()
	_test_guasto_per_usura()
	_test_slot_setters_remove()
	_test_consegne_multi_macchina()
	_test_location_product_demands()
	_test_snapshot()
	_test_perdita_concessione()
	_cleanup_files()
	print("=== Fine test: %d fallimenti ===" % _failures)
	quit(1 if _failures > 0 else 0)


# --- Helpers ----------------------------------------------------------------

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("OK: " + msg)
	else:
		_failures += 1
		push_error(msg)


func _new_game():
	var g = load("res://src/core/GameState.gd").new()
	g.world_version = GameData.CURRENT_WORLD
	g.call("_ready")
	_instances.append(g)
	return g


func _unlock(g, id: String) -> void:
	g.reputation = 100.0
	var def: Dictionary = GameData.location_def(id)
	if String(def["tipo"]) == "pubblico":
		g.submit_bid(id, g.rival_bid(id))
	else:
		g.sign_agreement(id)


func _cleanup_files() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = _save_path + String(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _log_has(g, needle: String) -> bool:
	for l in g.log_lines:
		if String(l).contains(needle):
			return true
	return false


# --- 1. Limite max_machines ---------------------------------------------------

func _test_limite_max_machines() -> void:
	print("-- Limite max_machines --")
	var g = _new_game()
	_unlock(g, "station")
	var loc: Dictionary = g._location("station")
	_fixture_warehouse(g, 2, false)  # fixture: distributori pronti in magazzino (issue #21)
	_check(g.buy_machine("station") == true, "stazione: prima macchina installata")
	_check(loc["machine"] != null, "stazione: alias machine non null")
	_check(loc["machine"] == loc["machines"][0], "stazione: alias == machines[0]")
	loc["machine"]["stock"] = 5
	_check(int(loc["machines"][0]["stock"]) == 5, "stazione: mutare l'alias modifica machines[0]")
	_check(g.buy_machine("station") == true, "stazione: seconda macchina installata (max 2)")
	_check(g.machine_count("station") == 2, "stazione: 2 macchine")
	var cash: float = g.cash
	_check(g.buy_machine("station") == false, "stazione: terza macchina rifiutata (max 2)")
	_check(g.machine_count("station") == 2, "stazione: ancora 2 macchine")
	_check(g.cash == cash, "stazione: nessun addebito al limite")
	# university ha max_machines 4
	var gu = _new_game()
	_unlock(gu, "university")
	_fixture_warehouse(gu, 4, false)  # fixture: magazzino per 4 installazioni
	for i in range(4):
		_check(gu.buy_machine("university") == true, "università: installazione %d ok" % (i + 1))
	_check(gu.machine_count("university") == 4, "università: 4 macchine")
	_check(gu.buy_machine("university") == false, "università: quinta rifiutata")
	# installazione dal magazzino: la cassa non conta (issue #21)
	var g2 = _new_game()
	_unlock(g2, "gym")
	_fixture_warehouse(g2, 1, false)
	g2.cash = 0.0
	_check(g2.buy_machine("gym") == true, "installazione dal magazzino anche a cassa 0")
	_check(g2._hq_resource_total("machines") == 0, "magazzino svuotato")
	_check(is_equal_approx(g2.cash, 0.0), "nessun addebito in cassa all'installazione")
	# magazzino vuoto: installazione rifiutata e la cassa non conta (issue #21)
	var g3 = _new_game()
	_unlock(g3, "park")
	g3.cash = 10000.0
	_check(g3.buy_machine("park") == false, "magazzino vuoto: installazione rifiutata")
	_check(g3.cash == 10000.0, "nessun addebito con magazzino vuoto")
	_check(g3._hq_resource_total("machines") == 0, "magazzino invariato")


# --- 1b. Mondo legacy (v1): niente sede né magazzino --------------------------
# I salvataggi del mondo storico (world_version 1, senza lotti sede) restano
# giocabili: installazione e rimozione ripiegano sul comportamento storico
# in cassa (acquisto €250, rimborso €175) invece di richiedere il magazzino.

func _test_legacy_fallback() -> void:
	print("-- Mondo legacy: fallback acquisto/rimozione in cassa --")
	var g = _new_game()
	g.world_version = GameData.LEGACY_WORLD
	_unlock(g, "gym")
	var cash0: float = g.cash
	_check(g.buy_machine("gym") == true, "legacy: installazione ammessa senza magazzino")
	_check(is_equal_approx(g.cash, cash0 - GameData.MACHINE_COST),
		"legacy: acquisto addebita MACHINE_COST in cassa")
	_check(g._hq_resource_total("machines") == 0, "legacy: il magazzino non viene toccato")
	var cash1: float = g.cash
	_check(g.remove_machine("gym", 0) == true, "legacy: rimozione ammessa senza sede")
	_check(is_equal_approx(g.cash, cash1 + GameData.MACHINE_WAREHOUSE_RESALE),
		"legacy: rimozione rimborsa MACHINE_WAREHOUSE_RESALE")
	# Cassa insufficiente: rifiuto senza addebiti (vincolo bancarotta).
	var g2 = _new_game()
	g2.world_version = GameData.LEGACY_WORLD
	_unlock(g2, "gym")
	g2.cash = 10.0
	_check(g2.buy_machine("gym") == false, "legacy: cassa insufficiente rifiutata")
	_check(is_equal_approx(g2.cash, 10.0) and g2.machine_count("gym") == 0,
		"legacy: cassa e locazione invariate a fondi insufficienti")


# --- 2. Domanda con prodotti diversi -----------------------------------------

func _test_domanda_prodotti_diversi() -> void:
	print("-- Domanda con prodotti diversi --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	g.set_product("gym", "coffee", 1)
	g.restock("gym", 0)
	g.restock("gym", 1)
	var fw: Dictionary = g.forecast_for_product("gym", "water")
	var fc: Dictionary = g.forecast_for_product("gym", "coffee")
	_check(int(fw["sales"]) > 0 and int(fc["sales"]) > 0, "forecasting utile per i due prodotti")
	g.advance_day()
	var loc: Dictionary = g._location("gym")
	var m0: Dictionary = loc["machines"][0]
	var m1: Dictionary = loc["machines"][1]
	_check(int(m0["stock"]) == GameData.MACHINE_CAPACITY - int(fw["sales"]),
		"macchina water vende la formula piena (%d)" % int(fw["sales"]))
	_check(int(m1["stock"]) == GameData.MACHINE_CAPACITY - int(fc["sales"]),
		"macchina coffee vende la formula piena (%d)" % int(fc["sales"]))


# --- 3. Domanda con stesso prodotto -------------------------------------------

func _test_domanda_stesso_prodotto() -> void:
	print("-- Domanda con stesso prodotto --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	g.set_product("gym", "water", 1)
	g.restock("gym", 0)
	g.restock("gym", 1)
	var fw: Dictionary = g.forecast_for_product("gym", "water")
	var expected: int = clampi(roundi(float(fw["interested"])), 0, 2 * GameData.MACHINE_DAILY_CAP)
	g.advance_day()
	var loc: Dictionary = g._location("gym")
	var m0: Dictionary = loc["machines"][0]
	var m1: Dictionary = loc["machines"][1]
	var sold: int = (GameData.MACHINE_CAPACITY - int(m0["stock"])) + (GameData.MACHINE_CAPACITY - int(m1["stock"]))
	_check(sold == expected, "totale vendite == bacino (atteso %d, ottenuto %d)" % [expected, sold])
	# Stock limitato su una: l'eccesso va all'altra
	var g2 = _new_game()
	_unlock(g2, "gym")
	_fixture_warehouse(g2, 2, true)  # fixture: magazzino (issue #21)
	g2.buy_machine("gym")
	g2.buy_machine("gym")
	g2.set_product("gym", "water", 0)
	g2.set_product("gym", "water", 1)
	g2.restock("gym", 0)
	g2.restock("gym", 1)
	var loc2: Dictionary = g2._location("gym")
	loc2["machines"][0]["stock"] = 5
	g2.advance_day()
	var n0: int = int(loc2["machines"][0]["stock"])
	var n1: int = int(loc2["machines"][1]["stock"])
	var sold0: int = 5 - n0
	var sold1: int = GameData.MACHINE_CAPACITY - n1
	_check(sold0 <= 5, "macchina 0 non supera lo stock 5")
	_check(sold0 + sold1 == mini(expected, 5 + GameData.MACHINE_DAILY_CAP),
		"stock limitato: totale = min(bacino, tetti per macchina)")
	_check(sold1 <= GameData.MACHINE_DAILY_CAP, "macchina 1 rispetta il tetto giornaliero")
	# prezzo migliore su una => quota maggiore
	var g3 = _new_game()
	_unlock(g3, "gym")
	_fixture_warehouse(g3, 2, true)  # fixture: magazzino (issue #21)
	g3.buy_machine("gym")
	g3.buy_machine("gym")
	g3.set_product("gym", "water", 0)
	g3.set_product("gym", "water", 1)
	g3.restock("gym", 0)
	g3.restock("gym", 1)
	g3.set_price("gym", 0.5, 1)
	g3.advance_day()
	var loc3: Dictionary = g3._location("gym")
	var n0b: int = int(loc3["machines"][0]["stock"])
	var n1b: int = int(loc3["machines"][1]["stock"])
	_check((GameData.MACHINE_CAPACITY - n1b) >= (GameData.MACHINE_CAPACITY - n0b),
		"quota del prezzo migliore >= quota dell'altra")


# --- 4. Reputazione ----------------------------------------------------------

func _test_reputazione() -> void:
	print("-- Reputazione --")
	var g = _new_game()
	_unlock(g, "gym")
	g.reputation = 50.0
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	g.set_product("gym", "water", 1)
	g.restock("gym", 0)
	g.restock("gym", 1)
	var loc: Dictionary = g._location("gym")
	loc["machines"][0]["stock"] = 3
	loc["machines"][1]["stock"] = 4
	g.advance_day()
	_check(int(loc["machines"][0]["stock"]) == 0 and int(loc["machines"][1]["stock"]) == 0,
		"entrambe le macchine a sold-out")
	_check(is_equal_approx(g.reputation, 50.0 + GameData.REP_SOLD_OUT_BONUS),
		"bonus sold-out una sola volta (reputazione %.2f)" % g.reputation)
	# nessuna vendita: penalità una sola volta
	var g2 = _new_game()
	_unlock(g2, "gym")
	g2.reputation = 50.0
	_fixture_warehouse(g2, 1, true)  # fixture: magazzino (issue #21)
	g2.buy_machine("gym")
	g2.set_product("gym", "water", 0)
	g2.advance_day()
	_check(is_equal_approx(g2.reputation, 50.0 - GameData.REP_NOSALE_PENALTY),
		"penalità una sola volta (reputazione %.2f)" % g2.reputation)
	var found_nosale := false
	for l in g2.log_lines:
		if String(l).contains("nessuna vendita"):
			found_nosale = true
	_check(found_nosale, "log di nessuna vendita registrato")
	# Issue #60 (B3): il bonus sold-out vale solo per una macchina SVUOTATA
	# con le vendite di oggi: una macchina già vuota prima del giorno non lo
	# concede, e la locazione non prende né bonus né penalità se vende.
	var g3 = _new_game()
	_unlock(g3, "gym")
	g3.reputation = 50.0
	_fixture_warehouse(g3, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g3.buy_machine("gym")
	g3.buy_machine("gym")
	g3.set_product("gym", "water", 0)
	g3.set_product("gym", "water", 1)
	g3.restock("gym", 0)
	g3.restock("gym", 1)
	var loc3: Dictionary = g3._location("gym")
	loc3["machines"][0]["stock"] = 0  # già vuota prima del giorno
	loc3["machines"][1]["stock"] = GameData.MACHINE_CAPACITY  # rifornita (80)
	g3.advance_day()
	_check(int(loc3["machines"][0]["stock"]) == 0, "B3: la macchina 0 era già vuota, resta vuota")
	_check(int(loc3["machines"][1]["stock"]) > 0
			and int(loc3["machines"][1]["stock"]) < GameData.MACHINE_CAPACITY,
		"B3: la macchina 1 vende ma non si svuota (stock %d)" % int(loc3["machines"][1]["stock"]))
	_check(is_equal_approx(g3.reputation, 50.0),
		"B3: nessun REP_SOLD_OUT_BONUS per la macchina già vuota, nessuna REP_NOSALE_PENALTY (reputazione %.2f)" % g3.reputation)
	# Issue #60 (B4): il log di nessuna vendita riporta il motivo reale.
	# Tutte le macchine guaste => «distributori guasti».
	var g4 = _new_game()
	_unlock(g4, "gym")
	_fixture_warehouse(g4, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g4.buy_machine("gym")
	g4.buy_machine("gym")
	g4.set_product("gym", "water", 0)
	g4.set_product("gym", "water", 1)
	g4.restock("gym", 0)
	g4.restock("gym", 1)
	var loc4: Dictionary = g4._location("gym")
	loc4["machines"][0]["broken"] = true
	loc4["machines"][1]["broken"] = true
	g4.advance_day()
	_check(_log_has(g4, "nessuna vendita — distributori guasti."),
		"B4: tutte guaste => log «distributori guasti»")
	_check(not _log_has(g4, "motivo."), "B4: nessun segnaposto «motivo.» nel log")
	# Tutte le macchine attive a stock 0 => «scorte esaurite».
	var g5 = _new_game()
	_unlock(g5, "gym")
	_fixture_warehouse(g5, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g5.buy_machine("gym")
	g5.buy_machine("gym")
	g5.set_product("gym", "water", 0)
	g5.set_product("gym", "water", 1)
	# Nessun rifornimento: le nuove macchine nascono a stock 0.
	g5.advance_day()
	_check(_log_has(g5, "nessuna vendita — scorte esaurite."),
		"B4: stock 0 su tutte le macchine attive => log «scorte esaurite»")
	# Macchine attive con scorte piene ma domanda nulla (prezzo altissimo e
	# condizioni minime) => «domanda insufficiente».
	var g6 = _new_game()
	_unlock(g6, "gym")
	g6.reputation = 0.0
	_fixture_warehouse(g6, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g6.buy_machine("gym")
	g6.buy_machine("gym")
	g6.set_product("gym", "snack", 0)
	g6.set_product("gym", "snack", 1)
	g6.restock("gym", 0)
	g6.restock("gym", 1)
	g6.set_price("gym", 99.0, 0)
	g6.set_price("gym", 99.0, 1)
	var loc6: Dictionary = g6._location("gym")
	loc6["machines"][0]["condition"] = 0.0
	loc6["machines"][1]["condition"] = 0.0
	g6.advance_day()
	_check(int(loc6["machines"][0]["stock"]) == GameData.MACHINE_CAPACITY
			and int(loc6["machines"][1]["stock"]) == GameData.MACHINE_CAPACITY,
		"B4: fixture: scorte piene e vendite nulle")
	_check(_log_has(g6, "nessuna vendita — domanda insufficiente."),
		"B4: domanda nulla con scorte piene => log «domanda insufficiente»")


# --- 5. Guasto deterministico ------------------------------------------------
# Il sorteggio è legato alla condizione POST-usura del giorno (issue #24):
# qui si riproduce la chiamata della simulazione con la condizione finale.

func _test_giusto_deterministico() -> void:
	print("-- Guasto deterministico --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	g.set_product("gym", "water", 1)
	g.restock("gym", 0)
	g.restock("gym", 1)
	var loc: Dictionary = g._location("gym")
	loc["machines"][0]["condition"] = 24.0
	loc["machines"][1]["condition"] = 24.0
	g.advance_day()
	# Condizione post-usura (la stessa valutata dalla simulazione dopo il
	# wear): il sorteggio deterministico deve combaciare con la simulazione.
	var exp0: bool = g._breakdown_roll("gym", float(loc["machines"][0]["condition"]))
	var exp1: bool = g._breakdown_roll("gym#1", float(loc["machines"][1]["condition"]))
	_check(bool(loc["machines"][0]["broken"]) == exp0,
		"slot 0 usa il seed di locazione (atteso %s)" % str(exp0))
	_check(bool(loc["machines"][1]["broken"]) == exp1,
		"slot 1 usa il seed id#1 (atteso %s)" % str(exp1))


# --- 5b. Guasto legato all'usura (issue #24) ----------------------------------

func _test_guasto_per_usura() -> void:
	print("-- Guasto per usura --")
	# Probabilità di guasto in funzione della condizione: nulla sopra la
	# soglia, interpolazione lineare fino al massimo a condizione 0.
	_check(GameData.breakdown_chance(60.0) == 0.0, "condizione 60: rischio nullo")
	_check(GameData.breakdown_chance(50.0) == 0.0, "condizione 50 (soglia): rischio nullo")
	_check(is_equal_approx(GameData.breakdown_chance(25.0), 0.15),
		"condizione 25: 15% (come il vecchio tasso fisso sotto soglia)")
	_check(is_equal_approx(GameData.breakdown_chance(0.0), GameData.BREAKDOWN_MAX_CHANCE),
		"condizione 0: rischio massimo")
	_check(is_equal_approx(GameData.breakdown_chance(-5.0), GameData.BREAKDOWN_MAX_CHANCE),
		"condizione negativa: clamp al rischio massimo")
	# Il sorteggio segue la probabilità: condizioni più consumate => più
	# guasti su 2000 giorni (stessa sequenza di semi, condizioni diverse).
	var g = _new_game()
	var counts := {}
	for cond in [60.0, 45.0, 25.0, 10.0, 0.0]:
		var hits := 0
		for d in range(1, 2001):
			g.day = d
			if g._breakdown_roll("gym", cond):
				hits += 1
		counts[cond] = hits
	_check(int(counts[60.0]) == 0, "condizione 60: nessun guasto in 2000 giorni")
	_check(int(counts[45.0]) < int(counts[25.0]),
		"condizione 25 produce più guasti della 45 (%d < %d)" % [int(counts[25.0]), int(counts[45.0])])
	_check(int(counts[25.0]) < int(counts[10.0]),
		"condizione 10 produce più guasti della 25 (%d < %d)" % [int(counts[10.0]), int(counts[25.0])])
	_check(int(counts[10.0]) < int(counts[0.0]),
		"condizione 0 produce più guasti della 10 (%d < %d)" % [int(counts[0.0]), int(counts[10.0])])
	_check(int(counts[25.0]) > 0, "condizione 25: almeno un guasto in 2000 giorni")


# --- 6. Slot, set_price, restock, repair, remove_machine ---------------------

func _test_slot_setters_remove() -> void:
	print("-- Slot, set_price, restock, repair, remove_machine --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	var loc: Dictionary = g._location("gym")
	g.set_product("gym", "water", 0)
	g.set_product("gym", "coffee", 1)
	var m0: Dictionary = loc["machines"][0]
	var m1: Dictionary = loc["machines"][1]
	_check(String(m0["product_id"]) == "water" and String(m1["product_id"]) == "coffee",
		"set_product per slot 0 e 1")
	g.set_price("gym", 1.5, 1)
	_check(float(m1["price"]) == 1.5 and float(m0["price"]) == 1.0, "set_price slot 1 non tocca slot 0")
	g.set_price("gym", 9.9)
	_check(float(m0["price"]) == 9.9 and float(m1["price"]) == 1.5, "set_price default slot 0")
	g.restock("gym", 1)
	_check(int(m1["stock"]) == GameData.MACHINE_CAPACITY, "restock slot 1")
	_check(int(m0["stock"]) == 0, "restock slot 0 non toccato")
	m1["broken"] = true
	g.repair("gym", 1)
	_check(not bool(m1["broken"]) and float(m1["condition"]) == 100.0, "repair slot 1")
	# Issue #22: la rimozione riporta la macchina in magazzino della sede,
	# SENZA rimborso in cassa. La sede è un fixture (il test non acquista la
	# sede e non verifica il costo): hq_centro ha storage 2.
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	var cash: float = g.cash
	var stock: int = g._hq_resource_total("machines")  # 0: le due installazioni l'hanno svuotato
	var ok: bool = g.remove_machine("gym", 1)
	_check(ok, "remove_machine slot 1")
	_check(g.machine_count("gym") == 1, "dopo rimozione 1 macchina")
	_check(loc["machine"] != null and int(loc["machine"]["stock"]) == int(loc["machines"][0]["stock"]),
		"alias aggiornato dopo la rimozione")
	_check(g._hq_resource_total("machines") == stock + 1, "macchina rimossa: +1 in magazzino")
	_check(is_equal_approx(g.cash, cash), "nessun rimborso in cassa alla rimozione")
	# Magazzino pieno: la rimozione è rifiutata e la macchina resta al suo posto.
	g.hq_sites["hq_centro"]["machines"] = int(g.hq_offer("hq_centro")["capacity"]["storage"])
	var cash_full: float = g.cash
	var ok_full: bool = g.remove_machine("gym", 0)
	_check(not ok_full and g.machine_count("gym") == 1, "magazzino pieno: rimozione rifiutata, macchina al suo posto")
	_check(is_equal_approx(g.cash, cash_full), "magazzino pieno: nessun addebito")
	g.hq_sites["hq_centro"]["machines"] = stock
	var ok2: bool = g.remove_machine("gym", 0)
	_check(ok2 and g.machine_count("gym") == 0 and loc["machine"] == null,
		"ultima rimozione: alias null")
	_check(g._hq_resource_total("machines") == stock + 1, "ultima macchina: +1 in magazzino")
	_check(not g.remove_machine("gym", 5), "slot fuori range no-op")
	# Senza sede posseduta la rimozione è rifiutata: nessuna destinazione
	# in magazzino, la macchina resta installata (issue #22).
	var g3 = _new_game()
	_unlock(g3, "gym")
	_fixture_warehouse(g3, 1, false)
	g3.buy_machine("gym")
	g3.hq_sites.clear()
	_check(g3.remove_machine("gym", 0) == false and g3.machine_count("gym") == 1,
		"senza sede: rimozione rifiutata, macchina al suo posto")
	_check(g3._hq_resource_total("machines") == 0, "senza sede: magazzino invariato")


# --- 7. Consegne multi-macchina ----------------------------------------------

func _test_consegne_multi_macchina() -> void:
	print("-- Consegne multi-macchina --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	g.set_product("gym", "water", 1)
	var loc: Dictionary = g._location("gym")
	loc["machines"][0]["stock"] = 20
	loc["machines"][1]["stock"] = 20
	g.hq_sites["hq_centro"]["vehicles"] = 1
	g.hq_sites["hq_centro"]["staff"] = 1
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	g.hq_sites["hq_periferia"] = g.hq_sites["hq_centro"]
	g.hq_sites.erase("hq_centro")
	var plan: Dictionary = g.delivery_capacity(g.day)
	# candidate_id aggiunge la locazione non sbloccata (park non sbloccata)
	var planc: Dictionary = g.delivery_capacity(g.day, "park")
	_check(int(planc["requested"]) == int(plan["requested"]) + 1, "candidate_id aggiunge la locazione non sbloccata")
	var stops: Array = plan["stops"]
	_check(int(stops.size()) == 1, "una sola sosta per la locazione con 2 macchine")
	var stop: Dictionary = stops[0]
	_check(int(stop["units"]) == 2 * (GameData.MACHINE_CAPACITY - 20),
		"units = somma unità mancanti (%d)" % (2 * (GameData.MACHINE_CAPACITY - 20)))
	_check(int(stop["lines"].size()) == 2, "due linee (uno per macchina)")
	if int(stop["lines"].size()) == 2:
		var l0: Dictionary = stop["lines"][0]
		var l1: Dictionary = stop["lines"][1]
		_check(int(l0["slot"]) == 0 and int(l0["units"]) == GameData.MACHINE_CAPACITY - 20 and String(l0["product_id"]) == "water",
			"linea slot 0: %d unità di water" % int(GameData.MACHINE_CAPACITY - 20))
		_check(int(l1["slot"]) == 1 and int(l1["units"]) == GameData.MACHINE_CAPACITY - 20 and String(l1["product_id"]) == "water",
			"linea slot 1: %d unità di water" % int(GameData.MACHINE_CAPACITY - 20))
	_check(is_equal_approx(float(plan["stock_cost"]),
		2.0 * (GameData.MACHINE_CAPACITY - 20) * float(GameData.product_by_id("water")["cost"])),
		"costo scorte = somma linee")
	# _auto_deliver applica le linee agli slot giusti
	g._auto_deliver()
	loc = g._location("gym")
	_check(int(loc["machines"][0]["stock"]) == GameData.MACHINE_CAPACITY,
		"macchina 0 rifornita a capacità piena (%d)" % GameData.MACHINE_CAPACITY)
	_check(int(loc["machines"][1]["stock"]) == GameData.MACHINE_CAPACITY,
		"macchina 1 rifornita a capacità piena (%d)" % GameData.MACHINE_CAPACITY)
	var fin: Dictionary = g.location_finances("gym")
	var expected_cost: float = 2.0 * (GameData.MACHINE_CAPACITY - 20) * float(GameData.product_by_id("water")["cost"])
	_check(is_equal_approx(float(fin["stock_cost"]), expected_cost), "stock_cost = somma linee")
	# macchina rotta esclusa
	var g2 = _new_game()
	_unlock(g2, "gym")
	_fixture_warehouse(g2, 2, true)  # fixture: magazzino (issue #21)
	g2.buy_machine("gym")
	g2.buy_machine("gym")
	g2.set_product("gym", "water", 0)
	g2.set_product("gym", "water", 1)
	var loc2: Dictionary = g2._location("gym")
	loc2["machines"][1]["broken"] = true
	loc2["machines"][0]["stock"] = 20
	g2.hq_sites["hq_centro"]["vehicles"] = 1
	g2.hq_sites["hq_centro"]["staff"] = 1
	g2.hq_sites.get_or_add("hq_centro", g2._new_hq(1))
	var plan2: Dictionary = g2.delivery_capacity(g2.day)
	var stops2: Array = plan2["stops"]
	_check(int(stops2.size()) == 1 and int(stops2[0]["units"]) == GameData.MACHINE_CAPACITY - 20,
		"solo la macchina non rotta è candidata")
	if int(stops2.size()) == 1:
		_check(int(stops2[0]["lines"][0]["slot"]) == 0, "la linea riguarda solo lo slot 0")
	# tutte le macchine rotte => nessuna sosta
	var g3 = _new_game()
	_unlock(g3, "gym")
	_fixture_warehouse(g3, 2, true)  # fixture: magazzino (issue #21)
	g3.buy_machine("gym")
	g3.buy_machine("gym")
	g3.hq_sites["hq_centro"]["vehicles"] = 1
	g3.hq_sites["hq_centro"]["staff"] = 1
	g3.hq_sites.get_or_add("hq_centro", g3._new_hq(1))
	var loc3: Dictionary = g3._location("gym")
	loc3["machines"][0]["broken"] = true
	loc3["machines"][1]["broken"] = true
	var plan3: Dictionary = g3.delivery_capacity(g3.day)
	_check(int(plan3["stops"].size()) == 0, "tutte le macchine rotte => nessuna sosta")


# --- 8. location_product_demands ---------------------------------------------

func _test_location_product_demands() -> void:
	print("-- location_product_demands --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	g.restock("gym", 0)
	var demands: Dictionary = g.location_product_demands("gym")
	var f: Dictionary = g.forecast_for_product("gym", "water")
	_check(demands.has("water"), "location_product_demands contiene ogni prodotto")
	_check(is_equal_approx(float(demands["water"]["interested"]), float(f["interested"])),
		"interested coincide con forecast_for_product")
	_check(int(demands["water"]["sales"]) == int(f["sales"]), "sales coincide con forecast_for_product")
	_check(int(demands["water"]["machines"]) == 1, "machines contate per prodotto")
	_check(g.location_product_demands("inesistente").is_empty(), "locazione sconosciuta => {}")


# --- 9. Snapshot --------------------------------------------------------------

func _test_snapshot() -> void:
	print("-- Snapshot --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	g.set_product("gym", "water", 0)
	var snap: Dictionary = g._build_snapshot()
	var entry: Dictionary = {}
	for l in snap["locations"]:
		if String(l["id"]) == "gym":
			entry = l
	_check(entry.has("machines") and (entry["machines"] as Array).size() == 2,
		"snapshot scrive machines (2)")
	_check(entry["machine"] == entry["machines"][0], "alias machine = machines[0]")
	SaveSystem.write_snapshot(snap)
	var res: Error = g.load_saved_game()
	_check(res == OK, "round-trip snapshot con 2 macchine")
	var loc: Dictionary = g._location("gym")
	_check((loc["machines"] as Array).size() == 2, "macchine ripristinate (2)")
	_check(loc["machine"] == loc["machines"][0], "alias ripristinata")
	# legacy: solo "machine"
	var legacy: Dictionary = g._build_snapshot()
	for l in legacy["locations"]:
		l.erase("machines")
	_check(SaveSystem.validate_snapshot(legacy) == OK, "legacy senza machines valido")
	# macchine oltre il max
	var bad: Dictionary = snap.duplicate(true)
	for l in bad["locations"]:
		if String(l["id"]) == "gym":
			var extra: Dictionary = {"product_id": "water", "stock": 0, "price": 1.0, "condition": 100.0, "broken": false}
			l["machines"].append(extra)
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "machines oltre max rifiutato")
	# machines non array
	var bad2: Dictionary = snap.duplicate(true)
	for l in bad2["locations"]:
		if String(l["id"]) == "gym":
			l["machines"] = "nope"
	_check(SaveSystem.validate_snapshot(bad2) == ERR_FILE_CORRUPT, "machines non array rifiutato")
	# secondo elemento con prodotto ignoto
	var bad3: Dictionary = snap.duplicate(true)
	for l in bad3["locations"]:
		if String(l["id"]) == "gym":
			var m: Dictionary = l["machines"][1]
			m["product_id"] = "inesistente"
			l["machines"][1] = m
	_check(SaveSystem.validate_snapshot(bad3) == ERR_FILE_CORRUPT, "prodotto ignoto nel secondo elemento rifiutato")
	# legacy machine invalida ancora rifiutata
	var bad4: Dictionary = snap.duplicate(true)
	for l in bad4["locations"]:
		if String(l["id"]) == "gym":
			l["machine"] = {"product_id": "inesistente", "stock": 0, "price": 1.0, "condition": 100.0, "broken": false}
	_check(SaveSystem.validate_snapshot(bad4) == ERR_FILE_CORRUPT, "legacy machine con prodotto ignoto rifiutata")


# --- 10. Perdita concessione e stall_indicator ------------------------------

func _test_perdita_concessione() -> void:
	print("-- Perdita concessione e stall_indicator --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g.buy_machine("gym")
	g.buy_machine("gym")
	var loc: Dictionary = g._location("gym")
	loc["concessione"]["scaduta"] = true
	g.abandon_concession("gym")
	_check(g.machine_count("gym") == 0, "dopo la perdita le macchine sono 0")
	_check(loc["machine"] == null and (loc["machines"] as Array).is_empty(), "alias null e machines vuoto")
	var g2 = _new_game()
	_unlock(g2, "gym")
	_fixture_warehouse(g2, 2, true)  # fixture: magazzino per le due installazioni (issue #21)
	g2.buy_machine("gym")
	g2.buy_machine("gym")
	var loc2: Dictionary = g2._location("gym")
	loc2["machines"][0]["broken"] = true
	loc2["machines"][1]["broken"] = true
	var st: Dictionary = g2.stall_indicator()
	_check(not bool(st["stuck"]), "tutte le macchine rotte ma cassa sufficiente")
	g2.cash = GameData.REPAIR_COST - 1.0
	var st2: Dictionary = g2.stall_indicator()
	_check(bool(st2["stuck"]), "cassa insufficiente con macchine rotte => stuck")
	_check(is_equal_approx(float(st2["needed"]), GameData.REPAIR_COST), "needed = REPAIR_COST per macchina rotta")


# Prepara le scorte di magazzino senza alterare la cassa del test.
func _fixture_warehouse(game, count: int, add := false) -> void:
	if not GameData.is_expanded_world(game.world_version):
		return  # Il mondo storico compra il distributore in cassa.
	var site: Dictionary = game.hq_sites.get_or_add("hq_centro", game._new_hq(1))
	if add:
		count += int(site["machines"])
	if count > 2 * int(site["level"]):
		site["level"] = ceili(count / 2.0)
	site["machines"] = count
