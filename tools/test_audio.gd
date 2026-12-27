extends SceneTree

# ---------------------------------------------------------------------------
# Test headless dell'audio (v0.5.0). Eseguire con:
#   godot --headless --path . --script tools/test_audio.gd
# Esce con codice 1 se qualche asserzione fallisce.
#
# Copre:
#  1. Impostazioni (user://vending_settings.json):
#     - file assente all'avvio => default (0.8) senza crash;
#     - round-trip: slider del menu => file scritto UNA volta al rilascio
#       (debounce v0.6.0: niente scrittura a ogni tick del drag) => reload =>
#       valori ricaricati e applicati ai player (linear_to_db, 0 => -80 dB);
#     - file corrotto / JSON non numerico => default per chiave, senza crash.
#  2. Pool: almeno un player per evento con lo stream precaricato, almeno
#     3 player in totale (sovrapposizioni).
#  3. Trigger a diff (ispezionabili headless via _suoni_contatore):
#     - GUASTO: dopo «Avanza giorno» una macchina prima operativa è rotta
#       => guasto.wav una volta sola; giorno senza vendite (scorte
#       esaurite) => silenzio;
#     - MONETE: giorno con vendite => moneta.wav (anche nel giorno in cui
#       si rompe una macchina: un suono per evento);
#     - EROGAZIONE: rifornimento riuscito (diff stock) => erogazione.wav
#       UNA volta per azione (non per unità); rifornimento a pieno o
#       bloccato (macchina rotta) => silenzio.
#
# Usa percorsi di salvataggio e impostazioni ISOLATI (univoci per run) e li
# ripulisce a fine test: non tocca i dati del giocatore.
# ---------------------------------------------------------------------------

var save_path := ""
var settings_file := ""
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	save_path = "user://test_audio_save_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	settings_file = "user://test_audio_settings_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	SaveSystem.save_path = save_path
	# Il percorso impostazioni va fissato PRIMA dell'istanza di Main:
	# _ready() carica il file all'avvio.
	MainApp.settings_path = settings_file
	change_scene_to_file("res://src/Main.tscn")
	await scene_changed
	await process_frame
	var app = current_scene

	# --- Impostazioni: default, round-trip, persistenza, corruzione -------
	_test_default(app)
	_test_round_trip(app)
	app = await _reload()
	_test_persistenza(app)
	_write_file(settings_file, "questo non è json {{{")
	app = await _reload()
	_test_file_corrotto(app)
	_write_file(settings_file, '{"volume_monete": "alto", "volume_guasto": 2, "extra": true, "musica_attiva": "sì", "suoni_attivi": 0}')
	app = await _reload()
	_test_file_parlacchi(app)
	_remove_file(settings_file)
	app = await _reload()
	_test_file_mancante(app)
	_write_file(settings_file, '{"volume_musica": 0.4, "volume_monete": 0.25, "musica_attiva": false, "suoni_attivi": false}')
	app = await _reload()
	_test_toggle_persistenza(app)

	# --- Pool e trigger ---------------------------------------------------
	_test_pool(app)
	_test_trigger(app)
	_test_musica_stato(app)

	_cleanup()
	if _failures == 0:
		print("OK: audio — impostazioni (default, round-trip, persistenza, corruzione), volumi linear_to_db, pool, trigger guasto/monete/erogazione e musica di sottofondo (loop, volume dedicato, pausa focus) verificati headless.")
		quit()
	else:
		print("=== Fine test: %d fallimenti ===" % _failures)
		quit(1)


# --- Scenari ----------------------------------------------------------------

