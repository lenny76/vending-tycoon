extends SceneTree

# ---------------------------------------------------------------------------
# Test headless della UI Commerciale nella scheda Rete → Concessioni.
#   godot --headless --path . --script res://tools/test_commerciale_ui.gd
#
# Usa il core reale (nessuna fixture di comodo nella UI): prepara stati di
# GameState con le stesse azioni del gioco e piccole mutazioni di fixture.
# Copre:
#  - stati distinguibili (Bloccato / Pronto / Assunto / Incarico / Report
#    pronto / Report precedente), requisiti, avanzamento, costo dal core;
#  - sezione compatta: nessuno scroll interno nella scheda Concessioni,
#    concessioni e «Rinnova…» restano visibili e nell'ordine giusto;
#  - CTA «Apri confronto» e route dedicata «Confronto commerciale»: due schede
#    affiancate confrontabili (margine operativo, vendite/pareggio con segno,
#    costi, cassa, accessibilità), motivo alternativa, nota cassa con
#    «al momento del rapporto», ipotesi tradotte (niente stock_unit_cost),
#    avvertenza, CTA «Apri lotto» e ritorno a Concessioni;
#  - report legacy (senza chiavi additive): niente €0 né «cassa insufficiente»;
#  - vecchio report durante un nuovo incarico se ancora valido (con data);
#  - annullamento (licenziamento con conferma solo se incarico in corso,
#    sede non più operativa), feedback e costo;
#  - layout desktop 1100×720 e portrait 430×930, target touch ≥ 44 px,
#    nav_key per tastiera/focus.
# ---------------------------------------------------------------------------

const Design := preload("res://src/VendingTheme.gd")

var failures := 0
var checks := 0
var save_path := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	save_path = "res://tmp/test_commerciale_ui_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tmp"))
	SaveSystem.save_path = save_path
	SaveSystem.manual_save_path = save_path + ".manual"
	root.size = Vector2i(1100, 720)
	var app: MainApp = load("res://src/Main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.seed_input.text = "12345"
	app.menu_new_game.pressed.emit()
	await process_frame
	_check(app.playing and not app.menu_root.visible, "nuova partita avviata dal menu")

	await _test_bloccato_pronto_assunto(app)
	await _nuova_partita(app)
	await _test_report_route_e_ritorno(app)
	await _nuova_partita(app)
	await _test_sedi_candidati_mancanti(app)
	await _nuova_partita(app)
	await _test_annullamento_sede(app)

	app.free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + ".manual"))
	print("Controlli eseguiti: %d" % checks)
	if failures == 0:
		print("TUTTI VERDI")
	else:
		print("FALLITI: %d" % failures)
	quit(1 if failures else 0)


func _nuova_partita(app: MainApp) -> void:
	app._hide_modal()
	app.seed_input.text = "12345"
	app._start_new_game()
	await process_frame


func _rete_completa(game) -> void:
	game.cash = 6000.0
	_check(game.buy_hq("hq_centro"), "fixture: sede acquistata")
	_check(game.manage_hq("hq_centro", "buy_van") and game.manage_hq("hq_centro", "hire"),
		"fixture: squadra operativa")
	game.submit_bid("station", game.rival_bid("station"))
	game.sign_agreement("gym")
	_check(bool(game._location("station")["unlocked"]) and bool(game._location("gym")["unlocked"]),
		"fixture: concessioni Stazione e Palestra attive")
	for target in ["station", "station", "gym"]:
		_check(game.manage_warehouse("hq_centro", "buy") and game.buy_machine(target, "hq_centro"),
			"fixture: macchina a " + target)


func _apri_concessioni(app: MainApp) -> void:
	if not app._network_open:
		app._show_network()
	app._on_network_tab_pressed(1)
	await process_frame
	await process_frame


func _refresh(app: MainApp) -> void:
	app._refresh_route()
	await process_frame
	await process_frame


