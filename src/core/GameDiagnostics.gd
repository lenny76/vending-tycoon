extends RefCounted

const STATE := preload("res://src/core/GameState.gd")
const SAVE := preload("res://src/core/SaveSystem.gd")
const DATA := preload("res://src/core/GameData.gd")


## Formato condivisibile: metadati e stato in italiano, chiavi delle metriche
## interne come in GameState (es. income_total, teams, reachable, can_afford).
## `sedi` segue il catalogo del mondo; `consegne` riporta l'esito effettivo
## previsto e, separatamente, costi e numero di soste del preventivo.
## `avvisi` contiene code/severity/message; `ok` ignora le note informative.
## Tutto è JSON, senza log, percorsi locali o dati estranei alla partita.
static func build_report(game: STATE) -> Dictionary:
	var sedi := []
	for id in game.owned_hq_ids():
		var offer := game.hq_offer(id)
		var coverage := game.hq_coverage(id)
		var bands := {}
		for band in [100, 85, 70, 55]:
			bands[str(band)] = int(coverage["bands"].get(band, 0))
		sedi.append({
			"id": id, "nome": offer["name"], "livello": offer["level"],
			"raggio": offer["radius"], "risorse": offer["resources"], "teams": offer["teams"],
			"team_shortage": game.hq_team_shortage(id), "team_issue": game.hq_team_issue(id),
			"costo_giornaliero": offer["daily_cost"],
			"copertura": {"bands": bands, "reachable": coverage["reachable"], "locations": coverage["locations"]},
		})
	var rete := _location_summary(game)
	var consegne := _delivery_summary(game)
	var settimana := game.weekly_balance()
	settimana.erase("days")
	var eventi := []
	for evento in game.active_events():
		eventi.append({"id": evento["id"], "nome": evento["name"]})
	var avvisi := _warnings(game, sedi, rete, consegne)
	return {
		"versione_progetto": str(ProjectSettings.get_setting("application/config/version", "")),
		"schema_version": SAVE.SCHEMA_VERSION, "world_version": game.world_version,
		"giorno": game.day, "cassa": game.cash, "reputazione": game.reputation,
		"seme": game.seed, "bancarotta": game.bankrupt,
		"contabilita": game.accounting_summary(), "bilancio_settimanale": settimana,
		"sedi": sedi, "concessioni": rete["concessioni"], "distributori": rete["distributori"],
		"locazioni_con_problemi": rete["locazioni_con_problemi"], "consegne": consegne,
		"eventi": eventi, "avvisi": avvisi, "ok": issue_count(avvisi) == 0,
	}


static func _location_summary(game: STATE) -> Dictionary:
	var concessioni := {"attive": 0, "scadute_o_sospese": 0}
	var distributori := {"installati": 0, "guasti": 0, "vuoti": 0, "scorte_basse": 0}
	var problemi := []
	for loc in game.locations:
		var sospesa: bool = loc["unlocked"] and not game._concession_operates_on(loc, game.day)
		if loc["unlocked"]:
			var key := "scadute_o_sospese" if sospesa else "attive"
			concessioni[key] += 1
		var anomalie := []
		if sospesa:
			anomalie.append("concessione scaduta o sospesa")
		for slot in range(loc["machines"].size()):
			var m: Dictionary = loc["machines"][slot]
			var stock := int(m["stock"])
			distributori["installati"] += 1
			if m["broken"]:
				distributori["guasti"] += 1
				anomalie.append("distributore %d guasto" % (slot + 1))
			if stock == 0:
				distributori["vuoti"] += 1
				anomalie.append("distributore %d vuoto" % (slot + 1))
			elif stock <= DATA.MACHINE_CAPACITY / 4.0:
				distributori["scorte_basse"] += 1
				anomalie.append("distributore %d con scorte basse (%d)" % [slot + 1, stock])
		if not anomalie.is_empty():
			problemi.append({"id": loc["id"], "nome": loc["name"], "problemi": anomalie})
	return {"concessioni": concessioni, "distributori": distributori, "locazioni_con_problemi": problemi}