# File impostazioni assente all'avvio: default per tutti e tre gli eventi,
# volumi applicati ai player.
func _test_default(app) -> void:
	print("-- Default (file assente): volumi a %.1f --" % MainApp.DEFAULT_VOLUME)
	_check(not FileAccess.file_exists(settings_file), "file impostazioni assente prima del primo salvataggio")
	for tipo in MainApp.SUONI:
		_check(is_equal_approx(float(app._volumi[tipo]), MainApp.DEFAULT_VOLUME), \
				"volume %s: default caricato" % tipo)
		_check_volumi_player(app, tipo, MainApp.DEFAULT_VOLUME)
	_check(is_equal_approx(float(app._volumi["musica"]), MainApp.MUSICA_VOLUME_DEFAULT),
			"volume musica: default caricato")
	_check_musica(app, MainApp.MUSICA_VOLUME_DEFAULT, "default")
	_check(app._musica_attiva and app._suoni_attivi,
			"interruttori audio: musica e suoni attivi di default")
	_check(app._musica_toggle != null and app._suoni_toggle != null \
			and app._musica_toggle.button_pressed and app._suoni_toggle.button_pressed,
			"impostazioni: interruttori Musica ed Effetti sonori presenti e accesi")


# Slider del menu (stesso percorso del segnale value_changed): volumi
# correnti, etichette e player aggiornati in tempo reale; il file impostazioni
# viene scritto UNA sola volta al rilascio (drag_ended), mai a ogni tick del
# trascinamento (debounce v0.6.0).
func _test_round_trip(app) -> void:
	print("-- Round-trip: slider => file => player --")
	app._volume_sliders["monete"].value = 25.0
	app._volume_sliders["erogazione"].value = 100.0
	app._volume_sliders["guasto"].value = 0.0
	app._volume_sliders["musica"].value = 40.0
	# Debounce: durante il trascinamento il file NON va riscritto.
	_check(not FileAccess.file_exists(settings_file), \
			"durante il drag il file impostazioni non viene riscritto (debounce)")
	# Al rilascio di ogni slider: un solo salvataggio con i valori finali.
	app._volume_sliders["monete"].emit_signal("drag_ended", true)
	app._volume_sliders["erogazione"].emit_signal("drag_ended", true)
	app._volume_sliders["guasto"].emit_signal("drag_ended", true)
	app._volume_sliders["musica"].emit_signal("drag_ended", true)
	_check(FileAccess.file_exists(settings_file), "al rilascio degli slider il file impostazioni viene scritto")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(settings_file))
	_check(typeof(data) == TYPE_DICTIONARY, "il file è un JSON valido")
	if typeof(data) != TYPE_DICTIONARY:
		return
	var d: Dictionary = data
	_check(is_equal_approx(float(d.get("volume_monete", -1.0)), 0.25), "volume_monete salvato 0.25")
	_check(is_equal_approx(float(d.get("volume_erogazione", -1.0)), 1.0), "volume_erogazione salvato 1.0")
	_check(is_equal_approx(float(d.get("volume_guasto", -1.0)), 0.0), "volume_guasto salvato 0.0")
	_check(is_equal_approx(float(d.get("volume_musica", -1.0)), 0.4), "volume_musica salvato 0.4")
	_check(app._volume_labels["monete"].text == "25%", "etichetta Monete a 25%")
	_check(app._volume_labels["guasto"].text == "0%", "etichetta Guasti a 0%")
	_check(app._volume_labels["musica"].text == "40%", "etichetta Musica a 40%")
	_check_volumi_player(app, "monete", 0.25)
	_check_volumi_player(app, "erogazione", 1.0)
	_check_volumi_player(app, "guasto", 0.0)
	_check_musica(app, 0.4, "round-trip")
	_check(is_equal_approx(app._volume_db(0.0), -80.0), "volume 0 => -80 dB (silenzio pratico)")
	# Interruttori (#57): spenti fermano/silenziano gli effetti, riaccesi ripristinano.
	app._musica_toggle.button_pressed = false
	_check(not app._musica_attiva and not app._player_musica.playing \
			and is_equal_approx(app._player_musica.volume_db, -80.0),
			"interruttore Musica off: player fermo e -80 dB")
	var counter_before := int(app._suoni_contatore["monete"])
	app._play_suono("monete")
	_check(int(app._suoni_contatore["monete"]) == counter_before + 1,
			"con Suoni ancora attivi l'effetto viene riprodotto")
	app._suoni_toggle.button_pressed = false
	app._play_suono("monete")
	_check(int(app._suoni_contatore["monete"]) == counter_before + 1 \
			and is_equal_approx(app._suoni_players["monete"][0].volume_db, -80.0),
			"interruttore Suoni off: nessun effetto e player muti (-80 dB)")
	app._musica_toggle.button_pressed = true
	app._suoni_toggle.button_pressed = true
	_check(app._musica_attiva and app._suoni_attivi and app._player_musica.playing \
			and is_equal_approx(app._player_musica.volume_db, app._volume_db(0.4)) \
			and is_equal_approx(app._suoni_players["monete"][0].volume_db, app._volume_db(0.25)),
			"interruttori riaccesi: musica riprende e i volumi tornano quelli regolati")


