extends SceneTree

# ---------------------------------------------------------------------------
# Test headless dell'economia v0.3.0. Eseguire con:
#   godot --headless --path . -s tools/test_economia.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre:
#  1. Due aperture sostenibili — Stazione (bando pubblico) e Palestra
#     (patto privato più basso dell'Ufficio) — con simulazione deterministica
#     di 30 giorni. Riporta parametri, cassa e giorni possibili per la
#     seconda macchina.
#  2. Finestra mobile degli ultimi 7 giorni per locazione
#     (game.location_finances): solo costi operativi (rifornimenti e
#     riparazioni al giorno della transazione, canoni giornalieri);
#     acquisto distributori, patti e rinnovi sono esclusi dal margine.
#  3. Determinismo: due run identici producono risultati identici (il
#     rischio guasto è seeded per (giorno, locazione), niente randf globale).
#  4. Compatibilità salvataggi: campo opzionale "finanze" validato prima di
#     applicare; snapshot v1 senza campo restano caricabili; il round-trip
#     preserva lo storico.
#  5. Indicatore di stallo ("cassa senza operazioni"): proposta v0.3 di
#     sola lettura, senza modifiche a win/loss.
#  6. Previsione di domanda (forecast_for_product, v0.6.0): stima pura e
#     deterministica della domanda per prodotto/locazione, con macchina
#     nuova e prezzo di listino; zeri per input sconosciuti.
#  7. Delta di reputazione della simulazione (v0.6.0): sold-out e nessuna
#     vendita applicano le costanti GameData.REP_SOLD_OUT_BONUS e
#     REP_NOSALE_PENALTY (nessun delta hardcoded nel test).
#
# Usa un percorso di salvataggio ISOLATO (univoco per run, mai
# user://vending_save.json) e lo ripulisce a fine test: non tocca i dati
# del giocatore.
#
# Nota (issue #21): i distributori si istallano nelle locazioni SOLO dal
# magazzino della sede (nessun addebito in cassa all'installazione). Gli
# scenari di apertura usano il flusso reale (acquisto sede hq_centro +
# distributore al magazzino via manage_warehouse); gli altri fixture
# preparano direttamente hq_machines (la sede non è richiesta da
# buy_machine e la cassa del test non dipende dall'acquisto della sede).
# ---------------------------------------------------------------------------

# Margine prudenziale della politica di apertura: la seconda macchina viene
# aperta quando la cassa copre il costo pieno + questo buffer, così i costi
# operativi dei giorni successivi non lascino il giocatore senza fondi.
const GYM_BUFFER := 150.0

var _failures := 0
var _instances: Array = []
var _base := ""


func _init() -> void:
	print("=== Test economia v0.3.0 ===")
	_base = OS.get_user_data_dir() + "/vt_test_economia_%d" % Time.get_ticks_usec()
	SaveSystem.save_path = _base + ".json"
	_cleanup_files()

	_report_parametri()
	_test_stazione_sola()
	_test_stazione_palestra()
	_test_palestra_come_prima_apertura()
	_test_finestre_mobili()
	_test_guasto_deterministico()
	_test_indicatore_stallo()
	_test_previsione_domanda()
	_test_delta_reputazione()
	_test_compatibilita_salvataggio()

	_cleanup_files()
	print("=== Fine test: %d fallimenti ===" % _failures)
	for g in _instances:
		g.free()
	quit(1 if _failures > 0 else 0)


# --- Rapporto parametri -------------------------------------------------------