static func _delivery_summary(game: STATE) -> Dictionary:
	var out := {
		"giorno": game.day + 1, "disponibile": false, "motivo": "",
		"teams": 0, "requested": 0, "covered": 0, "missed": [], "missed_by_reason": {},
		"covered_clients": [],
		"stops": 0, "planned_stops": 0, "units": 0, "needed": 0, "stock_cost": 0.0,
		"transport_cost": 0.0, "cost": 0.0, "can_afford": true,
	}
	if game.bankrupt:
		out["motivo"] = "La partita è in bancarotta."
		return out
	if not DATA.is_expanded_world(game.world_version):
		out["motivo"] = "Le consegne automatiche non sono disponibili in questo mondo."
		return out
	# Il preventivo gestisce anche una rete vuota: conserva i clienti
	# candidati e il vero motivo per cui non saranno serviti.
	var plan := game.delivery_capacity(game.day + 1)
	var actual: Dictionary = plan["effective"]
	out["disponibile"] = game.has_hq()
	if not out["disponibile"]:
		out["motivo"] = "Nessuna sede acquistata."
	for key in ["teams", "requested", "needed", "stock_cost", "transport_cost", "cost", "can_afford"]:
		out[key] = plan[key]
	for key in ["covered", "missed", "units"]:
		out[key] = actual[key]
	out["planned_stops"] = plan["stops"].size()
	out["stops"] = actual["stops"].size()
	var reasons: Dictionary = out["missed_by_reason"]
	var missed_ids := {}
	for row in actual["missed"]:
		var reason: String = row["reason"]
		reasons[reason] = int(reasons.get(reason, 0)) + 1
		missed_ids[row["id"]] = true
	for customer in plan["customers"]:
		if not missed_ids.has(customer["id"]):
			out["covered_clients"].append({"id": customer["id"], "name": customer["name"]})
	return out


static func collect_warnings(game: STATE) -> Array:
	return build_report(game)["avvisi"]


static func _warnings(game: STATE, sedi: Array, rete: Dictionary, consegne: Dictionary) -> Array:
	var avvisi := []
	if game.bankrupt:
		avvisi.append(_warning("bancarotta", "errore", "La partita è in bancarotta."))
	if (game.world_version != DATA.LEGACY_WORLD and not DATA.is_expanded_world(game.world_version)) \
			or sedi.size() != game.hq_sites.size():
		avvisi.append(_warning("mondo_incoerente", "errore", "Il mondo o le sedi non corrispondono al catalogo."))
	if sedi.is_empty():
		avvisi.append(_warning("nessuna_sede", "info", "Nessuna sede acquistata."))
	for sede in sedi:
		var nome: String = sede["nome"]
		if not String(sede["team_issue"]).is_empty():
			avvisi.append(_warning("squadre_sbilanciate", "errore", "%s: %s" % [nome, sede["team_issue"]]))
		elif int(sede["teams"]) == 0:
			avvisi.append(_warning("sede_senza_squadre", "avviso",
				"%s: nessun furgone, nessun operatore; non può effettuare consegne." % nome))
		if int(sede["copertura"]["reachable"]) == 0:
			avvisi.append(_warning("sede_non_collegata", "avviso", "%s: nessun cliente raggiungibile su strada." % nome))
	if float(consegne["cost"]) > 0.0 and not consegne["can_afford"]:
		avvisi.append(_warning("consegne_cassa", "errore",
			"Giro consegne bloccato: servono %s, in cassa ci sono %s." % [_euro(consegne["cost"]), _euro(game.cash)]))
	if not consegne["missed"].is_empty():
		avvisi.append(_warning("clienti_scoperti", "avviso", "Clienti non coperti del tutto: %d. Motivi: %s." % [
			consegne["missed"].size(), _reason_text(consegne["missed_by_reason"])]))
	elif int(consegne["requested"]) == 0 and not game.bankrupt and DATA.is_expanded_world(game.world_version):
		avvisi.append(_warning("nessun_cliente", "info", "Nessun cliente candidato al prossimo giro di rifornimento."))
	var sospese := int(rete["concessioni"]["scadute_o_sospese"])
	if sospese > 0:
		avvisi.append(_warning("concessioni_sospese", "errore", "Concessioni scadute o sospese: %d. Vendite ferme." % sospese))
	var macchine: Dictionary = rete["distributori"]
	if int(macchine["guasti"]) > 0:
		avvisi.append(_warning("distributori_guasti", "avviso", "Distributori guasti: %d." % macchine["guasti"]))
	if int(macchine["vuoti"]) > 0 or int(macchine["scorte_basse"]) > 0:
		avvisi.append(_warning("scorte_basse", "avviso",
			"%d distributori vuoti e %d con scorte basse." % [macchine["vuoti"], macchine["scorte_basse"]]))
	return avvisi