# Reload della scena con il file presente: i valori salvati sono ricaricati
# all'avvio e applicati ai player.
func _test_persistenza(app) -> void:
	print("-- Persistenza: reload => valori dal file --")
	_check(is_equal_approx(float(app._volumi["monete"]), 0.25), "reload: volume_monete 0.25 ricaricato")
	_check(is_equal_approx(float(app._volumi["erogazione"]), 1.0), "reload: volume_erogazione 1.0 ricaricato")
	_check(is_equal_approx(float(app._volumi["guasto"]), 0.0), "reload: volume_guasto 0.0 ricaricato")
	_check(is_equal_approx(float(app._volumi["musica"]), 0.4), "reload: volume_musica 0.4 ricaricato")
	_check(is_equal_approx(app._volume_sliders["monete"].value, 25.0), "slider Monete parte da 25%")
	_check(is_equal_approx(app._volume_sliders["guasto"].value, 0.0), "slider Guasti parte da 0%")
	_check(is_equal_approx(app._volume_sliders["musica"].value, 40.0), "slider Musica parte da 40%")
	_check_volumi_player(app, "monete", 0.25)
	_check_musica(app, 0.4, "reload")


# File con JSON illeggibile: default per tutti, senza crash.
func _test_file_corrotto(app) -> void:
	print("-- File corrotto: default, senza crash --")
	for tipo in MainApp.SUONI:
		_check(is_equal_approx(float(app._volumi[tipo]), MainApp.DEFAULT_VOLUME), \
				"corrotto: volume %s a default" % tipo)
	_check(is_equal_approx(float(app._volumi["musica"]), MainApp.MUSICA_VOLUME_DEFAULT),
			"corrotto: volume musica a default")
	_check_musica(app, MainApp.MUSICA_VOLUME_DEFAULT, "corrotto")


# JSON valido ma valori non numerici / fuori intervallo: per chiave, i tipi
# sbagliati restano al default e i numerici sono clampati in [0, 1].
func _test_file_parlacchi(app) -> void:
	print("-- Valori non numerici: default per chiave, clamp difensivo --")
	_check(is_equal_approx(float(app._volumi["monete"]), MainApp.DEFAULT_VOLUME), \
			"volume_monete 'alto' (stringa): default")
	_check(is_equal_approx(float(app._volumi["erogazione"]), MainApp.DEFAULT_VOLUME), \
			"volume_erogazione assente: default")
	_check(is_equal_approx(float(app._volumi["guasto"]), 1.0), "volume_guasto 2: clampato a 1.0")
	_check(is_equal_approx(float(app._volumi["musica"]), MainApp.MUSICA_VOLUME_DEFAULT),
			"volume_musica assente: default")
	_check_musica(app, MainApp.MUSICA_VOLUME_DEFAULT, "parlacchi")
	_check(app._musica_attiva and app._suoni_attivi,
			"interruttori con tipi non booleani: default attivi")


