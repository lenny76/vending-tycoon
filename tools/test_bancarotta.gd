extends SceneTree

# ---------------------------------------------------------------------------
# Test headless della bancarotta (issue #20): la cassa non può andare in
# negativo e le azioni con fondi insufficienti vengono bloccate.
# Issue #21: l'installazione di un distributore non costa cassa (si installa
# dal magazzino della sede); l'azione con cassa del flusso resta
# manage_warehouse("buy") (-250) nella Sede.
# Eseguire con:
#   godot --headless --path . -s tools/test_bancarotta.gd
# ---------------------------------------------------------------------------

var _failures := 0
var _instances: Array = []
var _save_path := ""


func _init() -> void:
	_save_path = "user://test_bancarotta_%d.json" % OS.get_process_id()
	SaveSystem.save_path = _save_path
	_cleanup_files()
	_test_fondi_insufficienti()
	_test_giorno_con_debiti_soppressi()
	_test_cassa_never_negative()
	_test_bancarotta_a_zero()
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


# --- 1. Azioni con fondi insufficienti ---------------------------------------

func _test_fondi_insufficienti() -> void:
	print("-- Fondi insufficienti: azioni bloccate, cassa invariata --")
	var g = _new_game()
	_unlock(g, "park")
	# Issue #21: buy_machine non tocca la cassa; l'unico addebito del flusso
	# è l'acquisto del distributore per il magazzino (manage_warehouse "buy").
	# Fixture: sede hq_centro posseduta (il test non verifica il suo costo).
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	g.cash = 10.0
	_check(g.manage_warehouse("hq_centro", "buy") == false, "manage_warehouse buy rifiutato con cassa 10")
	_check(g.cash == 10.0, "cassa invariata (10)")
	_check(g._hq_resource_total("machines") == 0, "magazzino invariato")

	g.cash = GameData.STARTING_CASH
	_check(g.manage_warehouse("hq_centro", "buy") == true, "manage_warehouse buy ok (cassa 1200)")
	_check(is_equal_approx(g.cash, 950.0), "cassa 950 dopo l'acquisto (-250)")
	_check(g._hq_resource_total("machines") == 1, "distributore pronto in magazzino")
	# Installazione dal magazzino: nessun altro addebito in cassa.
	var cash_before_install: float = g.cash
	_check(g.buy_machine("park") == true, "buy_machine ok dal magazzino senza addebito")
	_check(is_equal_approx(g.cash, cash_before_install), "cassa invariata all'installazione")
	var loc: Dictionary = g._location("park")
	var slot: int = 0
	# Rifornimento: costo = (capacita - scorte) * 0.25 = 80 * 0.25 = 20
	g.cash = 5.0
	g.restock("park", slot)
	_check(g.cash == 5.0, "restock rifiutato, cassa invariata (5)")
	_check(int(loc["machines"][slot]["stock"]) == 0, "stock invariato")

	# Riparazione: REPAIR_COST = 40 > 5
	loc["machines"][slot]["broken"] = true
	g.cash = 5.0
	g.repair("park", slot)
	_check(g.cash == 5.0, "repair rifiutato, cassa invariata (5)")
	_check(bool(loc["machines"][slot]["broken"]), "macchina ancora rotta")

	# Accordo privato con patto > cassa (office patto = 450)
	_unlock(g, "office")
	var loc_office: Dictionary = g._location("office")
	var patto: float = float(loc_office["patto"])
	g.cash = patto - 1.0
	g.sign_agreement("office")
	_check(g.cash == patto - 1.0, "sign_agreement rifiutato, cassa invariata")


# --- 2. Giorno con debiti (canoni/sede) sospesi ------------------------------

func _test_giorno_con_debiti_soppressi() -> void:
	print("-- Giorno con debiti sospesi: nessun addebito che azzera la cassa --")
	var g = _new_game()
	_unlock(g, "park")
	# La concessione attiva di park ha un canone > 0; con cassa a zero il
	# giorno non può pagarlo e la cassa resta a zero (mai negativa).
	g.cash = 0.0
	g.advance_day()
	_check(g.cash >= 0.0, "cassa non negativa con debiti sospesi")
	_check(g.cash == 0.0, "cassa resta a zero (debito non applicato)")
	# Issue #60: il riepilogo non riporta debiti non addebitati.
	_check(_log_has(g, "canoni €0.00"), "riepilogo: canoni a zero (debito soppresso)")
	_check(_log_has(g, "variazione +0.00"), "riepilogo: variazione +0.00 (debito soppresso)")
	_check(_log_has(g, "saldo €0.00"), "riepilogo: saldo a zero")
	# Issue #60: canone pubblico > cassa: il giorno non genera una
	# variazione negativa per un debito che non è stato pagato.
	var g2 = _new_game()
	_unlock(g2, "park")
	g2.cash = 1.0
	g2.advance_day()
	_check(is_equal_approx(g2.cash, 1.0), "cassa 1.0 invariata (canone non pagabile)")
	_check(_log_has(g2, "canoni €0.00"), "riepilogo: canoni €0.00 (debito soppresso)")
	_check(_log_has(g2, "variazione +0.00"), "riepilogo: variazione +0.00 con canone > cassa")
	_check(_log_has(g2, "saldo €1.00"), "riepilogo: saldo €1.00")
	_check(not bool(g2.is_bankrupt()), "nessuna bancarotta con cassa 1.0 > 0")


# --- 3. La cassa resta non negativa in una sequenza normale ----------------

func _test_cassa_never_negative() -> void:
	print("-- Sequenza normale: cassa sempre >= 0 --")
	var g = _new_game()
	_unlock(g, "park")
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	_check(g.buy_machine("park") == true, "macchina installata dal magazzino")
	g.restock("park", 0)
	for i in range(5):
		g.advance_day()
		if g.cash < 0.0:
			_check(false, "cassa negativa dopo giorno %d" % (i + 1))
			return
	_check(g.cash >= 0.0, "cassa non negativa dopo 5 giorni")
	_check(not g.is_bankrupt(), "nessuna bancarotta con cassa sufficiente")


# --- 4. Cassa a zero: bancarotta dichiarata -------------------------------

func _test_bancarotta_a_zero() -> void:
	print("-- Cassa a zero: bancarotta --")
	var g = _new_game()
	g.cash = 0.0
	var day_before: int = int(g.day)
	g.advance_day()
	_check(int(g.day) == day_before + 1, "giorno avanza anche con cassa a zero")
	_check(g.cash >= 0.0, "cassa resta a zero (mai negativa)")
	_check(bool(g.is_bankrupt()), "bancarotta dichiarata con cassa a zero")
	var day_after: int = int(g.day)
	g.advance_day()
	_check(int(g.day) == day_after, "giorno non avanza dopo la bancarotta")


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