static func _warning(code: String, severity: String, message: String) -> Dictionary:
	return {"code": code, "severity": severity, "message": message}


static func issue_count(avvisi: Array) -> int:
	var count := 0
	for warning in avvisi:
		if warning is Dictionary and warning.get("severity") in ["errore", "avviso"]:
			count += 1
	return count


## Valida e analizza una copia; lo stato temporaneo non entra nello SceneTree
## (quindi nessun listener di autosave). `schema_version` è quello del file.
static func report_from_snapshot(snapshot_data: Dictionary) -> Dictionary:
	# Il preventivo usa domani e il calendario deve poter avanzare senza overflow.
	if SAVE.validate_snapshot(snapshot_data) != OK or int(snapshot_data["day"]) > (1 << 62):
		return {"errore": "Salvataggio non valido: campi mancanti, valori non validi o versione non supportata."}
	var isolated := STATE.new()
	isolated._apply_loaded_snapshot(SAVE._normalize_snapshot(snapshot_data))
	var report := build_report(isolated)
	var not_in_world := 0
	var seen := {}
	var duplicates := 0
	for entry in snapshot_data["locations"]:
		var id: String = entry["id"]
		if isolated._location(id).is_empty():
			not_in_world += 1
		if seen.has(id):
			duplicates += 1
		seen[id] = true
	isolated.free()
	report["schema_version"] = int(snapshot_data["schema_version"])
	if not_in_world > 0:
		report["avvisi"].append(_warning("mondo_incoerente", "errore",
			"%d locazioni del salvataggio non appartengono al mondo dichiarato e sono state ignorate." % not_in_world))
	if duplicates > 0:
		report["avvisi"].append(_warning("locazioni_duplicate", "avviso",
			"%d locazioni duplicate nel salvataggio: è stata letta l'ultima voce per ogni ID." % duplicates))
	report["ok"] = issue_count(report["avvisi"]) == 0
	return report


static func format_json(report: Dictionary) -> String:
	return JSON.stringify(report, "\t")