# File rimosso: di nuovo default.
func _test_file_mancante(app) -> void:
	print("-- File mancante: di nuovo default --")
	for tipo in MainApp.SUONI:
		_check(is_equal_approx(float(app._volumi[tipo]), MainApp.DEFAULT_VOLUME), \
				"rimosso: volume %s a default" % tipo)
	_check(is_equal_approx(float(app._volumi["musica"]), MainApp.MUSICA_VOLUME_DEFAULT),
			"rimosso: volume musica a default")
	_check_musica(app, MainApp.MUSICA_VOLUME_DEFAULT, "mancante")


# Interruttori musica/suoni persistiti (#57): spenti al reload non partono,
# riaccendendoli riprendono coi volumi salvati.
func _test_toggle_persistenza(app) -> void:
	print("-- Interruttori audio: persistenza --")
	_check(not app._musica_attiva and not app._suoni_attivi,
			"reload: musica e suoni spenti ricaricati")
	_check(app._musica_toggle != null and not app._musica_toggle.button_pressed \
			and app._suoni_toggle != null and not app._suoni_toggle.button_pressed,
			"reload: interruttori impostati su spento")
	_check(not app._player_musica.playing \
			and is_equal_approx(app._player_musica.volume_db, -80.0),
			"reload: musica spenta non parte")
	_check(is_equal_approx(app._suoni_players["monete"][0].volume_db, -80.0),
			"reload: effetti spenti muti (-80 dB)")
	var before := int(app._suoni_contatore["monete"])
	app._play_suono("monete")
	_check(int(app._suoni_contatore["monete"]) == before,
			"reload: con suoni spenti nessun effetto")
	app._musica_toggle.button_pressed = true
	app._suoni_toggle.button_pressed = true
	_check(app._musica_attiva and app._suoni_attivi and app._player_musica.playing \
			and is_equal_approx(app._player_musica.volume_db, app._volume_db(0.4)) \
			and is_equal_approx(app._suoni_players["monete"][0].volume_db, app._volume_db(0.25)),
			"riaccendendo: musica riparte e volumi del file ripristinati")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(settings_file))
	_check(typeof(data) == TYPE_DICTIONARY and bool(data.get("musica_attiva", false)) \
			and bool(data.get("suoni_attivi", false)),
			"riaccendendo gli interruttori il file salva true")


# Pool di player: almeno uno per evento con lo stream precaricato, almeno 3
# in totale per le sovrapposizioni.
func _test_pool(app) -> void:
	print("-- Pool: player per evento e stream precaricati --")
	var tot := 0
	for tipo in app._suoni_players:
		var players: Array = app._suoni_players[tipo]
		tot += players.size()
		_check(players.size() >= 1, "pool %s: almeno un player" % tipo)
		for p in players:
			_check(p.stream == MainApp.SUONI[tipo], "player %s: stream precaricato corretto" % tipo)
	_check(tot >= 3, "pool totale almeno 3 player per le sovrapposizioni (trovati %d)" % tot)


