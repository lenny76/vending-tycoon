extends SceneTree

# ---------------------------------------------------------------------------
# Test headless dei tecnici (issue #25): assunzione/congedo con limiti del
# lotto sede, stipendio nel costo sede, riparazione automatica di UNA
# macchina guasta per tecnico al giorno (mai cassa negativa), azzeramento
# alla vendita della sede, persistenza nello snapshot.
# Eseguire con:
#   godot --headless --path . -s tools/test_tecnico.gd
# ---------------------------------------------------------------------------

var _failures := 0
var _instances: Array = []
var _save_path := ""


func _init() -> void:
	_save_path = "user://test_tecnico_%d.json" % OS.get_process_id()
	SaveSystem.save_path = _save_path
	_cleanup_files()
	_test_default_senza_tecnici()
	_test_assunzione_congedo()
	_test_riparazione_automatica()
	_test_un_tecnico_un_giorno()
	_test_bancarotta_riparazione_saltata()
	_test_snapshot()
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


# --- 1. Default: nessun tecnico, riparazione solo manuale -------------------

func _test_default_senza_tecnici() -> void:
	print("-- Default: nessun tecnico, riparazione manuale --")
	var g = _new_game()
	_check(g._hq_resource_total("technicians") == 0, "partita fresca: nessun tecnico")
	_unlock(g, "gym")
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("gym")
	g.restock("gym", 0)
	var loc: Dictionary = g._location("gym")
	loc["machines"][0]["broken"] = true
	var cash: float = g.cash
	g.advance_day()
	_check(bool(loc["machines"][0]["broken"]), "senza tecnici la macchina resta rotta")
	_check(is_equal_approx(g.cash, cash - g.hq_daily_cost()) and g.accounting_summary()["maintenance"] == 0.0,
		"nessun addebito di riparazione senza tecnici")
	# Riparazione manuale invariata.
	g.repair("gym", 0)
	_check(not bool(loc["machines"][0]["broken"]) and float(loc["machines"][0]["condition"]) == 100.0,
		"repair manuale sempre disponibile")


# --- 2. Assunzione e congedo --------------------------------------------------

func _test_assunzione_congedo() -> void:
	print("-- Assunzione e congedo tecnici --")
	var g = _new_game()
	# Senza sede: nessuna azione possibile.
	_check(g.manage_hq("hq_centro", "hire_tech") == false, "senza sede: hire_tech rifiutato")
	_check(g.manage_hq("hq_centro", "dismiss_tech") == false, "senza sede: dismiss_tech rifiutato")
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))  # fixture: sede posseduta (posto: 1 tecnico)
	_check(g.manage_hq("hq_centro", "hire_tech", true) == true, "preview hire_tech ok")
	_check(g._hq_resource_total("technicians") == 0 and g.cash == GameData.STARTING_CASH, "preview: nessuno stato modificato")
	# Fondi insufficienti: rifiuto senza addebiti.
	g.cash = GameData.TECHNICIAN_HIRE_COST - 1.0
	_check(g.manage_hq("hq_centro", "hire_tech") == false, "cassa insufficiente: hire_tech rifiutato")
	_check(is_equal_approx(g.cash, GameData.TECHNICIAN_HIRE_COST - 1.0), "cassa invariata a fondi insufficienti")
	g.cash = GameData.STARTING_CASH
	_check(g.manage_hq("hq_centro", "hire_tech") == true, "hire_tech riuscito")
	_check(g._hq_resource_total("technicians") == 1, "tecnico assunto")
	_check(is_equal_approx(g.cash, GameData.STARTING_CASH - GameData.TECHNICIAN_HIRE_COST),
		"cassa ridotta del costo di assunzione")
	# Limite del lotto: hq_centro ha 1 posto.
	_check(g.manage_hq("hq_centro", "hire_tech") == false, "secondo tecnico rifiutato (lotto pieno)")
	_check(g._hq_resource_total("technicians") == 1, "numero tecnici invariato al limite")
	# Wage nel costo sede: upkeep 6 + tecnico 18 (niente veicoli/operatori).
	_check(is_equal_approx(g.hq_daily_cost(), GameData.hq_upkeep(1) + GameData.TECHNICIAN_WAGE),
		"hq_daily_cost include il wage del tecnico (%.2f)" % g.hq_daily_cost())
	# Congedo senza tecnici: rifiuto.
	var g2 = _new_game()
	g2.hq_sites.get_or_add("hq_centro", g2._new_hq(1))
	_check(g2.manage_hq("hq_centro", "dismiss_tech") == false, "dismiss_tech senza tecnici rifiutato")
	# Congedo senza rimborso.
	var cash_before: float = g.cash
	_check(g.manage_hq("hq_centro", "dismiss_tech") == true, "dismiss_tech riuscito")
	_check(g._hq_resource_total("technicians") == 0, "tecnico cedato")
	_check(is_equal_approx(g.cash, cash_before), "congedo senza rimborso")
	# Vendita sede: tecnici azzerati.
	g.hq_sites["hq_centro"]["technicians"] = 1
	_check(g.sell_hq("hq_centro") == true, "sede venduta")
	_check(g._hq_resource_total("technicians") == 0, "vendita sede: tecnici azzerati")


