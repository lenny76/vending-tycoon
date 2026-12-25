extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del trasferimento sede (issue #44, FASE CORE). Eseguire con:
#   godot --headless --path . -s tools/test_trasferimento_sede.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre (solo core, nessun nodo UI, nessun Main.tscn/CityMap):
#  1. Garage → Quartiere con flotta/personale/tecnici/magazzino/priorità:
#     conguaglio 400 − 126 = 274, cassa −274, nuovo hq_site_id, tutti i
#     contatori e le priorità conservati, distributori installati e
#     concessioni intatti, consuntivo consegne conservato, vecchio lotto
#     libero (owned false, can_buy false finché si possiede l'altro).
#  2. Fondi insufficienti per il conguaglio: can_transfer false,
#     transfer_hq false, stato invariato (no-op atomico); confine esatto.
#  3. Blocco downsize Periferia → Garage con 3 furgoni/3 operatori/3 tecnici/
#     6 distributori: excess corretti (2/3/2/4), transfer_fits false,
#     transfer_hq false, stato invariato (nessuna azione distruttiva);
#     dopo aver ridotto entro i limiti (1/1/1/2) il trasferimento riesce.
#  4. Conguaglio negativo: Periferia → Garage (70% di 480 = 336 > 180 →
#     rimborso +156 in cassa) dopo riduzione entro i limiti: cassa +156,
#     sede = garage, contatori conservati.
#  5. Lotto già posseduto: transfer_hq sulla sede attuale false senza
#     effetti; lotto sconosciuto false; buy_hq resta bloccato possedendo
#     una sede; dopo il trasferimento il vecchio lotto è libero.
#  6. Persistenza: round-trip snapshot (_build_snapshot/_apply_loaded_snapshot)
#     conserva nuova hq_site_id, contatori, cassa, priorità e distributore;
#     il formato snapshot NON cambia (nessun campo nuovo).
#  7. RoutePlanner: layout v2 (MapData, fixture come test_routeplanner) e
#     dopo il trasferimento build_config usa il nuovo depot (id sede nuovo).
#
# Usa un percorso di salvataggio ISOLATO (univoco per run, mai
# user://vending_save.json) e lo ripulisce a fine test: non tocca i dati
# del giocatore. I test NON chiamano start_new_game/save_game: l'autosave
# non viene mai innescato.
# ---------------------------------------------------------------------------

const RoutePlanner := preload("res://src/core/RoutePlanner.gd")
const MapData := preload("res://src/map/MapData.gd")

var _failures := 0
var _instances: Array = []


func _init() -> void:
	print("=== Test trasferimento sede (issue #44, core) ===")
	var base := OS.get_user_data_dir() + "/vt_test_trasferimento_%d" % Time.get_ticks_usec()
	SaveSystem.save_path = base + ".json"
	_cleanup_files()

	_test_offer_campi_base()
	_test_transferimento_garage_quartiere()
	_test_fondi_insufficienti()
	_test_blocco_downsize()
	_test_conguaglio_negativo()
	_test_lotto_gia_posseduto()
	_test_persistenza_snapshot()
	_test_routeplanner_depot()

	_cleanup_files()
	print("=== Fine test: %d fallimenti ===" % _failures)
	for g in _instances:
		g.free()
	quit(1 if _failures > 0 else 0)


# --- 1a. Campi di hq_offer: scenari base ------------------------------------

func _test_offer_campi_base() -> void:
	print("-- Campi trasferimento in hq_offer --")
	# Senza sede: campi di trasferimento inerti (trade_in 0, can_transfer false)
	# ma can_buy vivo (acquisto possibile solo senza sede).
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	var offer: Dictionary = g.hq_offer("hq_quartiere")
	_check(not offer.is_empty(), "lotto noto: offer non vuota")
	_check(float(offer["trade_in"]) == 0.0 and float(offer["transfer_due"]) == 0.0, \
			"senza sede: trade_in e transfer_due a zero")
	_check(not bool(offer["can_transfer"]), "senza sede: can_transfer false")
	_check(bool(offer["can_buy"]), "senza sede: can_buy vivo (prezzo coperto dalla cassa)")
	# Locazione sconosciuta: offer vuota (nessun campo).
	_check(g.hq_offer("hq_sconosciuto").is_empty(), "lotto sconosciuto: offer vuota")


# --- 1. Garage → Quartiere: caso principale ----------------------------------

func _test_transferimento_garage_quartiere() -> void:
	print("-- Trasferimento Garage centrale → Deposito di quartiere --")
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_centro"), "fixture: Garage centrale acquistato (€180)")
	# Fixture: contatori ai limiti del Garage (1 furgone/1 operatore/1 tecnico/
	# 2 distributori) — tutti entro i limiti del Quartiere (2/2/2/4).
	g.hq_vehicles = 1
	g.hq_staff = 1
	g.hq_technicians = 1
	g.hq_machines = 2
	# Fixture: concessione con distributore installato e priorità di consegna.
	_setup_station(g)
	_check(g.set_delivery_priority("station", "high"), "fixture: priorità alta sulla Stazione")
	# Fixture: consuntivo consegne in memoria (deve sopravvivere al trasferimento).
	g.last_delivery_report = {"day": 1, "stops": [], "missed": [], "cost": 0.0}

	# Campi dell'offerta verso il Quartiere (si possiede un'altra sede).
	var offer: Dictionary = g.hq_offer("hq_quartiere")
	_check(is_equal_approx(float(offer["trade_in"]), 126.0), \
			"trade_in = 70%% del lotto attuale = %.2f" % float(offer["trade_in"]))
	_check(is_equal_approx(float(offer["transfer_due"]), 274.0), \
			"conguaglio = 400 − 126 = 274 (transfer_due %.2f)" % float(offer["transfer_due"]))
	var excess: Dictionary = offer["excess"]
	_check(int(excess["vehicles"]) == 0 and int(excess["staff"]) == 0 \
			and int(excess["technicians"]) == 0 and int(excess["machines"]) == 0, \
			"excess tutti a zero verso una sede più capiente")
	_check(bool(offer["transfer_fits"]), "transfer_fits true")
	_check(bool(offer["can_transfer"]), "can_transfer true (cassa copre il conguaglio)")
	_check(not bool(offer["owned"]) and not bool(offer["can_buy"]), \
			"owned false; can_buy resta false possedendo già una sede")

	var cash_before: float = g.cash
	_check(g.transfer_hq("hq_quartiere"), "transfer_hq riuscito")
	_check(is_equal_approx(g.cash, cash_before - 274.0), \
			"cassa −274 (conguaglio): %.2f → %.2f" % [cash_before, g.cash])
	_check(g.hq_site_id == "hq_quartiere", "hq_site_id = nuovo lotto")
	_check(g.hq_vehicles == 1 and g.hq_staff == 1 and g.hq_technicians == 1 and g.hq_machines == 2, \
			"flotta/personale/tecnici/magazzino conservati (1/1/1/2)")
	_check(g.delivery_priority("station") == "high", "priorità di consegna conservata")
	_check(g.last_delivery_report.has("day"), "consuntivo consegne conservato")
	# Distributori installati e concessioni intatti.
	var loc: Dictionary = g._location("station")
	_check(bool(loc["unlocked"]) and bool(loc["concessione"]["attiva"]) \
			and not bool(loc["concessione"]["scaduta"]), "concessione della Stazione intatta")
	_check(g.machine_count("station") == 1, "distributore installato intatto")
	# Il vecchio lotto torna libero: non posseduto, non acquistabile finché si
	# possiede l'altro, ma trasferibile di nuovo (permuta 70% del Quartiere).
	var old_offer: Dictionary = g.hq_offer("hq_centro")
	_check(not bool(old_offer["owned"]), "vecchio lotto non più posseduto")
	_check(not bool(old_offer["can_buy"]), "vecchio lotto non acquistabile (si possiede l'altro)")
	_check(is_equal_approx(float(old_offer["trade_in"]), 280.0) \
			and is_equal_approx(float(old_offer["transfer_due"]), -100.0), \
			"vecchio lotto ri-offerto come permuta: trade_in 280, conguaglio −100")
	# Log chiaro dell'operazione.
	_check(not g.log_lines.is_empty() and String(g.log_lines.back()).find("Sede trasferita") != -1, \
			"log: «Sede trasferita: …» (%s)" % (String(g.log_lines.back()) if not g.log_lines.is_empty() else ""))


# --- 2. Fondi insufficienti per il conguaglio ---------------------------------

func _test_fondi_insufficienti() -> void:
	print("-- Fondi insufficienti per il conguaglio --")
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_centro"), "fixture: Garage centrale acquistato")
	g.cash = 100.0  # fixture: sotto il conguaglio (274)
	var offer: Dictionary = g.hq_offer("hq_quartiere")
	_check(bool(offer["transfer_fits"]), "fits true: il blocco è solo di cassa")
	_check(not bool(offer["can_transfer"]), "can_transfer false con cassa 100 < conguaglio 274")
	# Tentativo: no-op atomico, stato (e log) invariati.
	var site_before: String = g.hq_site_id
	var cash_before: float = g.cash
	var log_before: int = g.log_lines.size()
	_check(not g.transfer_hq("hq_quartiere"), "transfer_hq false con fondi insufficienti")
	_check(g.hq_site_id == site_before and is_equal_approx(g.cash, cash_before) \
			and g.log_lines.size() == log_before, "stato invariato (nessuna modifica, nessun log)")
	# Confine: cassa esatta = conguaglio => trasferibile.
	g.cash = 274.0
	_check(bool(g.hq_offer("hq_quartiere")["can_transfer"]), "cassa = conguaglio esatto => can_transfer true")
	# Rimborso a favore (conguaglio negativo): la cassa è sempre sufficiente.
	g.transfer_hq("hq_quartiere")
	_check(g.hq_site_id == "hq_quartiere" and is_equal_approx(g.cash, 274.0 - 274.0), \
			"conguaglio pagato fino all'ultimo centesimo (cassa %.2f)" % g.cash)


# --- 3. Blocco downsize: Periferia → Garage -----------------------------------

func _test_blocco_downsize() -> void:
	print("-- Blocco downsize: Capannone periferico → Garage centrale --")
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_periferia"), "fixture: Capannone periferico acquistato (€480)")
	# Fixture: al massimo dei limiti periferia (3 furgoni/3 operatori/3 tecnici/
	# 6 distributori in magazzino, issue #48: operatori = furgoni).
	g.hq_vehicles = 3
	g.hq_staff = 3
	g.hq_technicians = 3
	g.hq_machines = 6
	var offer: Dictionary = g.hq_offer("hq_centro")
	var excess: Dictionary = offer["excess"]
	_check(int(excess["vehicles"]) == 2, "excess furgoni = 3 − 1 = 2")
	_check(int(excess["staff"]) == 2, "excess operatori = 3 − 1 = 2")
	_check(int(excess["technicians"]) == 2, "excess tecnici = 3 − 1 = 2")
	_check(int(excess["machines"]) == 4, "excess distributori = 6 − 2 = 4")
	_check(not bool(offer["transfer_fits"]), "transfer_fits false verso sede più piccola")
	_check(not bool(offer["can_transfer"]), "can_transfer false (downsize bloccato)")
	# Tentativo: no-op atomico, nessuna riduzione automatica.
	var site_before: String = g.hq_site_id
	var cash_before: float = g.cash
	var log_before: int = g.log_lines.size()
	_check(not g.transfer_hq("hq_centro"), "transfer_hq false con eccedenze")
	_check(g.hq_site_id == site_before and is_equal_approx(g.cash, cash_before) \
			and g.log_lines.size() == log_before, "stato invariato (nessuna modifica)")
	_check(g.hq_vehicles == 3 and g.hq_staff == 3 and g.hq_technicians == 3 and g.hq_machines == 6, \
			"nessuna azione distruttiva automatica (3/3/3/6 intatti)")
	# Dopo aver ridotto entro i limiti del Garage (1/1/1/2) il trasferimento riesce.
	g.hq_vehicles = 1
	g.hq_staff = 1
	g.hq_technicians = 1
	g.hq_machines = 2
	_check(bool(g.hq_offer("hq_centro")["transfer_fits"]), "ridotto entro i limiti: transfer_fits true")
	_check(g.transfer_hq("hq_centro"), "trasferimento riuscito dopo la riduzione")
	_check(g.hq_site_id == "hq_centro", "sede = Garage centrale")
	_check(g.hq_vehicles == 1 and g.hq_staff == 1 and g.hq_technicians == 1 and g.hq_machines == 2, \
			"contatori ridotti conservati (1/1/1/2)")


# --- 4. Conguaglio negativo: rimborso a favore ---------------------------------

func _test_conguaglio_negativo() -> void:
	print("-- Conguaglio negativo: Periferia → Garage (rimborso +156) --")
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_periferia"), "fixture: Capannone periferico acquistato")
	# Fixture: al massimo dei limiti periferia, poi riduzione entro i limiti
	# del Garage (come nella vita reale: il modal elenca cosa ridurre).
	g.hq_vehicles = 3
	g.hq_staff = 3
	g.hq_technicians = 3
	g.hq_machines = 6
	_setup_station(g)
	g.set_delivery_priority("station", "high")
	# Il rimborso da solo non sblocca il downsize: le eccedenze bloccano comunque.
	_check(not bool(g.hq_offer("hq_centro")["can_transfer"]), \
			"rimborso atteso ma can_transfer false: le eccedenze bloccano lo stesso")
	g.hq_vehicles = 1
	g.hq_staff = 1
	g.hq_technicians = 1
	g.hq_machines = 2
	var offer: Dictionary = g.hq_offer("hq_centro")
	_check(is_equal_approx(float(offer["trade_in"]), 336.0), \
			"permuta lotto periferia = 70%% di 480 = 336 (trade_in %.2f)" % float(offer["trade_in"]))
	_check(is_equal_approx(float(offer["transfer_due"]), -156.0), \
			"conguaglio negativo: 180 − 336 = −156 (transfer_due %.2f)" % float(offer["transfer_due"]))
	_check(bool(offer["can_transfer"]), "rimborso a favore: cassa sempre sufficiente")
	var cash_before: float = g.cash
	_check(g.transfer_hq("hq_centro"), "trasferimento Periferia → Garage riuscito")
	_check(is_equal_approx(g.cash, cash_before + 156.0), \
			"cassa +156 (rimborso): %.2f → %.2f" % [cash_before, g.cash])
	_check(g.hq_site_id == "hq_centro", "sede = Garage centrale")
	_check(g.hq_vehicles == 1 and g.hq_staff == 1 and g.hq_technicians == 1 and g.hq_machines == 2, \
			"contatori conservati (1/1/1/2)")
	_check(g.delivery_priority("station") == "high", "priorità di consegna conservata")
	_check(not g.log_lines.is_empty() and String(g.log_lines.back()).find("rimborso") != -1, \
			"log: «rimborso €…» (%s)" % (String(g.log_lines.back()) if not g.log_lines.is_empty() else ""))


# --- 5. Lotto già posseduto / sconosciuto; buy_hq invariato ---------------------

func _test_lotto_gia_posseduto() -> void:
	print("-- Lotto già posseduto, lotto sconosciuto, buy_hq invariato --")
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_centro"), "fixture: Garage centrale acquistato")
	g.cash = 1000.0  # fixture: fondi sufficienti per qualsiasi conguaglio
	# Il lotto attuale non è trasferibile (già posseduto).
	var offer: Dictionary = g.hq_offer("hq_centro")
	_check(bool(offer["owned"]), "fixture: si possiede il lotto")
	_check(float(offer["trade_in"]) == 0.0, "trade_in 0 sul lotto posseduto")
	_check(not bool(offer["can_transfer"]), "can_transfer false sul lotto già posseduto")
	var site_before: String = g.hq_site_id
	var cash_before: float = g.cash
	var log_before: int = g.log_lines.size()
	_check(not g.transfer_hq("hq_centro"), "transfer_hq sulla sede attuale => false")
	_check(not g.transfer_hq("hq_sconosciuto"), "transfer_hq su lotto sconosciuto => false")
	_check(g.hq_site_id == site_before and is_equal_approx(g.cash, cash_before) \
			and g.log_lines.size() == log_before, "nessun effetto (no-op atomico)")
	# buy_hq resta possibile SOLO senza sede.
	_check(not g.buy_hq("hq_periferia"), "buy_hq bloccato possedendo già una sede")
	_check(g.hq_site_id == "hq_centro" and is_equal_approx(g.cash, cash_before), \
			"buy_hq rifiutato: stato invariato")
	# Trasferimento a Quartiere (contatori a zero: sempre entro i limiti).
	_check(g.transfer_hq("hq_quartiere"), "trasferimento a Quartiere riuscito")
	var old_offer: Dictionary = g.hq_offer("hq_centro")
	_check(not bool(old_offer["owned"]), "vecchio lotto libero dopo il trasferimento")
	_check(not bool(old_offer["can_buy"]), "vecchio lotto non acquistabile finché si possiede l'altro")


# --- 6. Persistenza: round-trip snapshot ----------------------------------------

func _test_persistenza_snapshot() -> void:
	print("-- Persistenza: round-trip snapshot --")
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_centro"), "fixture: Garage centrale acquistato")
	_setup_station(g)
	g.set_delivery_priority("station", "high")
	g.hq_vehicles = 1
	g.hq_staff = 1
	g.hq_technicians = 1
	g.hq_machines = 2
	_check(g.transfer_hq("hq_quartiere"), "fixture: trasferimento eseguito")
	var snap: Dictionary = g._build_snapshot()
	# Il formato snapshot NON cambia: nessun campo nuovo di trasferimento.
	_check(not snap.has("trade_in") and not snap.has("transfer_due") and not snap.has("excess") \
			and not snap.has("transfer_fits") and not snap.has("can_transfer"), \
			"formato snapshot invariato (nessun campo nuovo)")
	var g2 = _new_game()
	g2._apply_loaded_snapshot(snap)
	_check(g2.hq_site_id == "hq_quartiere", "round-trip: nuova hq_site_id preservata")
	_check(g2.hq_vehicles == 1 and g2.hq_staff == 1 and g2.hq_technicians == 1 and g2.hq_machines == 2, \
			"round-trip: contatori conservati (1/1/1/2)")
	_check(is_equal_approx(g2.cash, g.cash), "round-trip: cassa preservata (%.2f)" % g2.cash)
	_check(g2.delivery_priority("station") == "high", "round-trip: priorità preservata")
	_check(g2.machine_count("station") == 1, "round-trip: distributore installato intatto")
	_check(g2.world_version == GameData.CURRENT_WORLD, "round-trip: world_version preservato")


# --- 7. RoutePlanner: il depot segue la nuova sede ------------------------------

func _test_routeplanner_depot() -> void:
	print("-- RoutePlanner: depot nuovo dopo il trasferimento --")
	# Fixture layout v2 (geometria fissa, come tools/test_routeplanner.gd):
	# contiene i tre lotti sede di GameData.HQ_SITES.
	var layout: Dictionary = MapData.generate_layout(12345, 2)
	var g = _new_game()
	g.world_version = GameData.CURRENT_WORLD
	_check(g.buy_hq("hq_centro"), "fixture: Garage centrale acquistato")
	_setup_station(g)
	var config_before: Dictionary = RoutePlanner.build_config(layout, g)
	_check(not config_before.has("error"), "config base senza errore (%s)" % str(config_before.get("error", "")))
	_check(String(config_before.get("depot", "")) == "hq_centro", "depot iniziale = hq_centro")
	# Trasferimento (contatori a zero: sempre entro i limiti del Quartiere).
	_check(g.transfer_hq("hq_quartiere"), "trasferimento Garage → Quartiere riuscito")
	var config_after: Dictionary = RoutePlanner.build_config(layout, g)
	_check(not config_after.has("error"), "config dopo trasferimento senza errore (%s)" % str(config_after.get("error", "")))
	_check(String(config_after.get("depot", "")) == "hq_quartiere", \
			"dopo il trasferimento il depot è il nuovo lotto (hq_quartiere)")
	_check((config_after.get("points", {}) as Dictionary).has("hq_quartiere"), \
			"points contiene il nuovo depot")
	_check(String(config_after.get("depot", "")).find("hq_centro") == -1, \
			"il vecchio depot non è più usato")
	# Carico di default = capacità veicoli della NUOVA sede (2 furgoni × 160).
	_check(int(config_after.get("load", 0)) == 2 * GameData.VEHICLE_CAPACITY, \
			"load default = capacità veicoli del nuovo lotto")


# --- Helper --------------------------------------------------------------------

# Fixture: concessione della Stazione con un distributore installato (macchina
# non rotta, scorte e prezzo validi): rende la locazione servibile per
# RoutePlanner e permite la priorità di consegna.
func _setup_station(g) -> void:
	var loc: Dictionary = g._location("station")
	loc["unlocked"] = true
	loc["concessione"]["attiva"] = true
	loc["concessione"]["scaduta"] = false
	loc["concessione"]["scade_al"] = 30
	loc["machines"] = [{
		"product_id": "coffee",
		"stock": 10,
		"price": 2.0,
		"condition": 100.0,
		"broken": false,
	}]
	g._sync_machine_alias(loc)


func _new_game():
	var g = load("res://src/core/GameState.gd").new()
	g.call("_ready")
	_instances.append(g)
	return g


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  " + msg)
	else:
		_failures += 1
		print("  FAIL " + msg)
		push_error(msg)


func _cleanup_files() -> void:
	for p in [SaveSystem.save_path, SaveSystem.save_path + ".bak", SaveSystem.save_path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