# Trigger a diff, ispezionati via i contatori per evento:
#  - giorno con vendite => monete.wav (e nessun guasto: condizioni alte);
#  - rifornimento riuscito => erogazione.wav UNA volta (non per unità);
#    rifornimento a pieno o da macchina rotta => silenzio;
#  - nuova rottura dopo «Avanza giorno» => guasto.wav; quel giorno, senza
#    vendite (scorte esaurite), nessun moneta.wav.
func _test_trigger(app) -> void:
	print("-- Trigger: monete / erogazione / guasto (diff) --")
	var game = root.get_node("Game")
	_check(game.start_new_game(12345) == OK, "nuova partita (seme fisso) per il test")
	app._resume_game() # il pulsante del turno non è più attivo dietro il menu
	game.cash = 5000.0
	game.submit_bid("station", game.rival_bid("station"))
	# Fixture (#56): sede acquistata e distributore pronto in magazzino.
	_check(game.buy_hq("hq_centro") and game.manage_warehouse("hq_centro", "buy"),
			"fixture: sede e distributore pronto in magazzino")
	game.buy_machine("station", "hq_centro")
	game.restock("station")
	var mac: Dictionary = game._location("station")["machine"]

	# MONETE: giorno con vendite reali (scorte piene => incassi > 0).
	_check(int(app._suoni_contatore["monete"]) == 0, "fixture: contatore monete a zero")
	app.next_day.pressed.emit()
	_check(int(mac["stock"]) < GameData.MACHINE_CAPACITY, \
			"fixture: il giorno ha venduto (stock %d)" % int(mac["stock"]))
	_check(int(app._suoni_contatore["monete"]) == 1, "incassi del giorno => moneta.wav (una volta)")
	_check(int(app._suoni_contatore["guasto"]) == 0, "giorno senza nuove rotture => nessun guasto.wav")
	_check(int(app._suoni_contatore["erogazione"]) == 0, "nessun rifornimento => nessun erogazione.wav")

	# EROGAZIONE: rifornimento riuscito, un suono per azione (non per unità).
	app._on_restock_pressed("station")
	_check(int(app._suoni_contatore["erogazione"]) == 1, "rifornimento riuscito => erogazione.wav (una volta, non per unità)")
	# A pieno: nessun diff di stock => silenzio.
	app._on_restock_pressed("station")
	_check(int(app._suoni_contatore["erogazione"]) == 1, "rifornimento a pieno (nessun diff) => silenzio")
	# Macchina rotta: il rifornimento non cambia lo stock => silenzio.
	mac["broken"] = true
	app._on_restock_pressed("station")
	_check(int(app._suoni_contatore["erogazione"]) == 1, "rifornimento da macchina rotta => silenzio")
	mac["broken"] = false

	# GUASTO negativo: giorno senza vendite (scorte esaurite): il core esce
	# dalla simulazione prima del sorteggio guasto => nessun suono.
	mac["stock"] = 0
	mac["condition"] = 10.0
	var monete_prima := int(app._suoni_contatore["monete"])
	app.next_day.pressed.emit()
	_check(not bool(mac["broken"]), "scorte esaurite: nessuna rottura (il core esce prima del sorteggio)")
	_check(int(app._suoni_contatore["guasto"]) == 0, "giorno senza vendite => nessun guasto.wav")
	_check(int(app._suoni_contatore["monete"]) == monete_prima, "giorno senza incassi => nessun moneta.wav")

	# GUASTO positivo: scorte residue (il giorno vende, quindi produce
	# incassi), condizione molto consumata, giorno in cui il sorteggio
	# deterministico del core segna la rottura => guasto.wav + monete.wav,
	# uno per evento.
	mac["stock"] = 10
	mac["condition"] = 10.0
	var giorno_guasto := -1
	for d in range(int(game.day) + 1, int(game.day) + 200):
		# Condizione prudenziale 10.0: la condizione post-usura del giorno è
		# <= 10, quindi la probabilità reale è >= quella di 10.0 e un hit
		# qui è un hit certo nel core.
		if _roll_core("station", d, 10.0):
			giorno_guasto = d
			break
	_check(giorno_guasto > 0, "trovato un giorno con rottura certa (sorteggio core replicato)")
	if giorno_guasto < 0:
		return
	game.day = giorno_guasto - 1
	app.next_day.pressed.emit()
	_check(bool(mac["broken"]), "sorteggio hit: la macchina si è rotta durante la simulazione")
	_check(int(app._suoni_contatore["guasto"]) == 1, "nuova rottura => guasto.wav (una volta)")
	_check(int(app._suoni_contatore["monete"]) == monete_prima + 1, \
			"il giorno vende anche se la macchina si rompe => monete.wav")