# --- 1. Bloccato / Pronto / Assunto / Licenziamento senza incarico ----------
func _test_bloccato_pronto_assunto(app: MainApp) -> void:
	var game := app.game
	# Concessione scaduta per verificare che «Rinnova…» resti in cima.
	game.sign_agreement("gym")
	var concession: Dictionary = game._location("gym")["concessione"]
	concession["scade_al"] = game.day - 3
	concession["scaduta"] = true
	await _apri_concessioni(app)
	_check(app._network_tab == 1, "scheda Concessioni attiva")
	_check(_has_text(app.modal_panel, "Commerciale"), "blocco Commerciale visibile")
	_check(_has_text(app.modal_panel, "Bloccato"), "chip stato Bloccato mostrato")
	_check(_has_text(app.modal_panel, "1 sede operativa"), "requisito sede operativa mostrato")
	_check(_has_text(app.modal_panel, "3 distributori attivi su 2 concessioni"),
		"requisito distributori/concessioni mostrato")
	_check(_has_text(app.modal_panel, "Sedi operative 0 · Distributori attivi 0/3 · Concessioni attive 0/2"),
		"progresso requisiti dal core")
	_check(_has_text(app.modal_panel, "€14.00/giorno · ingresso €0.00"),
		"costo e nessun costo d'ingresso mostrati dal core")
	var hire := _find_button(app.modal_panel, "Assumi commerciale")
	_check(hire != null and hire.disabled and "€14.00/giorno" in hire.text,
		"assunzione bloccata con tariffa dal core")
	_check(hire != null and String(hire.get_meta("nav_key", "")) == "commercial_hire",
		"nav_key commercial_hire")
	_check(_find_by_nav(app.modal_panel, "commercial_start") == null,
		"nessun incarico disponibile da non assunto")
	_check(_concessions_visible_in_modal(app), "concessioni visibili nel modal (bloccato)")
	_check_renewals_before_commercial(app)
	_check(_modal_fit_error(app).is_empty(), "blocco compatto desktop: " + _modal_fit_error(app))
	_check(not _has_inner_scroll(app), "nessuno scroll interno in Concessioni (bloccato)")

	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	await _refresh(app)
	_check(_has_text(app.modal_panel, "Bloccato"), "chip Bloccato visibile in portrait")
	_check_renewals_before_commercial(app)
	_check(_concessions_visible_in_modal(app), "concessioni visibili in portrait (bloccato)")
	var portrait_err := _portrait_modal_error(app, false)
	_check(portrait_err.is_empty(), "portrait bloccato: " + portrait_err)
	root.size = Vector2i(1100, 720)
	await process_frame
	await process_frame
	await _refresh(app)

	# Pronto: nuova partita pulita (la Palestra scaduta resta nel test sopra),
	# soddisfatti i requisiti il CTA si abilita e mostra il costo.
	await _nuova_partita(app)
	game = app.game
	await _apri_concessioni(app)
	_rete_completa(game)
	await _refresh(app)
	var status_before: Dictionary = game.commerciale_status()
	_check(bool(status_before["unlocked"]) and bool(status_before["can_hire"]),
		"fixture: commerciale sbloccato e assumibile")
	_check(_has_text(app.modal_panel, "Pronto"), "chip stato Pronto mostrato")
	_check(not _has_text(app.modal_panel, "Bloccato"), "chip Bloccato assente quando pronto")
	_check(_has_text(app.modal_panel, "€14.00/giorno · ingresso €0.00"),
		"costo orario e ingresso visibili da pronto")
	hire = _find_button(app.modal_panel, "Assumi commerciale")
	_check(hire != null and not hire.disabled and "€14.00/giorno" in hire.text,
		"assunzione disponibile a €14/giorno (dal core)")
	_check(_concessions_visible_in_modal(app), "concessioni visibili nel modal (pronto)")
	_check(_modal_fit_error(app).is_empty(), "pronto compatto desktop: " + _modal_fit_error(app))
	_check(not _has_inner_scroll(app), "nessuno scroll interno in Concessioni (pronto)")
	if hire != null:
		hire.pressed.emit()
		await process_frame
		await process_frame
	_check(bool(game.commerciale_status()["hired"]), "core: commerciale assunto dal pulsante UI")
	_check(_has_text(app.modal_panel, "Assunto"), "chip stato Assunto mostrato")
	_check(not _has_text(app.modal_panel, "Pronto"), "chip Pronto assente da assunto")
	_check(_has_text(app.modal_panel, "€14.00/giorno"), "stipendio giornaliero dal core")
	_check(_find_by_nav(app.modal_panel, "commercial_fire") != null, "pulsante Licenzia con nav_key")
	_check(_has_text(app.modal_panel, "Sede"), "etichetta sede operativa presente")
	var site_pick := _find_option(app.modal_panel)
	_check(site_pick != null and site_pick.item_count == 1
		and String(site_pick.get_item_metadata(0)) == "hq_centro",
		"selettore limitato alla sede posseduta operativa")
	_check(site_pick != null and String(site_pick.get_meta("nav_key", "")) == "commercial_site",
		"nav_key commercial_site")
	var start := _find_button(app.modal_panel, "Avvia incarico")
	_check(start != null and not start.disabled
		and String(start.get_meta("nav_key", "")) == "commercial_start",
		"Avvia incarico disponibile con nav_key commercial_start")
	_check(_concessions_visible_in_modal(app), "concessioni visibili nel modal (assunto)")
	_check(_modal_fit_error(app).is_empty(), "assunto compatto desktop: " + _modal_fit_error(app))
	_check(not _has_inner_scroll(app), "nessuno scroll interno in Concessioni (assunto)")

	# Licenziamento senza incarico: immediato, con feedback, nessuna conferma.
	var fire := _find_by_nav(app.modal_panel, "commercial_fire") as Button
	if fire != null:
		fire.pressed.emit()
		await process_frame
		await process_frame
	_check(not bool(game.commerciale_status()["hired"]), "core: licenziamento immediato senza incarico")
	_check(_find_by_nav(app.modal_panel, "commercial_fire_confirm") == null,
		"nessuna conferma richiesta senza incarico in corso")
	_check(_has_text(app.modal_panel, "Commerciale licenziato: stipendio sospeso, sblocco conservato."),
		"feedback positivo del licenziamento")
	_check(_has_text(app.modal_panel, "Pronto"), "sblocco conservato dopo il licenziamento immediato")
	# Riassunzione possibile.
	hire = _find_button(app.modal_panel, "Assumi commerciale")
	_check(hire != null and not hire.disabled, "riassunzione disponibile dopo il licenziamento")
	app._hide_modal()
	await process_frame


