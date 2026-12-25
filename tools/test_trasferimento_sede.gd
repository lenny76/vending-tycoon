extends SceneTree

const State := preload("res://src/core/GameState.gd")
const SOURCE := "hq_periferia"
const DESTINATION := "hq_centro"
const OTHER := "hq_quartiere"
var failures := 0
var signals := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	print(("  OK  " if condition else "  FAIL  ") + label)
	if not condition:
		failures += 1


func _run() -> void:
	var original := SaveSystem.save_path
	SaveSystem.save_path = "user://test_trasferimento_sede_%d.json" % OS.get_process_id()
	var g := State.new()
	g._reset_state()
	g.seed = 55
	g.changed.connect(func() -> void: signals += 1)
	_check(not g.transfer_hq(SOURCE, DESTINATION), "senza sede, nessuna permuta")
	g.cash = 8000.0
	_check(g.buy_hq(SOURCE) and g.upgrade_hq(SOURCE) and g.upgrade_hq(SOURCE), "prepara sede di livello 3")
	_check(g.buy_hq(OTHER) and g.manage_hq(OTHER, "hire_tech"), "seconda sede indipendente")
	for i in range(3):
		_check(g.manage_hq(SOURCE, "buy_van") and g.manage_hq(SOURCE, "hire")
			and g.manage_hq(SOURCE, "hire_tech"), "squadra e tecnico %d" % (i + 1))
	for i in range(6):
		_check(g.manage_warehouse(SOURCE, "buy"), "distributore %d" % (i + 1))
	var gym := g._location("gym")
	g._activate_concession(gym, 30)
	_check(g.buy_machine("gym", SOURCE) and g.set_delivery_priority("gym", "high")
		and g.manage_warehouse(SOURCE, "buy"), "distributore installato e priorità globale")
	var source := g.hq_offer(SOURCE)
	var other := g.hq_offer(OTHER)
	var daily := g.hq_daily_cost()
	g.advance_day()
	var week := g.hq_cost_7d()
	var accounting := g.accounting_summary()
	var before_changes := signals
	g.cash = 53.99
	var before_attempts := g._build_snapshot()
	for pair in [[SOURCE, DESTINATION], [DESTINATION, SOURCE], [SOURCE, SOURCE],
			[SOURCE, "hq_sconosciuto"], [SOURCE, OTHER]]:
		_check(not g.transfer_hq(pair[0], pair[1]), "permuta rifiutata %s → %s a €53,99" % pair)
	_check(g._build_snapshot() == before_attempts and signals == before_changes, "rifiuti senza effetti")
	g.cash = 54.0
	_check(not g.transfer_hq(SOURCE, OTHER) and not g.transfer_hq(SOURCE, SOURCE)
		and not g.transfer_hq(SOURCE, ""), "anche con fondi blocca lotto occupato, uguale o ignoto")
	_check(g.transfer_hq(SOURCE, DESTINATION) and g.cash == 0.0 and signals == before_changes + 1,
		"permuta con cassa esatta: €180 − €126 = €54; una notifica")
	var moved := g.hq_offer(DESTINATION)
	_check(moved["owned"] and moved["level"] == source["level"] and moved["resources"] == source["resources"]
		and moved["resale"] == source["resale"], "stesso livello, furgoni, operatori, tecnici, magazzino e valore")
	_check(not g.hq_offer(SOURCE)["owned"] and g.owned_hq_ids() == [DESTINATION, OTHER]
		and g.hq_offer(OTHER)["resources"] == other["resources"], "origine libera, seconda sede intatta")
	_check(g.hq_daily_cost() == daily and g.hq_cost_7d() == week and g.machine_count("gym") == 1
		and g.delivery_priority("gym") == "high", "costi correnti e storici, distributore e priorità invariati")
	var totals := g.accounting_summary()
	_check(totals["invest_detail"]["invest_hq"] - accounting["invest_detail"]["invest_hq"] == 180.0
		and totals["resale"] - accounting["resale"] == 126.0, "movimenti contabili lordi della permuta")
	var snapshot := g._build_snapshot()
	_check(SaveSystem.validate_snapshot(snapshot) == OK and SaveSystem.write_snapshot(snapshot) == OK, "salva dopo permuta")
	var loaded := State.new()
	_check(loaded.load_saved_game() == OK and loaded._build_snapshot()["hq_sites"] == snapshot["hq_sites"]
		and loaded.hq_offer(DESTINATION)["resources"] == moved["resources"] and loaded.cash == g.cash
		and loaded.machine_count("gym") == 1 and loaded.delivery_priority("gym") == "high",
		"round-trip del lotto, risorse, priorità e distributore")
	loaded.cash = 100.0
	_check(loaded.transfer_hq(DESTINATION, SOURCE) and loaded.cash == 46.0
		and loaded.hq_offer(SOURCE)["level"] == 3, "trasferimento inverso costa ancora €54")
	g.free()
	loaded.free()
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(SaveSystem.save_path + suffix)
	SaveSystem.save_path = original
	print("=== Fine test: %d fallimenti ===" % failures)
	quit(1 if failures else 0)