# --- 3. Riparazione automatica e rivendita il giorno dopo -------------------

func _test_riparazione_automatica() -> void:
	print("-- Riparazione automatica e rivendita --")
	var g = _new_game()
	_unlock(g, "gym")
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("gym")
	g.restock("gym", 0)
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))  # fixture: sede con 1 posto tecnico
	g.hq_sites["hq_centro"]["technicians"] = 1
	var loc: Dictionary = g._location("gym")
	loc["machines"][0]["broken"] = true
	var cash: float = g.cash
	var hq_cost: float = g.hq_daily_cost()  # 27: upkeep + wage del tecnico
	g.advance_day()
	_check(not bool(loc["machines"][0]["broken"]), "macchina rotta riparata dal tecnico")
	_check(float(loc["machines"][0]["condition"]) == 100.0, "condizione ripristinata a 100")
	_check(is_equal_approx(g.cash, cash - hq_cost - GameData.REPAIR_COST),
		"cassa = precedente - costi sede - REPAIR_COST")
	var fin: Dictionary = g.location_finances("gym")
	_check(float(fin["maintenance"]) >= GameData.REPAIR_COST, "costo conteggiato in maintenance della locazione")
	_check(_log_has(g, "Tecnico: macchina riparata"), "log della riparazione automatica")
	# Issue #60: il riepilogo del giorno riporta le riparazioni dei tecnici
	# e la variazione è netta anche del loro costo.
	_check(_log_has(g, "riparazioni €%.2f" % GameData.REPAIR_COST),
		"riepilogo: voce «riparazioni €40.00»")
	_check(_log_has(g, "variazione %+.2f" % (-hq_cost - GameData.REPAIR_COST)),
		"riepilogo: variazione netta delle riparazioni (%+.2f)" % (-hq_cost - GameData.REPAIR_COST))
	# Il giorno dopo la macchina è di nuovo operativa: vende (lo stock cala).
	g.advance_day()
	_check(int(loc["machines"][0]["stock"]) < GameData.MACHINE_CAPACITY,
		"giorno dopo: la macchina riparata vende di nuovo")
	_check(not bool(loc["machines"][0]["broken"]), "macchina ancora operativa")
	# Senza tecnici il giorno non ripara nulla.
	var g2 = _new_game()
	_unlock(g2, "gym")
	_fixture_warehouse(g2, 1, true)
	g2.buy_machine("gym")
	g2.hq_sites.get_or_add("hq_centro", g2._new_hq(1))
	g2.hq_sites["hq_centro"]["technicians"] = 0
	var loc2: Dictionary = g2._location("gym")
	loc2["machines"][0]["broken"] = true
	g2.advance_day()
	_check(bool(loc2["machines"][0]["broken"]), "nessun tecnico: nessuna riparazione automatica")


# --- 4. Un tecnico ripara una macchina al giorno ------------------------------