# Musica di sottofondo (#52): player dedicato, stream in loop, avvio
# automatico, pausa quando l'app perde il focus e ripartenza al ritorno,
# volume 0 => silenzio.
func _test_musica_stato(app) -> void:
	print("-- Musica: playlist, rotazione, pausa su focus --")
	var p = app._player_musica
	_check(p != null and p.stream != null and p.stream == MainApp.MUSICHE[0],
			"player musica con il primo brano della playlist precaricato")
	if p == null or p.stream == null:
		return
	_check(MainApp.MUSICHE.size() >= 3, "playlist musicale con almeno 3 brani (trovati %d)" % MainApp.MUSICHE.size())
	for i in range(MainApp.MUSICHE.size()):
		var s = MainApp.MUSICHE[i]
		var dur: float = s.get_length() if s != null else 0.0
		_check(s != null and dur > 240.0, "brano %d: durata ~5 minuti (%.1f s)" % [i, dur])
	_check(p.playing, "musica avviata all'apertura")
	# A fine brano (`finished`) ruota al successivo e, finita la playlist, torna al primo.
	var seq_ok := true
	for i in range(MainApp.MUSICHE.size()):
		app._on_musica_finita()
		seq_ok = seq_ok and p.stream == MainApp.MUSICHE[(i + 1) % MainApp.MUSICHE.size()]
	_check(seq_ok, "a fine brano la playlist ruota al successivo e ricomincia dal primo")
	_check(p.playing, "dopo la rotazione la musica riparte")
	app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(p.stream_paused or not p.playing, "focus out: musica in pausa")
	app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(not p.stream_paused and p.playing, "focus in: musica riprende")
	app._volume_sliders["musica"].value = 0.0
	_check(is_equal_approx(p.volume_db, -80.0), "musica a 0% => silenzio (-80 dB)")
	app._volume_sliders["musica"].value = 40.0
	_check(is_equal_approx(p.volume_db, app._volume_db(0.4)), "musica al 40%: volume_db coerente")


# --- Helper -------------------------------------------------------------------

# Player della musica: brano corrente della playlist, rotazione (non loop
# del singolo brano), volume lineare applicato.
func _check_musica(app, volume: float, contesto: String) -> void:
	var p = app._player_musica
	_check(p != null and p.stream != null and p.stream in MainApp.MUSICHE,
			"musica (%s): player e brano della playlist precaricati" % contesto)
	if p == null or p.stream == null:
		return
	var single_loop := false
	if p.stream is AudioStreamOggVorbis:
		single_loop = bool(p.stream.loop)
	_check(not single_loop, "musica (%s): playlist a rotazione (brano singolo non in loop)" % contesto)
	_check(is_equal_approx(p.volume_db, app._volume_db(volume)),
			"musica (%s): volume_db = linear_to_db(%.2f)" % [contesto, volume])


# Ricarica la scena di Main (come una riavvio dell'app) e la restituisce.
func _reload():
	change_scene_to_file("res://src/Main.tscn")
	await scene_changed
	await process_frame
	return current_scene


# Tutti i player del tipo hanno il volume_db atteso per il volume lineare.
func _check_volumi_player(app, tipo: String, volume: float) -> void:
	var atteso: float = app._volume_db(volume)
	for p in app._suoni_players[tipo]:
		_check(is_equal_approx(p.volume_db, atteso), \
				"player %s: volume_db = linear_to_db(%.2f)" % [tipo, volume])


# Replica del sorteggio guasto del core (GameState._breakdown_roll): stesso
# seed (giorno, hash della locazione), stessa probabilità dalla condizione
# (issue #24, GameData.breakdown_chance). Serve al test per trovare un giorno
# in cui la rottura è certa, senza toccare il core.
func _roll_core(loc_id: String, giorno: int, condition: float) -> bool:
	var rng := RandomNumberGenerator.new()
	var h: int = absi(String(loc_id).hash())
	rng.seed = (giorno * 7919 + h) % 2147483647
	return rng.randf() < GameData.breakdown_chance(condition)


func _write_file(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()


func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _cleanup() -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		_remove_file(save_path + suffix)
		_remove_file(settings_file + suffix)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  " + msg)
	else:
		_failures += 1
		print("  FAIL " + msg)