func _report_parametri() -> void:
	print("-- Parametri (GameData: dati statici di bilanciamento) --")
	print("  Distributore: costo €%.2f · capacità %d · tetto vendite/giorno %d · riparazione €%.2f" \
			% [GameData.MACHINE_COST, GameData.MACHINE_CAPACITY, GameData.MACHINE_DAILY_CAP, GameData.REPAIR_COST])
	for loc in GameData.LOCATIONS:
		var lid := String(loc["id"])
		if lid != "station" and lid != "gym":
			continue
		if String(loc["tipo"]) == "pubblico":
			print("  %s (pubblico): transito %d · canone base €%.2f/giorno · durata %d gg · rep min %d · preferiti: %s" \
					% [loc["name"], int(loc["traffic"]), float(loc.get("canone", 0.0)), \
					   int(loc["durata"]), int(loc["rep_min"]), _names(loc["preferiti"])])
		else:
			print("  %s (privato): transito %d · patto una tantum €%.2f · durata %d gg · preferiti: %s" \
					% [loc["name"], int(loc["traffic"]), float(loc["patto"]), \
					   int(loc["durata"]), _names(loc["preferiti"])])
	for pid in ["coffee", "energy"]:
		var p := GameData.product_by_id(pid)
		print("  %s: costo €%.2f · listino €%.2f · appeal %.1f" \
				% [p["name"], float(p["cost"]), float(p["price"]), float(p["appeal"])])
	print("  Bilanciamento: conversione %.0f%% · elasticità %.1f · usura %.2f/giorno + %.2f/vendita · preferiti +%.0f%% · grazia %d gg · rinnovi: pubblico = %d canoni, privato = %.0f%% del patto" \
			% [GameData.CONVERSION * 100.0, GameData.ELASTICITY, GameData.WEAR_PER_DAY, \
			   GameData.WEAR_PER_SALE, (GameData.PREFERRED_BONUS - 1.0) * 100.0, \
			   GameData.GRACE_DAYS, GameData.RENEW_PUBLIC_RENTS, GameData.RENEW_PRIVATE_FRAC * 100.0])


# --- Scenario A: Stazione sola ------------------------------------------------

func _test_stazione_sola() -> void:
	print("-- Scenario A: Stazione sola (simulazione deterministica 30 giorni) --")
	var res := _sim_stazione_sola()
	var res2 := _sim_stazione_sola()  # secondo run: deve coincidere (determinismo)
	var coffee := GameData.product_by_id("coffee")

	_check(is_equal_approx(float(res["cash_at"][1]), \
			GameData.STARTING_CASH - GameData.HQ_LOT_PRICE \
			- GameData.MACHINE_COST - float(res["canone"]) \
			- GameData.MACHINE_CAPACITY * float(coffee["cost"])), \
			"giorno 1: cassa = 1200 - sede €%.0f - distributore al magazzino €%.0f - canone €%.2f - rifornimento caffè" \
			% [GameData.HQ_LOT_PRICE, GameData.MACHINE_COST, float(res["canone"])])
	_check(float(res["min_cash"]) >= 0.0, "cassa mai negativa (min €%.2f)" % float(res["min_cash"]))
	# Issue #21: con il ritocco del Garage centrale (€180 e €9/giorno, da
	# GameData.HQ_SITES) la Stazione sola, pur pagando sede + distributore
	# al magazzino, ripaga il capitale iniziale entro i 30 giorni del bando.
	_check(float(res["cash_day30"]) > GameData.STARTING_CASH, \
			"giorno 30: cassa €%.2f > capitale iniziale €%.0f (dopo sede e magazzino)" \
			% [float(res["cash_day30"]), GameData.STARTING_CASH])
	var f: Dictionary = res["finances"]
	_check(float(f["revenue"]) > 0.0, "finestra 7 gg: incassi €%.2f" % float(f["revenue"]))
	_check(is_equal_approx(float(f["rent"]), float(res["canone"]) * 7.0), \
			"finestra 7 gg: canoni = 7 × €%.2f" % float(res["canone"]))
	_check(float(f["net"]) > 0.0, "finestra 7 gg: margine operativo positivo +€%.2f" % float(f["net"]))
	# Determinismo: due run identici => risultati identici.
	_check(is_equal_approx(float(res2["cash_day30"]), float(res["cash_day30"])), \
			"determinismo: cassa giorno 30 identica al re-run (€%.2f)" % float(res2["cash_day30"]))
	_check(is_equal_approx(float(res2["min_cash"]), float(res["min_cash"])), \
			"determinismo: cassa minima identica al re-run")

	print("  Rapporto scenario A:")
	_report_cassa(res)
	print("    finestra ultimi 7 giorni: incassi €%.2f · scorte €%.2f · canoni €%.2f · riparazioni €%.2f · margine %+.2f €" \
			% [float(f["revenue"]), float(f["stock_cost"]), float(f["rent"]), float(f["maintenance"]), float(f["net"])])


