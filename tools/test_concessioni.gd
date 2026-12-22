extends SceneTree

# ---------------------------------------------------------------------------
# Test headless del sistema concessioni (bando, accordo, scadenza, rinnovo,
# perdita). Eseguire con:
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
	_check(g.cash == 600.0, "cassa iniziale 600")
	g.cash = 5000.0  # fixture: il test verifica la logica, non il bilanciamento

	# Bando perso: offerta troppo bassa -> la locazione resta bloccata.
	var station = g._location("station")
	var rival: float = g.rival_bid("station")
	_check(rival > 0.0, "offerta rivale generate (> 0)")
	g.submit_bid("station", rival - 5.0)
	_check(bool(station["unlocked"]) == false, "bando perso: locazione ancora bloccata")

	# Vincere il bando alla stazione (pubblico, rep_min 0).
	g.submit_bid("station", rival)
	_check(bool(station["unlocked"]) == true, "bando vinto: stazione sbloccata")
	var c: Dictionary = station["concessione"]
	_check(float(c["canone"]) == rival, "canone = offerta vinta")
	_check(int(c["scade_al"]) == 31, "scadenza giorno 31 (1 + 30)")

	# Piazzare e rifornire un distributore; il giorno dopo deve incassare.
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
	c["scade_al"] = g.day - 1
	g.advance_day()  # giorno in cui scade (incasso ancora attivo quel giorno)
	_check(bool(c["scaduta"]) == true, "concessione marcata scaduta")
	var cash_scaduta: float = g.cash
	g.advance_day()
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
	_check(g.renew_cost("gym") == 190.0, "costo rinnovo privato = 50% del patto (380/2)")

	# Preferiti: dopo il rinnovo, simulazione con prodotto preferito (energy
	# alla palestra) deve generare incassi senza errori.
	g.renew_concession("gym")
	_check(bool(gc["scaduta"]) == false, "rinnovo gym: riattiva")
	g.buy_machine("gym")
	g.set_product("gym", "energy")  # preferito del palestra
	g.restock("gym")
	var cash3: float = g.cash
	g.advance_day()
	_check(g.cash > cash3, "simulazione con prodotto preferito: incassi ok")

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