func _test_un_tecnico_un_giorno() -> void:
	print("-- Un tecnico, una macchina al giorno --")
	var g = _new_game()
	_unlock(g, "station")   # locazione pubblica: canone giornaliero
	_unlock(g, "gym")       # privata: nessun canone
	_fixture_warehouse(g, 2, true)  # fixture: magazzini per le due installazioni
	g.buy_machine("station")
	g.buy_machine("gym")
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	g.hq_sites["hq_centro"]["technicians"] = 1
	var loc_station: Dictionary = g._location("station")
	var loc_gym: Dictionary = g._location("gym")
	loc_station["machines"][0]["broken"] = true
	loc_gym["machines"][0]["broken"] = true
	g.cash = 500.0
	g.advance_day()
	# Ordine delle locazioni: station prima di gym => il tecnico ripara station.
	_check(not bool(loc_station["machines"][0]["broken"]), "tecnico: ripara la prima macchina rotta (station)")
	_check(bool(loc_gym["machines"][0]["broken"]), "tecnico: la seconda resta rotta (1 riparazione al giorno)")
	# Il giorno successivo lo stesso tecnico ripara la macchina rimasta rotta.
	g.advance_day()
	_check(not bool(loc_gym["machines"][0]["broken"]), "giorno dopo: la seconda macchina viene riparata")


# --- 5. Bancarotta: riparazione saltata, cassa mai negativa -------------------

func _test_bancarotta_riparazione_saltata() -> void:
	print("-- Bancarotta: riparazione saltata --")
	var g = _new_game()
	_unlock(g, "gym")  # privata: nessun canone, solo i costi sede
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("gym")
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	g.hq_sites["hq_centro"]["technicians"] = 1
	var loc: Dictionary = g._location("gym")
	loc["machines"][0]["broken"] = true
	# Cassa 30: i costi sede (6 + 18 = 24) sono pagabili, ma restano 6 < 40
	# (REPAIR_COST): la riparazione viene saltata, la cassa non va in negativo.
	g.cash = 30.0
	g.advance_day()
	_check(is_equal_approx(g.cash, 6.0), "cassa 30 - 24 (sede) = 6 dopo il giorno")
	_check(g.cash >= 0.0, "cassa mai negativa")
	_check(bool(loc["machines"][0]["broken"]), "riparazione saltata a fondi insufficienti")
	_check(_log_has(g, "Fondi insufficienti per la riparazione automatica del tecnico"),
		"log della riparazione saltata")
	_check(not bool(g.is_bankrupt()), "non bancarotta con cassa 6 > 0")


# --- 6. Snapshot: persistenza e validazione -----------------------------------

func _test_snapshot() -> void:
	print("-- Snapshot tecnici --")
	var g = _new_game()
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	g.hq_sites["hq_centro"]["technicians"] = 1
	var snap: Dictionary = g._build_snapshot()
	_check(int(snap["hq_sites"][0]["technicians"]) == 1,
		"snapshot persiste i tecnici della singola sede")
	SaveSystem.write_snapshot(snap)
	var res: Error = g.load_saved_game()
	_check(res == OK, "round-trip snapshot con tecnico")
	_check(g._hq_resource_total("technicians") == 1, "tecnico ripristinato dal caricamento")
	# Oltre i posti del lotto: rifiutato.
	var bad: Dictionary = snap.duplicate(true)
	bad["hq_sites"][0]["technicians"] = 2
	_check(SaveSystem.validate_snapshot(bad) == ERR_FILE_CORRUPT, "tecnico oltre il lotto rifiutato")
	var bad_neg: Dictionary = snap.duplicate(true)
	bad_neg["hq_sites"][0]["technicians"] = -1
	_check(SaveSystem.validate_snapshot(bad_neg) == ERR_FILE_CORRUPT, "tecnico negativo rifiutato")
	# Senza sede: nessun tecnico possibile.
	var bad_nosite: Dictionary = snap.duplicate(true)
	bad_nosite["schema_version"] = 1
	bad_nosite.erase("hq_sites")
	bad_nosite["hq_technicians"] = 1
	_check(SaveSystem.validate_snapshot(bad_nosite) == ERR_FILE_CORRUPT, "tecnico senza sede rifiutato")
	# Snapshot vecchio senza il campo: valido, caricato con 0 tecnici.
	var legacy: Dictionary = snap.duplicate(true)
	legacy["schema_version"] = 1
	legacy.erase("hq_sites")
	legacy["hq_site_id"] = "hq_centro"
	_check(SaveSystem.validate_snapshot(legacy) == OK, "snapshot senza hq_technicians valido")
	SaveSystem.write_snapshot(legacy)
	var res2: Error = g.load_saved_game()
	_check(res2 == OK, "round-trip snapshot legacy")
	_check(g._hq_resource_total("technicians") == 0, "snapshot legacy: tecnici a 0")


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