func _sim_stazione_sola() -> Dictionary:
	var g = _new_game()
	# Issue #21: i distributori si piazzano SOLO dal magazzino della sede.
	# Flusso reale dell'apertura: acquisto sede hq_centro (prezzo da GameData),
	# acquisto del distributore al magazzino (€250), installazione gratuita.
	g.world_version = GameData.CURRENT_WORLD  # abilita la sede nel mondo corrente
	g.buy_hq("hq_centro")
	g.manage_warehouse("hq_centro", "buy")
	var rival: float = g.rival_bid("station")
	g.submit_bid("station", rival)
	g.buy_machine("station")
	g.set_product("station", "coffee")
	g.restock("station")
	var res := {
		"canone": rival,
		"cash_at": {1: g.cash},
		"min_cash": g.cash,
	}
	while g.day < 30:
		g.restock("station")  # politica: rifornimento pieno ogni mattina
		g.advance_day()
		res["cash_at"][g.day] = g.cash
		res["min_cash"] = minf(float(res["min_cash"]), g.cash)
	res["cash_day30"] = g.cash
	res["finances"] = g.location_finances("station")
	return res


# --- Scenario B: Stazione + Palestra ------------------------------------------

func _test_palestra_come_prima_apertura() -> void:
	var g = _new_game()
	g.sign_agreement("gym")
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("gym")
	g.set_product("gym", "energy")
	g.restock("gym")
	var gym: Dictionary = g._location("gym")
	_check(gym["machine"] != null and int(gym["machine"]["stock"]) > 0, \
			"Palestra: prima macchina avviata con il budget iniziale")
	var min_cash: float = g.cash
	var station_day := 0
	while g.day < 30:
		if station_day == 0:
			var offer: float = g.rival_bid("station")
			if g.cash >= offer + GameData.MACHINE_COST + 20.0 + GYM_BUFFER:
				g.submit_bid("station", offer)
				_fixture_warehouse(g, 1, true)  # fixture: magazzino per la seconda macchina
				g.buy_machine("station")
				g.set_product("station", "coffee")
				station_day = g.day
		for id in ["gym", "station"]:
			var machine: Variant = g._location(id)["machine"]
			if machine == null:
				continue
			if machine["broken"]:
				g.repair(id)
			g.restock(id)
		min_cash = minf(min_cash, g.cash)
		g.advance_day()
		min_cash = minf(min_cash, g.cash)
	_check(station_day >= 1, "Palestra: seconda macchina aperta alla Stazione al giorno %d" % station_day)
	_check(min_cash >= 0.0 and g.cash > GameData.STARTING_CASH, \
			"Palestra: minimo €%.2f e cassa al giorno 30 €%.2f" % [min_cash, g.cash])


func _test_stazione_palestra() -> void:
	print("-- Scenario B: Stazione + Palestra (simulazione deterministica 30 giorni) --")
	var res := _sim_stazione_palestra()
	var res2 := _sim_stazione_palestra()  # re-run: determinismo

	var afford: int = int(res["afford_day"])
	var opened: int = int(res["open_day"])
	_check(afford >= 1 and afford <= 30, \
			"seconda macchina POSSIBILE dal giorno %d (cassa ≥ costo pieno €%.2f)" % [afford, float(res["gym_need"])])
	_check(opened >= 1 and opened <= 30 and opened >= afford, \
			"seconda macchina aperta dal giorno %d (politica con buffer prudenziale €%.2f)" % [opened, GYM_BUFFER])
	_check(float(res["min_cash"]) >= 0.0, "cassa mai negativa (min €%.2f)" % float(res["min_cash"]))
	_check(float(res["cash_day30"]) > GameData.STARTING_CASH, \
			"giorno 30: cassa €%.2f > capitale iniziale 600" % float(res["cash_day30"]))
	var fs: Dictionary = res["finances_station"]
	var fg: Dictionary = res["finances_gym"]
	_check(float(fs["net"]) > 0.0, "Stazione finestra 7 gg: margine positivo +€%.2f" % float(fs["net"]))
	_check(float(fg["net"]) > 0.0, "Palestra finestra 7 gg: margine positivo +€%.2f" % float(fg["net"]))
	_check(is_equal_approx(float(fg["rent"]), 0.0), "Palestra privata: nessun canone nella finestra")
	_check(is_equal_approx(float(fs["rent"]), float(res["canone"]) * 7.0), \
			"Stazione finestra 7 gg: canoni = 7 × €%.2f" % float(res["canone"]))
	# Determinismo.
	_check(is_equal_approx(float(res2["cash_day30"]), float(res["cash_day30"])), \
			"determinismo: cassa giorno 30 identica al re-run")
	_check(int(res2["open_day"]) == opened, "determinismo: giorno di apertura identico al re-run")

	print("  Rapporto scenario B:")
	print("    costo pieno seconda apertura: patto €%.2f + distributore €%.2f + rifornimento €%.2f = €%.2f" \
			% [float(res["gym_need"]) - GameData.MACHINE_COST - GameData.MACHINE_CAPACITY * float(GameData.product_by_id("energy")["cost"]), \
			   GameData.MACHINE_COST, \
			   GameData.MACHINE_CAPACITY * float(GameData.product_by_id("energy")["cost"]), \
			   float(res["gym_need"])])
	_report_cassa(res)
	print("    finestra 7 gg Stazione: incassi €%.2f · scorte €%.2f · canoni €%.2f · margine %+.2f €" \
			% [float(fs["revenue"]), float(fs["stock_cost"]), float(fs["rent"]), float(fs["net"])])
	print("    finestra 7 gg Palestra: incassi €%.2f · scorte €%.2f · canoni €%.2f · margine %+.2f €" \
			% [float(fg["revenue"]), float(fg["stock_cost"]), float(fg["rent"]), float(fg["net"])])