# --- 2. Incarico, report, route confronto, conferma, vecchio report --------
func _test_report_route_e_ritorno(app: MainApp) -> void:
	var game := app.game
	_rete_completa(game)
	await _apri_concessioni(app)
	var hire := _find_button(app.modal_panel, "Assumi commerciale")
	_check(hire != null and not hire.disabled, "Assumi disponibile")
	if hire != null:
		hire.pressed.emit()
		await process_frame
		await process_frame
	_check(bool(game.commerciale_status()["hired"]), "core: commerciale assunto")
	var start := _find_by_nav(app.modal_panel, "commercial_start") as Button
	_check(start != null and not start.disabled, "Avvia incarico disponibile")
	if start != null:
		start.pressed.emit()
		await process_frame
		await process_frame
	var active: Dictionary = game.commerciale_status()["active_assignment"]
	_check(not active.is_empty(), "core: incarico avviato dalla UI")
	var due_day := int(active.get("due_day", 0)) if not active.is_empty() else 0
	_check(_has_text(app.modal_panel, "Incarico"), "chip stato Incarico mostrato")
	_check(not _has_text(app.modal_panel, "Assunto"), "chip Assunto sostituito da Incarico")
	_check(_has_text(app.modal_panel,
		"Incarico aziendale unico: Garage centrale · giorno di consegna %d · in corso" % due_day),
		"incarico in corso con giorno di consegna")
	_check(_has_text(app.modal_panel, "Il confronto delle offerte sarà disponibile al giorno di consegna."),
		"incarico in corso senza candidati pendenti")
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") == null,
		"nessun CTA confronto senza report")
	_check(_lot_buttons(app.modal_panel).is_empty(), "nessun candidato mostrato durante l'incarico")
	_check(not _has_text(app.modal_panel, "Vendite "), "nessuna stima pendente durante l'incarico")
	_check(_modal_fit_error(app).is_empty(), "incarico desktop: " + _modal_fit_error(app))
	_check(_concessions_visible_in_modal(app), "concessioni visibili durante l'incarico")

	# Conferma licenziamento durante l'incarico: annulla e annulla la conferma.
	var fire := _find_by_nav(app.modal_panel, "commercial_fire") as Button
	_check(fire != null, "Licenzia presente durante l'incarico")
	if fire != null:
		fire.pressed.emit()
		await process_frame
		await process_frame
	_check(bool(game.commerciale_status()["hired"]), "Licenzia con incarico non licenzia subito")
	_check(_has_text(app.modal_panel, "Licenziare? L'incarico in corso sarà annullato."),
		"richiesta conferma licenziamento")
	var confirm_btn := _find_by_nav(app.modal_panel, "commercial_fire_confirm") as Button
	var cancel_btn := _find_by_nav(app.modal_panel, "commercial_fire_cancel") as Button
	_check(confirm_btn != null and cancel_btn != null, "pulsanti Conferma e Annulla con nav_key")
	_check(_modal_fit_error(app).is_empty(), "conferma desktop: " + _modal_fit_error(app))
	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	await _refresh(app)
	_check(_has_text(app.modal_panel, "Licenziare? L'incarico in corso sarà annullato."),
		"conferma licenziamento visibile in portrait")
	var confirm_portrait := _portrait_modal_error(app, false)
	_check(confirm_portrait.is_empty(), "portrait conferma: " + confirm_portrait)
	cancel_btn = _find_by_nav(app.modal_panel, "commercial_fire_cancel") as Button
	if cancel_btn != null:
		cancel_btn.pressed.emit()
		await process_frame
		await process_frame
	root.size = Vector2i(1100, 720)
	await process_frame
	await process_frame
	await _refresh(app)
	_check(bool(game.commerciale_status()["hired"]), "Annulla mantiene il commerciale")
	_check(not (game.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
		"Annulla mantiene l'incarico in corso")
	_check(_find_by_nav(app.modal_panel, "commercial_fire_confirm") == null,
		"riga di conferma chiusa dopo Annulla")
	_check(_modal_fit_error(app).is_empty(), "incarico desktop dopo Annulla: " + _modal_fit_error(app))

	# Maturazione al giorno successivo: il report completato sblocca il CTA.
	game.advance_day()
	await process_frame
	await process_frame
	if not app._network_open:
		app._show_network()
		app._on_network_tab_pressed(1)
		await process_frame
	await _refresh(app)
	var status: Dictionary = game.commerciale_status()
	var report: Dictionary = status["report"]
	var report_candidates: Array = report.get("candidates", [])
	var resolved_day := int(report.get("resolved_day", 0))
	_check(bool(status["report_ready"]) and bool(report["completed"]),
		"fixture: report completato dopo il giorno")
	_check(report_candidates.size() == 2, "core: report con due opportunità")
	_check(_has_text(app.modal_panel, "Report pronto"), "stato Report pronto visibile in Concessioni")
	_check(_has_text(app.modal_panel,
		"Report pronto · giorno %d · Garage centrale · 2 opportunità" % resolved_day),
		"riepilogo report con data in Concessioni")
	var open_cta := _find_by_nav(app.modal_panel, "commercial_report_open") as Button
	_check(open_cta != null and not open_cta.disabled and "Apri confronto" in open_cta.text,
		"CTA Apri confronto presente e abilitato")
	_check(open_cta != null and open_cta.get_meta("commercial_report_cta", false)
		and open_cta.get_global_rect().size.y >= 30.0,
		"CTA Apri confronto evidente (meta e altezza)")
	_check(_lot_buttons(app.modal_panel).is_empty(),
		"nessun candidato inline: il confronto vive nella route dedicata")
	_check(_lot_buttons(app.modal_panel).is_empty() and not _has_text(app.modal_panel, "Vendite "),
		"nessuna stima inline prima di Apri confronto")
	_check(_concessions_visible_in_modal(app), "concessioni visibili con report pronto")
	_check(_modal_fit_error(app).is_empty(), "report pronto in Concessioni desktop: " + _modal_fit_error(app))
	_check(not _has_inner_scroll(app), "nessuno scroll interno in Concessioni con report pronto")

	# Portrait della scheda Concessioni con report pronto.
	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	await _refresh(app)
	_check(_has_text(app.modal_panel, "Report pronto"), "Report pronto visibile in portrait")
	var portrait_list := _portrait_modal_error(app, false)
	_check(portrait_list.is_empty(), "portrait Concessioni report pronto: " + portrait_list)
	root.size = Vector2i(1100, 720)
	await process_frame
	await process_frame
	await _refresh(app)

	# --- Route dedicata: Confronto commerciale ---
	open_cta = _find_by_nav(app.modal_panel, "commercial_report_open") as Button
	if open_cta != null:
		open_cta.pressed.emit()
		await process_frame
		await process_frame
	_check(String(app._route.get("key", "")) == "commercial_report",
		"Apri confronto apre la route commercial_report")
	_check(_has_text(app.modal_panel, "Confronto commerciale"), "titolo confronto commerciale")
	_check(_has_text(app.modal_panel, "Report pronto"), "chip Report pronto nel confronto")
	_check(_has_text(app.modal_panel,
		"Report incarico · giorno %d · Garage centrale" % resolved_day),
		"intestazione report con giorno e sede")
	_verifica_confronto_desktop(app, report, report_candidates)

	# Portrait del confronto: schede affiancate, unico scroll, target ≥44.
	root.size = Vector2i(430, 930)
	await process_frame
	await process_frame
	await _refresh(app)
	_check(String(app._route.get("key", "")) == "commercial_report", "confronto resta aperto in portrait")
	var cards_portrait := _cards(app.modal_panel)
	_check(cards_portrait.size() == 2, "due schede in portrait")
	if cards_portrait.size() == 2:
		var a := cards_portrait[0].get_global_rect()
		var b := cards_portrait[1].get_global_rect()
		_check(is_equal_approx(a.position.y, b.position.y) and a.position.x < b.position.x,
			"schede affiancate nello stesso ordine in portrait")
	var portrait_report := _portrait_modal_error(app, false)
	_check(portrait_report.is_empty(), "portrait confronto: " + portrait_report)
	_check(_find_button(app.modal_panel, "Torna a Concessioni") != null,
		"ritorno a Concessioni visibile in portrait")
	root.size = Vector2i(1100, 720)
	await process_frame
	await process_frame
	await _refresh(app)

	# Apri lotto -> lotto -> ritorno al confronto -> ritorno a Concessioni.
	var lot_buttons := _lot_buttons(app.modal_panel)
	_check(lot_buttons.size() == report_candidates.size() and lot_buttons.size() == 2,
		"una azione Apri lotto per ogni opportunità del report")
	if lot_buttons.size() >= 1:
		var first_candidate := report_candidates[0] as Dictionary
		var first_id := String(first_candidate["id"])
		_check(String(lot_buttons[0].get_meta("commercial_lot_id")) == first_id,
			"Apri lotto collegato all'ID del lotto candidato")
		_check(String(lot_buttons[0].get_meta("nav_key", "")) == "commercial_lot:" + first_id,
			"nav_key commercial_lot:<id>")
		lot_buttons[0].pressed.emit()
		await process_frame
		await process_frame
		_check(app.modal_loc_id == first_id and app.modal_panel.visible,
			"Apri lotto porta al lotto candidato " + first_id)
		app._close_surface()
		await process_frame
		await process_frame
		_check(String(app._route.get("key", "")) == "commercial_report",
			"la chiusura del lotto torna al confronto")
		_check(_lot_buttons(app.modal_panel).size() == 2, "confronto ancora presente al ritorno")
	var back := _find_by_nav(app.modal_panel, "commercial_report_back") as Button
	_check(back != null and "Torna a Concessioni" in back.text,
		"CTA Torna a Concessioni con nav_key commercial_report_back")
	if back != null:
		back.pressed.emit()
		await process_frame
		await process_frame
	_check(app._network_open and app._network_tab == 1,
		"Torna a Concessioni riporta a Rete → Concessioni")
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") != null,
		"report ancora consultabile dopo il ritorno")

	# --- Report legacy (senza chiavi additive): niente €0 / cassa insufficiente ---
	var backup: Dictionary = game.commerciale.duplicate(true)
	var legacy: Dictionary = game.commerciale["last_report"].duplicate(true)
	legacy.erase("recommendation_note")
	legacy.erase("alternative_reason")
	for raw_entry in legacy["candidates"]:
		var entry: Dictionary = raw_entry
		for key in ["total_cash_required", "contract_cash_required", "machine_cost", "affordable_total",
				"cash_shortfall", "cash_available", "minimum_winning_bid", "contract_cost",
				"total_entry_cost", "affordable_contract"]:
			entry.erase(key)
		var assumptions: Dictionary = entry["assumptions"]
		assumptions["stock_cost_basis"] = "stock_unit_cost del prodotto con gli eventi pianificati del giorno"
	game.commerciale["last_report"] = legacy
	await _refresh(app)
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") != null, "report legacy ancora apribile")
	open_cta = _find_by_nav(app.modal_panel, "commercial_report_open") as Button
	if open_cta != null:
		open_cta.pressed.emit()
		await process_frame
		await process_frame
	_check(String(app._route.get("key", "")) == "commercial_report", "route aperta per report legacy")
	_check(not _has_text(app.modal_panel, "Cassa 0.00"), "legacy: nessuna cassa €0")
	_check(not _has_text(app.modal_panel, "mancano 0.00"), "legacy: nessun mancano €0")
	_check(not _has_text(app.modal_panel, "insufficiente"), "legacy: nessuna cassa insufficiente")
	_check(not _has_text(app.modal_panel, "stock_unit_cost"), "legacy: nessun identificatore tecnico")
	_check(_has_text(app.modal_panel, "costo unitario delle scorte"), "legacy: costo scorte tradotto in italiano")
	_check(_has_text(app.modal_panel, "Ipotesi"), "legacy: ipotesi presenti")
	_check(_modal_fit_error(app, true).is_empty(), "legacy desktop: " + _modal_fit_error(app, true))
	var legacy_back := _find_by_nav(app.modal_panel, "commercial_report_back") as Button
	if legacy_back != null:
		legacy_back.pressed.emit()
		await process_frame
		await process_frame
	game.commerciale = backup
	await _refresh(app)

	# --- Nuovo incarico con vecchio report ancora valido ---
	var start2 := _find_by_nav(app.modal_panel, "commercial_start") as Button
	_check(start2 != null and not start2.disabled, "Avvia incarico disponibile con report pronto")
	if start2 != null:
		start2.pressed.emit()
		await process_frame
		await process_frame
	var active2: Dictionary = game.commerciale_status()["active_assignment"]
	_check(not active2.is_empty(), "core: secondo incarico avviato con report presente")
	var due2 := int(active2.get("due_day", 0)) if not active2.is_empty() else 0
	_check(_has_text(app.modal_panel, "Incarico"), "chip Incarico dopo il nuovo avvio")
	_check(_has_text(app.modal_panel,
		"Incarico aziendale unico: Garage centrale · giorno di consegna %d · in corso" % due2),
		"nuovo incarico in corso")
	_check(_has_text(app.modal_panel,
		"Report precedente · giorno %d · Garage centrale · 2 opportunità" % resolved_day),
		"vecchio report mostrato durante il nuovo incarico con la sua data")
	var prev_cta := _find_by_nav(app.modal_panel, "commercial_report_open") as Button
	_check(prev_cta != null, "Apri confronto disponibile per il report precedente valido")
	_check(_modal_fit_error(app).is_empty(), "incarico con report precedente: " + _modal_fit_error(app))
	_check(not _has_inner_scroll(app), "nessuno scroll interno con report precedente")
	if prev_cta != null:
		prev_cta.pressed.emit()
		await process_frame
		await process_frame
	_check(String(app._route.get("key", "")) == "commercial_report", "route aperta per report precedente")
	_check(_has_text(app.modal_panel, "Report precedente"), "chip Report precedente nel confronto")
	_check(_has_text(app.modal_panel,
		"Report incarico · giorno %d · Garage centrale" % resolved_day),
		"data del report precedente nel confronto")
	_check(_has_text(app.modal_panel,
		"Nuovo incarico in corso: Garage centrale · consegna giorno %d." % due2),
		"nota nuovo incarico in corso nel confronto")
	_check(_modal_fit_error(app, true).is_empty(), "confronto precedente desktop: " + _modal_fit_error(app, true))
	var report_scroll := _find_report_scroll(app.modal_panel)
	_check(report_scroll != null and report_scroll.size.y >= 200.0,
		"scroll del confronto ampio (non ~92 px)")
	var prev_back := _find_by_nav(app.modal_panel, "commercial_report_back") as Button
	if prev_back != null:
		prev_back.pressed.emit()
		await process_frame
		await process_frame
	_check(app._network_open and app._network_tab == 1, "ritorno a Concessioni dal report precedente")

	# Il secondo lotto non deve sparire quando se ne aggiudica uno.
	var first_candidate_id := String((report_candidates[0] as Dictionary)["id"])
	var second_candidate_id := String((report_candidates[1] as Dictionary)["id"])
	var first_loc: Dictionary = game._location(first_candidate_id)
	var second_loc: Dictionary = game._location(second_candidate_id)
	var unlocked_before := bool(first_loc["unlocked"])
	var second_unlocked_before := bool(second_loc["unlocked"])
	first_loc["unlocked"] = true
	await _refresh(app)
	prev_cta = _find_by_nav(app.modal_panel, "commercial_report_open") as Button
	_check(prev_cta != null, "report consultabile con un lotto ancora disponibile")
	if prev_cta != null:
		prev_cta.pressed.emit()
		await process_frame
		await process_frame
		_check(_has_text(app.modal_panel, "Già assegnato"), "lotto aggiudicato riconoscibile nel confronto")
		_check(_find_by_nav(app.modal_panel, "commercial_lot:" + second_candidate_id) != null,
			"il lotto alternativo resta apribile")
		prev_back = _find_by_nav(app.modal_panel, "commercial_report_back") as Button
		if prev_back != null:
			prev_back.pressed.emit()
			await process_frame
			await process_frame
	second_loc["unlocked"] = true
	await _refresh(app)
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") == null,
		"report senza lotti disponibili: CTA nascosto")
	_check(_has_text(app.modal_panel, "Il report precedente non è più valido"), "motivo non validità mostrato")
	first_loc["unlocked"] = unlocked_before
	second_loc["unlocked"] = second_unlocked_before
	await _refresh(app)
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") != null,
		"report precedente valido di nuovo dopo il ripristino della fixture")

	# --- Conferma licenziamento con incarico in corso ---
	fire = _find_by_nav(app.modal_panel, "commercial_fire") as Button
	if fire != null:
		fire.pressed.emit()
		await process_frame
		await process_frame
	confirm_btn = _find_by_nav(app.modal_panel, "commercial_fire_confirm") as Button
	_check(confirm_btn != null, "richiesta conferma con incarico e report precedente")
	if confirm_btn != null:
		confirm_btn.pressed.emit()
		await process_frame
		await process_frame
	_check(not bool(game.commerciale_status()["hired"]), "core: licenziamento confermato dalla UI")
	_check((game.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
		"core: incarico annullato dal licenziamento")
	_check(_has_text(app.modal_panel, "Pronto"), "chip Pronto dopo il licenziamento")
	_check(_has_text(app.modal_panel, "Incarico annullato"), "feedback annullamento incarico")
	_check(_has_text(app.modal_panel, "commerciale licenziato"), "motivo annullamento dal core")
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") == null,
		"nessun confronto dopo l'annullamento")
	_check(_modal_fit_error(app).is_empty(), "dopo licenziamento desktop: " + _modal_fit_error(app))
	_check(_concessions_visible_in_modal(app), "concessioni visibili dopo il licenziamento")

	# Licenziamento di nuovo senza incarico: nessuna conferma, feedback.
	hire = _find_button(app.modal_panel, "Assumi commerciale")
	if hire != null:
		hire.pressed.emit()
		await process_frame
		await process_frame
	fire = _find_by_nav(app.modal_panel, "commercial_fire") as Button
	if fire != null:
		fire.pressed.emit()
		await process_frame
		await process_frame
	_check(not bool(game.commerciale_status()["hired"]), "secondo licenziamento immediato")
	_check(_has_text(app.modal_panel, "Commerciale licenziato: stipendio sospeso, sblocco conservato."),
		"feedback licenziamento immediato")
	app._hide_modal()
	await process_frame


