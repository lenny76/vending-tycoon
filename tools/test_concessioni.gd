extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del sistema concessioni (bando, accordo, scadenza naturale
# esatta, rinnovo, perdita). Eseguire con:
#   godot --headless --path . -s tools/test_concessioni.gd
# Esce con codice 1 se qualche asserzione fallisce.
# ---------------------------------------------------------------------------

var _failures := 0


func _init() -> void:
	print("=== Test concessioni ===")
	var g = load("res://src/core/GameState.gd").new()
	g.call("_ready")
	_instances.append(g)

	# Stato iniziale: tutto bloccato, 600 euro, giorno 1.
	_check(bool(g.locations[0]["unlocked"]) == false, "tutte le locazioni iniziano bloccate")
	_check(g.cash == GameData.STARTING_CASH, "cassa iniziale")
	g.cash = 5000.0  # fixture: il test verifica la logica, non il bilanciamento

	# Bando perso: offerta sotto il rivale -> nessuna perdita di cassa e
	# la locazione resta bloccata (asta a offerta libera, v0.6.0).
	var station = g._location("station")
	var rival: float = g.rival_bid("station")
	_check(rival > 0.0, "offerta rivale generate (> 0)")
	var cash_pre_bid: float = g.cash
	g.submit_bid("station", rival - 5.0)
	_check(g.cash == cash_pre_bid, "bando perso: cassa intatta")
	_check(bool(station["unlocked"]) == false, "bando perso: locazione ancora bloccata")

	# Vincere il bando alla stazione (pubblico, rep_min 0).
	g.submit_bid("station", rival)
	_check(bool(station["unlocked"]) == true, "bando vinto: stazione sbloccata")
	var c: Dictionary = station["concessione"]
	_check(float(c["canone"]) == rival, "canone = offerta vinta")
	_check(int(c["scade_al"]) == 31, "scadenza giorno 31 (1 + 30)")

	# Piazzare e rifornire un distributore; il giorno dopo deve incassare.
	# Issue #21: il distributore si installa dal magazzino della sede.
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino
	g.buy_machine("station")
	g.restock("station")
	var cash_before: float = g.cash
	g.advance_day()
	_check(g.cash > cash_before, "giorno 2: incassi netti positivi alla stazione")

	# Canone giornaliero: con una sola macchina pubblica la cassa cala del canone.
	var canone: float = float(c["canone"])
	_check(g.log_lines.size() > 0, "log popolato")

	# Accordo diretto all'ufficio (privato, patto 450).
	var office = g._location("office")
	var cash2: float = g.cash
	g.sign_agreement("office")
	_check(bool(office["unlocked"]) == true, "accordo firmato: ufficio sbloccato")
	_check(g.cash == cash2 - 450.0, "patto office: -450 una tantum")

	# Privato non paga canone: su un'istanza fresca (solo ufficio, nessuna
	# macchina) il totale canoni del giorno deve essere zero.
	var g2 = load("res://src/core/GameState.gd").new()
	g2.call("_ready")
	_instances.append(g2)
	g2.sign_agreement("office")
	g2.advance_day()
	var last2: String = g2.log_lines[g2.log_lines.size() - 1]
	_check(last2.find("canoni €0.00") != -1, "ufficio privato: nessun canone giornaliero (%s)" % last2)

	# Scadenza: forziamo la stazione a scadere e verifichiamo sospensione + rinnovo.
	c["scade_al"] = g.day + 1  # il prossimo advance_day cade sul giorno esatto della scadenza
	g.advance_day()  # giorno in cui scade (incasso ancora attivo quel giorno)
	_check(bool(c["scaduta"]) == true, "concessione marcata scaduta a fine giorno di scadenza")
	var cash_scaduta: float = g.cash
	g.advance_day()  # giorno successivo alla scadenza: sospensione
	_check(g.cash == cash_scaduta, "giorno successivo: concessione sospesa (nessun incasso/canone)")

	# Rinnovo pubblico: costo = 3 canoni.
	var fee: float = g.renew_cost("station")
	_check(fee == canone * 3.0, "costo rinnovo pubblico = 3 canoni")
	g.renew_concession("station")
	_check(bool(c["scaduta"]) == false, "rinnovo: concessione riattiva")
	_check(int(c["scade_al"]) == g.day + 30, "rinnovo: nuova durata 30 giorni")
	_check(int(c["rinnovi"]) == 1, "contatore rinnovi = 1")

	# Perdita per mancato rinnovo dentro la grazia.
	c["scade_al"] = g.day - 8  # oltre la grazia (7 giorni)
	c["scaduta"] = true        # già scaduta da tempo
	g.advance_day()
	_check(bool(g.locations[0]["unlocked"]) == false, "grazia scaduta: locazione perduta")
	_check(station["machine"] == null, "grazia scaduta: distributore rimosso")

	# Rinnovo privato: 50% del patto.
	var gym = g._location("gym")
	g.sign_agreement("gym")
	var gc: Dictionary = gym["concessione"]
	gc["scaduta"] = true
	_check(g.renew_cost("gym") == float(gym["patto"]) * 0.5, "costo rinnovo privato = 50% del patto")

	# Preferiti: dopo il rinnovo, simulazione con prodotto preferito (energy
	# alla palestra) deve generare incassi senza errori.
	g.renew_concession("gym")
	_check(bool(gc["scaduta"]) == false, "rinnovo gym: riattiva")
	_fixture_warehouse(g, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g.buy_machine("gym")
	g.set_product("gym", "energy")  # preferito del palestra
	g.restock("gym")
	var cash3: float = g.cash
	g.advance_day()
	_check(g.cash > cash3, "simulazione con prodotto preferito: incassi ok")

	# --- Scadenza naturale esatta (nessuna forzatura su scaduta/scade_al) ---
	# Il bando alla stazione dura 30 giorni dal giorno 1: il giorno 31 è
	# quello esatto di scadenza. Contratto: quel giorno incassi e canone
	# sono ancora attivi, dal successivo sono sospesi, 7 giorni di grazia
	# permettono il rinnovo fino all'ultimo giorno, la perdita arriva dal
	# giorno successivo alla fine della grazia.
	var g3 = load("res://src/core/GameState.gd").new()
	g3.call("_ready")
	_instances.append(g3)
	g3.cash = 5000.0  # fixture: il test verifica la logica, non il bilanciamento
	g3.submit_bid("station", g3.rival_bid("station"))
	_fixture_warehouse(g3, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g3.buy_machine("station")
	g3.restock("station")
	var c3: Dictionary = g3._location("station")["concessione"]
	_check(int(c3["scade_al"]) == 31, "scadenza naturale: scadenza il giorno 31 (1 + 30)")
	while g3.day < 30:
		g3.advance_day()
	_check(g3.day == 30, "giorno 30: vigilia di scadenza")
	var last30: String = g3.log_lines[g3.log_lines.size() - 1]
	_check(last30.find("canoni €%.2f" % float(c3["canone"])) != -1, "giorno 30: canone ancora attivo")
	# Rifornisci: il giorno di scadenza deve poter vendere.
	g3.restock("station")
	var cash_b: float = g3.cash
	var stock_b: int = int(g3._location("station")["machine"]["stock"])
	g3.advance_day()  # giorno 31 == scade_al: giorno esatto della scadenza
	var m3: Dictionary = g3._location("station")["machine"]
	var sales: int = stock_b - int(m3["stock"])
	var expected: float = cash_b + float(sales) * 1.00 - float(c3["canone"])
	_check(g3.day == 31 and bool(c3["scaduta"]) == true, "giorno 31: marcata scaduta a fine giornata")
	_check(sales > 0, "giorno di scadenza: incassi ancora attivi (vendite > 0)")
	_check(g3.cash == expected, "giorno di scadenza: cassa %.2f == precedente + vendite - canone" % expected)
	# Giorno successivo: sospensione di incassi e canoni.
	var cash_s: float = g3.cash
	g3.advance_day()  # giorno 32
	_check(g3.cash == cash_s, "giorno dopo la scadenza: sospeso (nessun incasso/canone)")
	_check(int(m3["stock"]) == stock_b - sales, "sospensione: stock invariato")
	# Grazia: 7 giorni, rinnovabile fino all'ultimo (giorno 38 = 31 + 7).
	while g3.day < 38:
		g3.advance_day()
	_check(g3.day == 38, "giorno 38: ultimo giorno di grazia (31 + 7)")
	_check(bool(g3._location("station")["unlocked"]) == true, "grazia: locazione non ancora persa")
	# L'avviso di grazia precede il riepilogo giornaliero: ultime due righe.
	var n3: int = g3.log_lines.size()
	var tail3: String = str(g3.log_lines[n3 - 2]) + "\n" + str(g3.log_lines[n3 - 1])
	_check(tail3.find("Ultimo giorno per rinnovare") != -1, "grazia: avviso ultimo giorno al giorno 38")
	g3.renew_concession("station")
	_check(bool(c3["scaduta"]) == false, "grazia: rinnovo possibile fino all'ultimo giorno")
	_check(int(c3["scade_al"]) == 68, "grazia: rinnovo al giorno 38 -> nuova scadenza 68")
	_check(int(c3["rinnovi"]) == 1, "grazia: contatore rinnovi = 1")
	# Dopo il rinnovo il giorno successivo è di nuovo attivo (canone).
	g3.advance_day()  # giorno 39
	var last39: String = g3.log_lines[g3.log_lines.size() - 1]
	_check(last39.find("canoni €%.2f" % float(c3["canone"])) != -1, "dopo il rinnovo: canone di nuovo attivo")

	# Perdita naturale dal giorno successivo alla fine della grazia.
	var g4 = load("res://src/core/GameState.gd").new()
	g4.call("_ready")
	_instances.append(g4)
	g4.cash = 5000.0
	g4.submit_bid("station", g4.rival_bid("station"))
	_fixture_warehouse(g4, 1, true)  # fixture: distributore pronto in magazzino (issue #21)
	g4.buy_machine("station")
	var c4: Dictionary = g4._location("station")["concessione"]
	while g4.day < 38:
		g4.advance_day()
	_check(g4.day == 38 and bool(c4["scaduta"]) == true, "giorno 38: ancora in grazia (scadenza 31 + 7)")
	_check(bool(g4._location("station")["unlocked"]) == true, "giorno 38: locazione ancora posseduta")
	g4.advance_day()  # giorno 39: oltre la grazia
	_check(bool(g4._location("station")["unlocked"]) == false, "giorno 39: perdita dal giorno dopo la grazia")
	_check(g4._location("station")["machine"] == null, "giorno 39: distributore rimosso")

	# --- Asta a offerta libera (v0.6.0) ----------------------------------------
	# Il bando accetta qualunque offerta positiva: sotto il rivale si perde
	# (cassa intatta), a partire dal rivale si vince pagando la PROPRIA
	# offerta (first-price). Offerte non positive (0 o negative) sono
	# rifiutate: nessun addebito, nessun cambio di stato, solo un log.
	var g5 = load("res://src/core/GameState.gd").new()
	g5.call("_ready")
	_instances.append(g5)
	g5.cash = 5000.0
	var s5: Dictionary = g5._location("station")
	var rival5: float = g5.rival_bid("station")
	var cash5: float = g5.cash
	# (c) Offerta non valida: nessun effetto.
	g5.submit_bid("station", 0.0)
	g5.submit_bid("station", -10.0)
	_check(g5.cash == cash5, "offerta 0/negativa: nessun addebito")
	_check(bool(s5["unlocked"]) == false, "offerta 0/negativa: locazione ancora bloccata")
	var invalid_logged := false
	for line in g5.log_lines:
		if String(line).find("Offerta non valida") != -1:
			invalid_logged = true
	_check(invalid_logged, "offerta non valida registrata nel log")
	# (a) Offerta sotto il rivale: perdita, cassa intatta.
	g5.submit_bid("station", rival5 - 5.0)
	_check(g5.cash == cash5, "offerta sotto il rivale: perdita, cassa intatta")
	_check(bool(s5["unlocked"]) == false, "offerta sotto il rivale: locazione ancora bloccata")
	# (b) Offerta sopra il rivale: vittoria e addebito della propria offerta.
	var offer5: float = rival5 + 10.0
	g5.submit_bid("station", offer5)
	_check(bool(s5["unlocked"]) == true, "offerta sopra il rivale: bando vinto")
	_check(is_equal_approx(g5.cash, cash5 - offer5), \
			"offerta sopra il rivale: addebitata la PROPRIA offerta (€%.2f)" % offer5)
	var c5: Dictionary = s5["concessione"]
	_check(is_equal_approx(float(c5["canone"]), offer5), \
			"canone = offerta libera vinta (first-price, non quella del rivale)")

	print("=== Fine test: %d fallimenti ===" % _failures)
	for gs in _instances:
		gs.free()
	quit(1 if _failures > 0 else 0)


var _instances: Array = []


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  " + msg)
	else:
		_failures += 1
		print("  FAIL " + msg)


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