func _sim_stazione_palestra() -> Dictionary:
	var g = _new_game()
	# Issue #21: apertura con il flusso reale — sede hq_centro (prezzo da
	# GameData) e distributore acquistato al magazzino (€250), installazione
	# gratuita.
	g.world_version = GameData.CURRENT_WORLD  # abilita la sede nel mondo corrente
	g.buy_hq("hq_centro")
	g.manage_warehouse("hq_centro", "buy")
	var gym: Dictionary = g._location("gym")
	var energy := GameData.product_by_id("energy")
	# Costo pieno della seconda apertura: patto (una tantum) + distributore
	# acquistato al magazzino + rifornimento pieno del prodotto preferito
	# (energy). L'installazione in sé è gratuita: il costo è l'acquisto.
	var gym_need: float = float(gym["patto"]) + GameData.MACHINE_COST \
			+ GameData.MACHINE_CAPACITY * float(energy["cost"])
	var rival: float = g.rival_bid("station")
	g.submit_bid("station", rival)
	g.buy_machine("station")
	g.set_product("station", "coffee")
	g.restock("station")
	var res := {
		"canone": rival,
		"gym_need": gym_need,
		"afford_day": 0,
		"open_day": 0,
		"cash_at": {1: g.cash},
		"min_cash": g.cash,
	}
	while g.day < 30:
		# Il giorno di "possibilità" è il primo in cui la cassa copre il costo
		# pieno; la policy apre con un buffer prudenziale.
		if float(g.cash) >= gym_need and int(res["afford_day"]) == 0:
			res["afford_day"] = g.day
		if int(res["open_day"]) == 0 and float(g.cash) >= gym_need + GYM_BUFFER:
			g.sign_agreement("gym")
			g.manage_warehouse("hq_centro", "buy")  # distributore per la Palestra (-€250)
			g.buy_machine("gym")       # installazione gratuita dal magazzino
			g.set_product("gym", "energy")
			g.restock("gym")
			res["open_day"] = g.day
		g.restock("station")
		if int(res["open_day"]) != 0:
			g.restock("gym")
		g.advance_day()
		res["cash_at"][g.day] = g.cash
		res["min_cash"] = minf(float(res["min_cash"]), g.cash)
	res["cash_day30"] = g.cash
	res["finances_station"] = g.location_finances("station")
	res["finances_gym"] = g.location_finances("gym")
	return res


# --- Finestra mobile degli ultimi 7 giorni ------------------------------------