func _verifica_confronto_desktop(app: MainApp, report: Dictionary, report_candidates: Array) -> void:
	var cards := _cards(app.modal_panel)
	_check(cards.size() == 2, "due schede opportunità nel confronto")
	if cards.size() == 2:
		var a := cards[0].get_global_rect()
		var b := cards[1].get_global_rect()
		_check(is_equal_approx(a.position.y, b.position.y) and a.position.x < b.position.x,
			"schede affiancate e confrontabili")
		_check(String(cards[0].get_meta("commercial_card", "")) == String((report_candidates[0] as Dictionary)["id"])
			and String(cards[1].get_meta("commercial_card", "")) == String((report_candidates[1] as Dictionary)["id"]),
			"stesso ordine del report del core")
		var recommended_id := String(report.get("recommended_id", ""))
		var first_recommended := String(cards[0].get_meta("commercial_card", "")) == recommended_id
		_check(bool(cards[0].get_meta("commercial_recommended", false)) == first_recommended
			and bool(cards[1].get_meta("commercial_recommended", false)) != first_recommended,
			"etichetta migliore stima sulla candidata raccomandata")
		for i in range(2):
			var candidate := report_candidates[i] as Dictionary
			var card := cards[i]
			var name := String(candidate.get("name", candidate.get("id", "")))
			var margin := float(candidate.get("estimated_daily_margin", 0.0))
			var sales := int(candidate.get("estimated_sales", 0))
			var break_raw: Variant = candidate.get("break_even_units", null)
			var costs := float(candidate.get("estimated_daily_cost", 0.0))
			_check(_card_has_text(card, name), "scheda %d: nome opportunità" % i)
			_check(_card_has_text(card, "%+.2f €/g" % margin), "scheda %d: KPI margine operativo con segno" % i)
			_check(_card_has_text(card, "Margine operativo"), "scheda %d: etichetta margine operativo" % i)
			if break_raw != null:
				_check(_card_has_text(card, "Vendite %d/g · pareggio %d/g" % [sales, int(break_raw)]),
					"scheda %d: KPI vendite/pareggio" % i)
				var delta := sales - int(break_raw)
				if delta > 0:
					_check(_card_has_text(card, "sopra +%d" % delta), "scheda %d: segno sopra pareggio" % i)
				elif delta < 0:
					_check(_card_has_text(card, "sotto %d" % delta), "scheda %d: segno sotto pareggio" % i)
				else:
					_check(_card_has_text(card, "a pareggio"), "scheda %d: a pareggio" % i)
			else:
				_check(_card_has_text(card, "pareggio n/d"), "scheda %d: pareggio non derivabile" % i)
			_check(_card_has_text(card, "Costi %.2f €/g" % costs), "scheda %d: KPI costi" % i)
			var total_cash := float(candidate.get("total_cash_required", 0.0))
			if total_cash > 0.005:
				_check(_card_has_text(card, "Cassa %.2f €" % total_cash), "scheda %d: cassa richiesta" % i)
				if bool(candidate.get("affordable_total", false)):
					_check(_card_has_text(card, "accessibile"), "scheda %d: accessibilità cassa" % i)
				elif float(candidate.get("cash_shortfall", 0.0)) > 0.005:
					_check(_card_has_text(card, "mancano %.2f €" % float(candidate.get("cash_shortfall", 0.0))),
						"scheda %d: mancanza cassa" % i)
			var tooltip := String(card.tooltip_text)
			_check(tooltip.contains("Cassa richiesta"), "scheda %d: tooltip cassa (contratto + macchina)" % i)
			_check(tooltip.contains("Cassa al momento del rapporto"), "scheda %d: qualifier cassa al momento del rapporto" % i)
			if String(candidate.get("tipo", "")) == "pubblico":
				_check(tooltip.contains("Offerta minima per vincere il bando"),
					"scheda %d: offerta minima bando nel tooltip" % i)
		var rec_card := cards[0] if first_recommended else cards[1]
		var alt_card := cards[1] if first_recommended else cards[0]
		_check(_card_has_text(rec_card, "Migliore stima"), "scheda raccomandata: etichetta Migliore stima")
		_check(_card_has_text(alt_card, "Alternativa"), "scheda alternativa: etichetta Alternativa")
	var alt_reason_core := String(report.get("alternative_reason", ""))
	if not alt_reason_core.is_empty():
		var short_reason := alt_reason_core.replace(" (contratto + macchina)", "")
		_check(_has_text(app.modal_panel, "Alternativa · " + short_reason),
			"motivo dell'alternativa dal core mostrato")
	var rec_note_core := String(report.get("recommendation_note", ""))
	if not rec_note_core.is_empty():
		_check(_has_text(app.modal_panel, "cassa al momento del rapporto"),
			"nota cassa con qualifier al momento del rapporto")
		_check(not _has_text(app.modal_panel, "cassa attuale"),
			"nessun riferimento a cassa attuale nella nota")
	_check(_has_text(app.modal_panel, "Ipotesi (giorno %d)" % int(report.get("resolved_day", 0))),
		"ipotesi con giorno del report")
	_check(_has_text(app.modal_panel, "costo unitario delle scorte"), "ipotesi: costo scorte in italiano")
	_check(not _has_text(app.modal_panel, "stock_unit_cost"), "nessun identificatore tecnico stock_unit_cost")
	_check(_has_text(app.modal_panel, "Stime non garantite"), "avvertenza non garanzia dal core")

	# Scroll dedicato ampio: mai un riquadro da ~92 px; contenuto tipico visibile.
	_check(_modal_fit_error(app, true).is_empty(), "confronto desktop: " + _modal_fit_error(app, true))
	var scroll := _find_report_scroll(app.modal_panel)
	_check(scroll != null, "scroll dedicato del confronto presente su desktop")
	if scroll != null:
		_check(scroll.size.y >= 200.0, "scroll del confronto ampio (%.1f px)" % scroll.size.y)
		var inner := scroll.get_child(0) as Control
		_check(inner != null and inner.get_combined_minimum_size().y <= scroll.size.y + 2.0,
			"confronto interamente visibile senza scorrere: %.1f <= %.1f"
			% [inner.get_combined_minimum_size().y if inner != null else -1.0, scroll.size.y])
		_check(app.modal_panel.get_global_rect().encloses(scroll.get_global_rect()),
			"scroll del confronto dentro il pannello")
	_check(app.modal_panel.size.y <= 490.5, "modal confronto entro 490 px (%.1f)" % app.modal_panel.size.y)