static func format_text(report: Dictionary) -> String:
	if report.has("errore"):
		return str(report["errore"])
	var lines := PackedStringArray([
		"Vending Tycoon — Diagnostica della partita",
		"Versione %s · Schema %s · Mondo %s · Giorno %s" % [
			report.get("versione_progetto", "–"), report.get("schema_version", "–"),
			report.get("world_version", "–"), report.get("giorno", "–")],
		"", "STATO",
		"Cassa: %s · Reputazione: %s/100 · Seme: %s" % [
			_euro(report.get("cassa")), report.get("reputazione", "–"), report.get("seme", "–")],
		"Bancarotta: %s" % ("sì" if report.get("bancarotta", false) else "no"),
		"", "CONTABILITÀ",
	])
	var cont := _dict(report.get("contabilita"))
	lines.append("Entrate: %s · Uscite: %s · Risultato: %s" % [
		_euro(cont.get("income_total")), _euro(cont.get("expenses_total")), _euro(cont.get("result"))])
	lines.append("Vendite: %s · Scorte: %s · Canoni: %s · Riparazioni: %s" % [
		_euro(cont.get("revenue")), _euro(cont.get("stock_cost")), _euro(cont.get("rent")), _euro(cont.get("maintenance"))])
	lines.append("Sedi: %s · Trasporti: %s · Investimenti: %s" % [
		_euro(cont.get("hq_cost")), _euro(cont.get("logistics")), _euro(cont.get("investments"))])
	var settimana := _dict(report.get("bilancio_settimanale"))
	lines.append("Ultimi 7 giorni: ricavi %s · fissi %s · variabili %s · saldo %s" % [
		_euro(settimana.get("revenue")), _euro(settimana.get("fixed")), _euro(settimana.get("variable")), _euro(settimana.get("net"))])

	lines.append_array(["", "SEDI"])
	var sedi := _array(report.get("sedi"))
	if sedi.is_empty():
		lines.append("Nessuna sede acquistata.")
	for row in sedi:
		var sede := _dict(row)
		var risorse := _dict(sede.get("risorse"))
		var cop := _dict(sede.get("copertura"))
		var bands := _dict(cop.get("bands"))
		lines.append("• %s — livello %s, raggio %s celle, costo/giorno %s" % [
			sede.get("nome", "–"), sede.get("livello", "–"), sede.get("raggio", "–"), _euro(sede.get("costo_giornaliero"))])
		lines.append("  Squadre: %s · Furgoni: %s · Operatori: %s · Tecnici: %s · Macchine in magazzino: %s" % [
			sede.get("teams", "–"), risorse.get("vehicles", "–"), risorse.get("staff", "–"),
			risorse.get("technicians", "–"), risorse.get("machines", "–")])
		lines.append("  Copertura: %s/%s (100%%: %s · 85%%: %s · 70%%: %s · 55%%: %s)" % [
			cop.get("reachable", "–"), cop.get("locations", "–"),
			bands.get("100", "–"), bands.get("85", "–"), bands.get("70", "–"), bands.get("55", "–")])

	lines.append_array(["", "CONCESSIONI / DISTRIBUTORI"])
	var c := _dict(report.get("concessioni"))
	var m := _dict(report.get("distributori"))
	lines.append("Concessioni attive: %s · Scadute o sospese: %s" % [c.get("attive", "–"), c.get("scadute_o_sospese", "–")])
	lines.append("Installati: %s · Guasti: %s · Vuoti: %s · Scorte basse: %s" % [
		m.get("installati", "–"), m.get("guasti", "–"), m.get("vuoti", "–"), m.get("scorte_basse", "–")])
	for row in _array(report.get("locazioni_con_problemi")):
		var loc := _dict(row)
		var problemi := PackedStringArray()
		for problema in _array(loc.get("problemi")):
			problemi.append(str(problema))
		lines.append("• %s: %s" % [loc.get("nome", "–"), ", ".join(problemi)])

	var d := _dict(report.get("consegne"))
	lines.append_array(["", "CONSEGNE — giorno %s" % d.get("giorno", "–")])
	if not d.get("disponibile", false):
		lines.append("Giro non disponibile. %s" % d.get("motivo", ""))
	var mancati := _array(d.get("missed"))
	lines.append("Squadre: %s · Clienti coperti: %s/%s · Non coperti del tutto: %d" % [
		d.get("teams", "–"), d.get("covered", "–"), d.get("requested", "–"), mancati.size()])
	lines.append("Soste eseguibili: %s/%s · Unità consegnabili: %s/%s" % [
		d.get("stops", "–"), d.get("planned_stops", "–"), d.get("units", "–"), d.get("needed", "–")])
	lines.append("Preventivo: %s (scorte %s, trasporti %s) · Cassa sufficiente: %s" % [
		_euro(d.get("cost")), _euro(d.get("stock_cost")), _euro(d.get("transport_cost")),
		("sì" if d.get("can_afford", true) else "no") if d.get("disponibile", false) else "non applicabile"])
	var coperti := PackedStringArray()
	for row in _array(d.get("covered_clients")):
		coperti.append(str(_dict(row).get("name", "–")))
	if not coperti.is_empty():
		lines.append("Coperti: %s" % ", ".join(coperti))
	for row in mancati:
		var miss := _dict(row)
		lines.append("• %s: %s (%s unità mancanti)" % [miss.get("name", "–"), miss.get("reason", "–"), miss.get("units", "–")])

	lines.append_array(["", "EVENTI"])
	var eventi := _array(report.get("eventi"))
	if eventi.is_empty():
		lines.append("Nessun evento attivo.")
	for row in eventi:
		var evento := _dict(row)
		lines.append("• %s [%s]" % [evento.get("nome", "–"), evento.get("id", "–")])
	lines.append_array(["", "AVVISI"])
	lines.append("Nessun problema rilevato." if report.get("ok", false) else "Problemi rilevati.")
	for row in _array(report.get("avvisi")):
		var warning := _dict(row)
		lines.append("• %s: %s" % [str(warning.get("severity", "")).capitalize(), warning.get("message", "")])
	return "\n".join(lines)


static func _reason_text(reasons: Dictionary) -> String:
	var parts := PackedStringArray()
	for reason in reasons:
		parts.append("%s (%d)" % [reason, reasons[reason]])
	return "; ".join(parts)


static func _euro(value: Variant) -> String:
	if not (value is int or value is float):
		return "–"
	return ("%.2f €" % value).replace(".", ",")


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _array(value: Variant) -> Array:
	return value if value is Array else []