func _test_finestre_mobili() -> void:
	print("-- Finestra mobile 7 giorni (location_finances) --")
	var g = _new_game()
	var fresh: Dictionary = g.location_finances("station")
	_check(float(fresh["revenue"]) == 0.0 and float(fresh["stock_cost"]) == 0.0 \
			and float(fresh["rent"]) == 0.0 and float(fresh["maintenance"]) == 0.0 \
			and float(fresh["net"]) == 0.0, "partita fresca: finestra a zeri")
	var unknown: Dictionary = g.location_finances("locazione_che_non_esiste")
	_check(float(unknown["revenue"]) == 0.0 and float(unknown["net"]) == 0.0, "id sconosciuto: zeri")

	# Rifornimento del giorno 1: stock_cost assegnato al giorno della transazione.
	g.cash = 1000.0
	var coffee := GameData.product_by_id("coffee")
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("station")
	g.set_product("station", "coffee")
	g.restock("station")
	var f: Dictionary = g.location_finances("station")
	_check(is_equal_approx(float(f["stock_cost"]), GameData.MACHINE_CAPACITY * float(coffee["cost"])), \
			"rifornimento giorno 1: stock_cost = %d × €%.2f" % [GameData.MACHINE_CAPACITY, float(coffee["cost"])])
	_check(is_equal_approx(float(f["revenue"]), 0.0), "giorno 1: nessun incasso (nessuna vendita simulata)")
	_check(is_equal_approx(float(f["net"]), -float(f["stock_cost"])), "giorno 1: net = -stock_cost")

	# Costi una tantum (patto + distributore) NON contati nel margine.
	# Issue #21: il distributore si acquista al magazzino della sede
	# (-€250 scalati dalla cassa) e l'installazione sulla locazione è
	# gratuita: la sede è un fixture (la cassa del test è già fissata).
	var cash_pre: float = g.cash
	var gym: Dictionary = g._location("gym")
	g.world_version = GameData.CURRENT_WORLD
	g.hq_sites.get_or_add("hq_centro", g._new_hq(1))
	g.manage_warehouse("hq_centro", "buy")
	g.sign_agreement("gym")
	g.buy_machine("gym")
	var fg: Dictionary = g.location_finances("gym")
	_check(float(fg["revenue"]) == 0.0 and float(fg["stock_cost"]) == 0.0 \
			and float(fg["rent"]) == 0.0 and float(fg["maintenance"]) == 0.0 \
			and float(fg["net"]) == 0.0, "patto + distributore: esclusi dal margine operativo")
	_check(is_equal_approx(g.cash, cash_pre - float(gym["patto"]) - GameData.MACHINE_COST), \
			"patto e distributore (acquistato al magazzino) scalati dalla cassa; installazione gratuita")

	# Riparazione: maintenance assegnata al giorno della transazione.
	var m: Dictionary = g._location("gym")["machine"]
	m["broken"] = true
	g.repair("gym")
	fg = g.location_finances("gym")
	_check(is_equal_approx(float(fg["maintenance"]), GameData.REPAIR_COST), \
			"riparazione: maintenance = €%.2f il giorno della transazione" % GameData.REPAIR_COST)
	_check(is_equal_approx(float(fg["net"]), -GameData.REPAIR_COST), "riparazione: net = -€%.2f" % GameData.REPAIR_COST)

	# Finestra mobile: dopo 11 giorni i record del giorno 1 escono dalla
	# finestra e le scorte del giorno 1 (MACHINE_CAPACITY unità) si esauriscono.
	var g2 = _new_game()
	g2.cash = 1000.0
	var rival: float = g2.rival_bid("station")
	g2.submit_bid("station", rival)
	_fixture_warehouse(g2, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g2.buy_machine("station")
	g2.restock("station")  # giorno 1: unico costo (acqua: 80 × 0.25 = €20.00)
	g2.advance_day()       # giorno 2: prime vendite
	while g2.day < 12:
		g2.advance_day()   # senza rifornimenti: le scorte finiscono, nessun incasso
	var f2: Dictionary = g2.location_finances("station")
	_check(is_equal_approx(float(f2["stock_cost"]), 0.0), "finestra: rifornimento del giorno 1 non più conteggiato")
	_check(is_equal_approx(float(f2["revenue"]), 0.0), "finestra: nessun incasso negli ultimi 7 giorni (scorte esaurite)")
	_check(is_equal_approx(float(f2["rent"]), rival * 7.0), "finestra: esattamente 7 canoni (7 × €%.2f)" % rival)
	_check(is_equal_approx(float(f2["net"]), -float(f2["rent"])), "finestra: net = -canoni")


# --- Guasto deterministico -----------------------------------------------------

func _test_guasto_deterministico() -> void:
	print("-- Guasto deterministico per (giorno, locazione) --")
	var results: Array = []
	for i in range(4):
		var g = _new_game()
		g.cash = 1000.0
		g.submit_bid("station", g.rival_bid("station"))
		_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
		g.buy_machine("station")
		g.restock("station")
		g._location("station")["machine"]["condition"] = 10.0  # fixture: molto consumata
		g.advance_day()
		results.append(bool(g._location("station")["machine"]["broken"]))
	var all_same := true
	for r in results:
		if bool(r) != bool(results[0]):
			all_same = false
	_check(all_same, "stesso (giorno, locazione): esito guasto identico su 4 run %s" % [str(results)])


# --- Indicatore di stallo (proposta v0.3) --------------------------------------

func _test_indicatore_stallo() -> void:
	print("-- Indicatore stallo 'cassa senza operazioni' (sola lettura) --")
	var g = _new_game()
	var ind: Dictionary = g.stall_indicator()
	_check(bool(ind["stuck"]) == false, "partita fresca: non in stallo (fase di apertura)")

	g.cash = 1000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("station")
	g.restock("station")
	g.cash = 0.0
	ind = g.stall_indicator()
	_check(bool(ind["stuck"]) == false, "macchina con scorte: venderà => non in stallo anche a cassa 0")

	var m: Dictionary = g._location("station")["machine"]
	m["broken"] = true
	ind = g.stall_indicator()
	_check(bool(ind["stuck"]) == true, "macchina rotta + cassa 0: in stallo")
	_check(is_equal_approx(float(ind["needed"]), GameData.REPAIR_COST), \
			"stallo: needed = riparazione più economica (€%.2f)" % GameData.REPAIR_COST)
	_check(not String(ind["reason"]).is_empty(), "stallo: spiegazione presente")

	var g2 = _new_game()
	g2.cash = 1000.0
	g2.submit_bid("station", g2.rival_bid("station"))
	_fixture_warehouse(g2, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g2.buy_machine("station")
	g2.cash = 5.0  # non basta per rifornire (acqua: 80 × 0.25 = €20.00)
	ind = g2.stall_indicator()
	_check(bool(ind["stuck"]) == true, "scorte vuote + cassa < rifornimento: in stallo")

	var g3 = _new_game()
	g3.cash = 100.0
	g3.submit_bid("station", g3.rival_bid("station"))
	ind = g3.stall_indicator()
	_check(bool(ind["stuck"]) == true, "concessione senza distributore + cassa < distributore: in stallo")

	# Sola lettura: la chiamata non muta lo stato.
	var cash_before: float = g3.cash
	var day_before: int = g3.day
	g3.stall_indicator()
	_check(g3.cash == cash_before and g3.day == day_before, "stallo: sola lettura, nessun effetto collaterale")


# --- Compatibilità salvataggi (campo opzionale "finanze") ----------------------

func _test_compatibilita_salvataggio() -> void:
	print("-- Compatibilità snapshot v1 (campo opzionale 'finanze') --")
	_check(SaveSystem.SCHEMA_VERSION == 2, "schema corrente 2; compatibilità con v1")

	# 1) Snapshot v1 SENZA "finanze": deve restare caricabile.
	var snap := {
		"schema_version": 1,
		"day": 5,
		"cash": 123.0,
		"reputation": 50.0,
		"locations": [],
		"log_lines": [],
	}
	_write_raw(SaveSystem.save_path, JSON.stringify(snap))
	var g = _new_game()
	var err: Error = g.load_saved_game()
	_check(err == OK, "v1 senza 'finanze': load OK (compatibile)")
	_check(g.finanze_storico.is_empty(), "v1 senza 'finanze': storico vuoto")
	var f: Dictionary = g.location_finances("station")
	_check(float(f["revenue"]) == 0.0 and float(f["net"]) == 0.0, "v1 senza 'finanze': finestra a zeri")
	_check(g.day == 5 and is_equal_approx(g.cash, 123.0), "v1 senza 'finanze': stato applicato")

	# 2) "finanze" malformata: rifiutata PRIMA di applicare, stato invariato.
	var bad: Array = [
		["non è un dizionario", 42],
		["record non è un array", {"station": "no"}],
		["revenue negativo", {"station": [{"day": 1, "revenue": -1.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0}]}],
		["day non intero", {"station": [{"day": 1.5, "revenue": 0.0, "stock_cost": 0.0, "rent": 0.0, "maintenance": 0.0}]}],
		["record senza chiavi", {"station": [{"day": 1, "revenue": 0.0}]}],
	]
	for variant in bad:
		snap["finanze"] = variant[1]
		_write_raw(SaveSystem.save_path, JSON.stringify(snap))
		var gb = _new_game()
		gb.cash = 77.0
		var errb: Error = gb.load_saved_game()
		_check(errb != OK, "'finanze' non valida (%s): rifiutato (%s)" % [variant[0], error_string(errb)])
		_check(gb.cash == 77.0 and gb.day == 1, "'finanze' non valida (%s): stato invariato" % variant[0])

	# 3) Round-trip: storico persistito e ripristinato identico.
	var g2 = _new_game()
	_check(g2.start_new_game() == OK, "round-trip: start_new_game")
	g2.cash = 1000.0
	g2.submit_bid("station", g2.rival_bid("station"))
	_fixture_warehouse(g2, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g2.buy_machine("station")
	g2.restock("station")
	g2.advance_day()
	g2.restock("station")
	_check(g2.save_game() == OK, "round-trip: save con storico")
	var text := _read_raw(SaveSystem.save_path)
	_check(text.find("\"finanze\"") != -1, "round-trip: 'finanze' presente nel file")
	var g3 = _new_game()
	_check(g3.load_saved_game() == OK, "round-trip: load")
	_check(g3.finanze_storico.size() == g2.finanze_storico.size(), "round-trip: stesso numero di locazioni con storico")
	var f1: Dictionary = g2.location_finances("station")
	var f2: Dictionary = g3.location_finances("station")
	_check(abs(float(f2["revenue"]) - float(f1["revenue"])) < 0.05 \
			and abs(float(f2["stock_cost"]) - float(f1["stock_cost"])) < 0.05 \
			and abs(float(f2["rent"]) - float(f1["rent"])) < 0.05 \
			and abs(float(f2["maintenance"]) - float(f1["maintenance"])) < 0.05 \
			and abs(float(f2["net"]) - float(f1["net"])) < 0.05, \
			"round-trip: finestra identica dopo il load")
	# Dopo il load lo storico continua a crescere (record dei nuovi giorni).
	g3.advance_day()
	_check(g3.finanze_storico.has("station"), "round-trip: storico prosegue dopo il load")


# --- Previsione di domanda (v0.6.0, sola lettura) --------------------------------

func _test_previsione_domanda() -> void:
	print("-- Previsione di domanda per prodotto (forecast_for_product) --")
	var g = _new_game()
	var coffee := GameData.product_by_id("coffee")  # preferito della Stazione
	# Formula attesa a reputazione 50: rep_factor = 0.6 + 50/125 = 1.0;
	# prezzo = listino => price_factor = 1.0; macchina nuova => cond_factor = 1.0.
	var expected: float = float(g._location("station")["traffic"]) * float(coffee["appeal"]) \
			* (0.6 + g.reputation / 125.0) * GameData.CONVERSION * GameData.PREFERRED_BONUS
	var fc: Dictionary = g.forecast_for_product("station", "coffee")
	_check(is_equal_approx(float(fc["interested"]), expected), \
			"Stazione + caffè (preferito): interested %.2f secondo la formula" % expected)
	_check(int(fc["sales"]) == clampi(roundi(expected), 0, GameData.MACHINE_DAILY_CAP), \
			"sales = round(interested) limitato al tetto giornaliero (%d)" % int(fc["sales"]))
	_check(is_equal_approx(float(fc["revenue"]), float(int(fc["sales"])) * float(coffee["price"])), \
			"revenue = sales × prezzo di listino (€%.2f)" % float(coffee["price"]))
	# Determinismo e purezza: nessun effetto collaterale, re-call identico.
	var cash_before: float = g.cash
	var day_before: int = g.day
	var rep_before: float = g.reputation
	var log_before: int = g.log_lines.size()
	var fc2: Dictionary = g.forecast_for_product("station", "coffee")
	_check(is_equal_approx(float(fc2["interested"]), float(fc["interested"])) \
			and int(fc2["sales"]) == int(fc["sales"]), "determinismo: re-call identico")
	_check(g.cash == cash_before and g.day == day_before and g.reputation == rep_before \
			and g.log_lines.size() == log_before, "purezza: nessuna mutazione di stato")
	# Locazione/prodotto sconosciuti: zeri.
	var unknown_loc: Dictionary = g.forecast_for_product("locazione_sconosciuta", "coffee")
	_check(float(unknown_loc["interested"]) == 0.0 and int(unknown_loc["sales"]) == 0 \
			and float(unknown_loc["revenue"]) == 0.0, "locazione sconosciuta: zeri")
	var unknown_prod: Dictionary = g.forecast_for_product("station", "prodotto_sconosciuto")
	_check(float(unknown_prod["interested"]) == 0.0 and int(unknown_prod["sales"]) == 0 \
			and float(unknown_prod["revenue"]) == 0.0, "prodotto sconosciuto: zeri")
	# La reputazione corrente sposta la previsione (rep 100 => domanda più alta).
	g.reputation = 100.0
	var fc_high: Dictionary = g.forecast_for_product("station", "coffee")
	_check(float(fc_high["interested"]) > float(fc["interested"]), \
			"reputazione più alta => domanda prevista più alta (%.2f > %.2f)" \
			% [float(fc_high["interested"]), float(fc["interested"])])


# --- Delta di reputazione (v0.6.0, costanti GameData.REP_*) ----------------------

func _test_delta_reputazione() -> void:
	print("-- Delta di reputazione della simulazione (costanti GameData.REP_*) --")
	# Sold-out: domanda oltre le scorte => reputazione + REP_SOLD_OUT_BONUS.
	var g = _new_game()
	g.cash = 1000.0
	g.submit_bid("station", g.rival_bid("station"))
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("station")
	g.set_product("station", "coffee")  # preferito della Stazione
	g.restock("station")
	# Issue #38: a rep 90 la domanda prevista (~51) supera sia le scorte sia
	# il tetto giornaliero (40), ma con le 80 unità di stock la macchina non
	# sarebbe andata a sold-out (vendite limitate al tetto). Abbassiamo lo
	# stock per forzare un vero sold-out.
	g._location("station")["machine"]["stock"] = 20
	g.reputation = 90.0  # fixture: domanda prevista (~51) ben oltre lo stock (20)
	var rep_before: float = g.reputation
	g.advance_day()
	_check(int(g._location("station")["machine"]["stock"]) == 0, \
			"fixture: la macchina è andata a sold-out")
	_check(is_equal_approx(g.reputation, rep_before + GameData.REP_SOLD_OUT_BONUS), \
			"sold-out: reputazione +%.2f (REP_SOLD_OUT_BONUS)" % GameData.REP_SOLD_OUT_BONUS)
	# Nessuna vendita (scorte vuote): reputazione - REP_NOSALE_PENALTY.
	var g2 = _new_game()
	g2.cash = 1000.0
	g2.submit_bid("station", g2.rival_bid("station"))
	_fixture_warehouse(g2, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g2.buy_machine("station")  # distributore senza rifornimento: scorte a 0
	var rep2_before: float = g2.reputation
	g2.advance_day()
	_check(int(g2._location("station")["machine"]["stock"]) == 0, "fixture: scorte esaurite")
	_check(is_equal_approx(g2.reputation, rep2_before - GameData.REP_NOSALE_PENALTY), \
			"nessuna vendita: reputazione -%.2f (REP_NOSALE_PENALTY)" % GameData.REP_NOSALE_PENALTY)


# --- Helper --------------------------------------------------------------------

func _report_cassa(res: Dictionary) -> void:
	var cash_at: Dictionary = res["cash_at"]
	var parts := PackedStringArray()
	for d in [1, 5, 10, 20, 30]:
		if cash_at.has(d):
			parts.append("giorno %d: €%.2f" % [d, float(cash_at[d])])
	print("    cassa → " + " · ".join(parts) + " (min €%.2f)" % float(res["min_cash"]))


func _names(preferiti: Array) -> String:
	var out := PackedStringArray()
	for pid in preferiti:
		var p := GameData.product_by_id(String(pid))
		if p.is_empty():
			out.append(String(pid))
		else:
			out.append(str(p["name"]))
	return ", ".join(out)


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


func _write_raw(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_failures += 1
		print("  FAIL  scrittura raw fallita: " + path)
		return
	f.store_string(content)
	f.close()


func _read_raw(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func _cleanup_files() -> void:
	for p in [SaveSystem.save_path, SaveSystem.save_path + ".bak", SaveSystem.save_path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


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