# --- 3. Sedi operative e candidati mancanti --------------------------------
func _test_sedi_candidati_mancanti(app: MainApp) -> void:
	var game := app.game
	_rete_completa(game)
	_check(game.assumi_commerciale(), "fixture: commerciale assunto")
	# Sede posseduta ma non operativa (nessuna squadra): nessuna selezione.
	game.hq_sites["hq_centro"]["staff"] = 0
	await _apri_concessioni(app)
	_check(_has_text(app.modal_panel, "Nessuna sede operativa disponibile per l'incarico."),
		"feedback assenza sede operativa")
	_check(_find_option(app.modal_panel) == null, "nessun selettore senza sedi operative")
	_check(_find_by_nav(app.modal_panel, "commercial_start") == null,
		"nessun avvio incarico senza sedi operative")
	_check(_modal_fit_error(app).is_empty(), "assenza sede desktop: " + _modal_fit_error(app))

	# Sede operativa ripristinata, ma nessun candidato raggiungibile: il core
	# rifiuta l'incarico e la UI mostra il feedback di assenza candidati.
	game.hq_sites["hq_centro"]["staff"] = 1
	for loc in game.locations:
		loc["unlocked"] = true
	await _refresh(app)
	_check(not _has_text(app.modal_panel, "Report pronto"),
		"nessun riepilogo report senza report")
	var start := _find_by_nav(app.modal_panel, "commercial_start") as Button
	_check(start != null and not start.disabled, "Avvia incarico disponibile con sede operativa")
	if start != null:
		start.pressed.emit()
		await process_frame
		await process_frame
	_check(_has_text(app.modal_panel, "Nessun candidato sufficiente per l'incarico"),
		"feedback assenza candidati su incarico rifiutato")
	_check((game.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
		"core: nessun incarico avviato senza candidati")
	app._hide_modal()
	await process_frame


# --- 4. Annullamento lato core: sede non più operativa ----------------------
func _test_annullamento_sede(app: MainApp) -> void:
	var game := app.game
	_rete_completa(game)
	_check(game.assumi_commerciale(), "fixture: commerciale assunto (annullamento)")
	await _apri_concessioni(app)
	var start := _find_by_nav(app.modal_panel, "commercial_start") as Button
	if start != null:
		start.pressed.emit()
		await process_frame
		await process_frame
	_check(not (game.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
		"fixture: incarico avviato")
	game.hq_sites["hq_centro"]["staff"] = 0
	game.advance_day()
	await process_frame
	await process_frame
	await _refresh(app)
	_check((game.commerciale_status()["active_assignment"] as Dictionary).is_empty(),
		"core: incarico annullato alla perdita della sede")
	_check(_has_text(app.modal_panel, "Incarico annullato"), "feedback annullamento da sede non operativa")
	_check(_has_text(app.modal_panel, "sede non più operativa"), "motivo annullamento dal core")
	_check(_has_text(app.modal_panel, "Nessuna sede operativa disponibile per l'incarico."),
		"avviso assenza sede dopo annullamento")
	_check(_has_text(app.modal_panel, "Assunto"), "commerciale resta assunto dopo annullamento")
	_check(_find_by_nav(app.modal_panel, "commercial_report_open") == null,
		"nessun confronto dopo annullamento")
	_check(_modal_fit_error(app).is_empty(), "annullamento sede desktop: " + _modal_fit_error(app))
	app._hide_modal()
	await process_frame


# --- Helper di verifica -----------------------------------------------------
func _check(cond: bool, message: String) -> void:
	checks += 1
	if cond:
		return
	failures += 1
	print("  FAIL: " + message)


func _has_text(parent: Node, needle: String) -> bool:
	for node in parent.find_children("*", "Label", true, false):
		if node.visible and needle in node.text:
			return true
	for node in parent.find_children("*", "Button", true, false):
		if node.visible and needle in node.text:
			return true
	return false


func _card_has_text(card: Control, needle: String) -> bool:
	for node in card.find_children("*", "Label", true, false):
		if node.visible and needle in node.text:
			return true
	for node in card.find_children("*", "Button", true, false):
		if node.visible and needle in node.text:
			return true
	return false


func _find_button(parent: Node, needle: String) -> Button:
	for node in parent.find_children("*", "Button", true, false):
		var button := node as Button
		if button.visible and needle in button.text:
			return button
	return null


func _descendant_button(parent: Node, needle: String) -> Button:
	if parent is Button and needle in parent.text:
		return parent as Button
	return _find_button(parent, needle)


func _find_by_nav(parent: Node, key: String) -> Control:
	for node in parent.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.visible:
			continue
		if control.has_meta("nav_key") and String(control.get_meta("nav_key")) == key:
			return control
	return null


func _find_option(parent: Node) -> OptionButton:
	for node in parent.find_children("*", "OptionButton", true, false):
		if node.visible:
			return node as OptionButton
	return null


func _lot_buttons(parent: Node) -> Array[Button]:
	var result: Array[Button] = []
	for node in parent.find_children("*", "Button", true, false):
		var button := node as Button
		if button.visible and button.has_meta("commercial_lot_id"):
			result.append(button)
	return result


func _cards(parent: Node) -> Array[Control]:
	var result: Array[Control] = []
	for node in parent.find_children("*", "Control", true, false):
		var control := node as Control
		if control.visible and control.has_meta("commercial_card"):
			result.append(control)
	return result


func _find_report_scroll(parent: Node) -> ScrollContainer:
	for node in parent.find_children("*", "ScrollContainer", true, false):
		var scroll := node as ScrollContainer
		if scroll.visible and scroll.has_meta("nav_key") \
				and String(scroll.get_meta("nav_key")) == "commercial_report_scroll":
			return scroll
	return null


func _has_inner_scroll(app: MainApp) -> bool:
	for node in app.modal_panel.find_children("*", "ScrollContainer", true, false):
		var scroll := node as ScrollContainer
		if scroll.is_visible_in_tree() and scroll.size.y > 1.0:
			return true
	return false


func _concessions_visible_in_modal(app: MainApp) -> bool:
	var modal_rect: Rect2 = app.modal_panel.get_global_rect()
	var found := 0
	for node in app.modal_panel.find_children("*", "Label", true, false):
		var label := node as Label
		if label.visible and "· Margine" in label.text:
			found += 1
			if not modal_rect.encloses(label.get_global_rect()):
				return false
	return found > 0


func _check_renewals_before_commercial(app: MainApp) -> void:
	var block: Control = null
	for node in app.modal_panel.find_children("*", "Control", true, false):
		if node.has_meta("commercial_block"):
			block = node as Control
			break
	if block == null:
		_check(false, "blocco Commerciale presente")
		return
	var parent := block.get_parent() as Control
	var renew_idx := -1
	var commercial_idx := -1
	for i in range(parent.get_child_count()):
		var child := parent.get_child(i)
		if _descendant_button(child, "Rinnova…") != null and renew_idx < 0:
			renew_idx = i
		if child == block:
			commercial_idx = i
	_check(renew_idx >= 0, "blocco rinnovi presente nella scheda Concessioni")
	_check(renew_idx < commercial_idx, "i rinnovi restano in cima, prima del Commerciale")


func _modal_fit_error(app: MainApp, allow_scroll := false) -> String:
	var modal: Control = app.modal_panel
	if not modal.visible:
		return "modal non visibile."
	var scrolls: Array[ScrollContainer] = []
	for node in modal.find_children("*", "ScrollContainer", true, false):
		var sc := node as ScrollContainer
		if sc.is_visible_in_tree() and sc.size.y > 1.0:
			scrolls.append(sc)
	for sc in scrolls:
		var inner := sc.get_child(0) as Control if sc.get_child_count() > 0 else null
		if allow_scroll and (sc.size.y < 90.0 or not modal.get_global_rect().encloses(sc.get_global_rect())):
			return "area scorrevole troppo piccola o fuori pannello."
		if not allow_scroll and inner != null and inner.get_combined_minimum_size().y > sc.size.y + 8.0:
			return "ScrollContainer interno oltre l'altezza visibile (%.1f > %.1f + 8)." \
					% [inner.get_combined_minimum_size().y, sc.size.y]
	if not allow_scroll and not scrolls.is_empty():
		return "ScrollContainer annidato nel modal nel caso tipico (%d)." % scrolls.size()
	if modal.size.y > 490.5:
		return "il modal supera i 490 px di altezza (%.1f)." % modal.size.y
	if modal.get_child_count() == 0:
		return "modal vuoto."
	var content := modal.get_child(0) as Control
	if content == null:
		return "contenuto del modal non trovato."
	var bottom := 0.0
	for node in content.get_children():
		var child := node as Control
		if child == null or not child.visible:
			continue
		bottom = maxf(bottom, child.position.y + child.size.y)
	if bottom > content.size.y + 2.0:
		return "contenuto oltre l'altezza del modal (%.1f > %.1f)." % [bottom, content.size.y]
	return ""


func _portrait_modal_error(app: MainApp, allow_scroll := false) -> String:
	var modal: Rect2 = app.modal_panel.get_global_rect()
	var vp: Rect2 = app.get_viewport_rect()
	if not vp.encloses(modal):
		return "modale oltre il viewport."
	var scrolls: Array[ScrollContainer] = []
	for node in app.modal_panel.find_children("*", "ScrollContainer", true, false):
		var sc := node as ScrollContainer
		if sc.is_visible_in_tree() and sc.size.y > 1.0:
			scrolls.append(sc)
	if scrolls.size() != 1:
		return "in portrait serve solo lo scroll di sicurezza esterno (%d)." % scrolls.size()
	var scroll := scrolls[0]
	var content := scroll.get_child(0) as Control
	if not allow_scroll and content.get_combined_minimum_size().y > scroll.size.y + 2.0:
		return "il contenuto tipico deve essere leggibile senza scorrere."
	for node in app.modal_panel.find_children("*", "Button", true, false):
		var button := node as Button
		if button.visible and (button.size.y < 44.0 or button.get_global_rect().end.x > modal.end.x):
			return "target touch troppo piccolo o fuori pannello: " + String(button.text)
	for node in app.modal_panel.find_children("*", "OptionButton", true, false):
		var option := node as OptionButton
		if option.visible and (option.size.y < 44.0 or option.get_global_rect().end.x > modal.end.x):
			return "selettore sede troppo piccolo o fuori pannello."
	return ""
