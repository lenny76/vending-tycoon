class_name RoutePlanner
extends RefCounted

# Costruisce un config per DeliveryTrial a partire dal layout attivo della mappa
# e dallo stato partita. Modulo puro/deterministico: nessun nodo, nessun autoload.
#
# Contratto API:
#   static func build_config(layout: Dictionary, game: Node, options: Dictionary = {}) -> Dictionary
#     -> config passabile a DeliveryTrial.new(config)
#     -> oppure {"error": "messaggio in italiano"} se manca sede / nessun cliente servibile
#   layout: quello della partita, generato con game.seed e game.world_version.
#   options: start, end, load (capacita' totale veicoli; se omesso usa vehicle_capacity),
#            priority, site_id (obbligatorio se si possiedono più sedi).
#
#   static func vehicle_capacity(site_id: String, game: Node = null) -> int
#
# Formato config prodotto (compatibile con DeliveryTrial):
#   depot: id sede (String)
#   start/end/load/priority: opzionali (DeliveryTrial applica i default)
#   max_stock: capienza distributore usata dalla prova (issue #38: MACHINE_CAPACITY)
#   roads: Array di [a, b, minuti, km] - grafo derivato dalle celle strada reali
#   clients: Array di {id, node, name, stock, price, demand, peak?}
#   points: Dictionary node_id(String) -> Vector2 in coordinate TILE (x,y) sulla mappa,
#           per depot, clienti e celle strada "x,y" (geometria reale; DeliveryTrial
#           lo ignora, utile al disegno; si legga con point_for_node()).
#
# Grafo stradale: celle tile 4-connesse ricavate da layout["roads"] (Rect2 in tile).
# Nodo cella = "x,y", peso arco = 1 tile. Depot/cliente agganciati al nodo strada
# piu' vicino al loro punto di accesso (centro pad per i clienti, fronte del
# lotto per le sedi v4, centro del lotto prima di v4). Le distanze in tile usano
# costanti esplicite (mappa 128x80 = citta' compatta, ~1 tile = 45 m).
const MIN_PER_TILE := 0.45
const KM_PER_TILE := 0.045
# Numero di vendite periodiche nel turno DeliveryTrial (08:00..10:00 ogni 15 min).
const TRIAL_SALES_TICKS := 9

# Capacità teorica dei posti furgone, non il parco effettivamente acquistato.
# Senza partita o senza possesso, un lotto valido mostra il livello iniziale.
# Il catalogo dei lotti è quello del mondo (issue #62): con una partita si
# usa il suo world_version, senza partita resta il mondo corrente (default).
static func vehicle_capacity(site_id: String, game: Node = null) -> int:
	var world: int = GameData.CURRENT_WORLD
	if game != null:
		var raw: Variant = game.get("world_version")
		if raw != null:
			world = int(raw)
	if not GameData.hq_sites_for_world(world).has(site_id):
		return 0
	var level := 1
	if game != null:
		level = maxi(1, int(game.hq_offer(site_id).get("level", 0)))
	return level * GameData.VEHICLE_CAPACITY


# Costruisce il config DeliveryTrial dalla mappa e dallo stato partita.
# game: nodo GameState (usa owned_hq_ids(), hq_offer() e locations).
static func build_config(layout: Dictionary, game: Node, options: Dictionary = {}) -> Dictionary:
	if game == null:
		return {"error": "Stato partita non disponibile."}
	var owned: Array = game.owned_hq_ids()
	if owned.is_empty():
		return {"error": "Nessuna sede acquistata: compra una sede per pianificare le consegne."}
	if owned.size() > 1 and not options.has("site_id"):
		return {"error": "Hai più sedi: scegli una sede per pianificare le consegne."}
	var hq_site_id := String(options.get("site_id", owned[0]))
	if not owned.has(hq_site_id):
		return {"error": "Sede '%s' non posseduta." % hq_site_id}
	if typeof(layout) != TYPE_DICTIONARY:
		return {"error": "Mappa non disponibile."}
	var hq_sites: Array = layout.get("hq_sites", [])
	var hq_site := _hq_site(hq_site_id, hq_sites)
	var hq_rect: Rect2 = hq_site.get("rect", Rect2())
	if hq_rect.size == Vector2.ZERO:
		return {"error": "Sede '%s' non presente nella mappa corrente." % hq_site_id}

	var road_graph := _build_road_graph(layout)
	if road_graph["nodes"].is_empty():
		return {"error": "La mappa non contiene strade utilizzabili."}

	var depot_point := MapData.hq_access_point_in(layout, hq_site)
	var depot_node := _attach_point(hq_site_id, depot_point, road_graph)
	if depot_node.is_empty():
		return {"error": "La sede non e' collegata alla rete stradale."}

	var clients: Array = []
	var points := {depot_node: depot_point}
	var used_nodes := {depot_node: true}
	# Coordinate di ogni cella strada, così il tracciato (route) può essere
	# disegnato punto per punto senza ricominciare dalla geometria.
	for key in road_graph["nodes"].keys():
		var xy := _parse_cell(String(key))
		points[String(key)] = Vector2(float(xy.x) + 0.5, float(xy.y) + 0.5)
	var order: Array = []
	for loc in game.get("locations"):
		if typeof(loc) == TYPE_DICTIONARY:
			order.append(loc)
	# Determinismo: ordina per id.
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("id", "")) < String(b.get("id", ""))
	)

	# Il turno è una proiezione: ritmo medio settimanale, eventi di domani.
	var mods: Dictionary = game.event_modifiers(int(game.get("day")) + 1) if game.has_method("event_modifiers") else {}
	for loc in order:
		var entry := _client_from_location(loc, layout, road_graph, used_nodes, mods)
		if entry.is_empty():
			continue
		clients.append(entry["client"])
		points[String(entry["node"])] = entry["point"]
		used_nodes[String(entry["node"])] = true

	if clients.is_empty():
		return {"error": "Nessun distributore servibile: installa una macchina funzionante in una concessione attiva."}

	var config := {
		"depot": depot_node,
		"roads": road_graph["roads"],
		"clients": clients,
		"points": points,
		# Issue #38: la prova strada usa la capienza reale dei distributori
		# (le stock dei client sono clampate a MACHINE_CAPACITY).
		"max_stock": GameData.MACHINE_CAPACITY,
	}
	# Carico: opzione esplicita, altrimenti capacita' totale veicoli della sede.
	var load := int(options.get("load", vehicle_capacity(hq_site_id, game)))
	if load > 0:
		config["load"] = load
	if options.has("start"):
		config["start"] = int(options["start"])
	if options.has("end"):
		config["end"] = int(options["end"])
	var priority := String(options.get("priority", ""))
	if not priority.is_empty():
		config["priority"] = priority
	return config


static func _hq_site(site_id: String, hq_sites: Array) -> Dictionary:
	for item in hq_sites:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var site: Dictionary = item
		if String(site.get("id", "")) == site_id and typeof(site.get("rect", null)) == TYPE_RECT2:
			return site
	return {}


static func _client_from_location(loc: Dictionary, layout: Dictionary, road_graph: Dictionary, used_nodes: Dictionary, mods: Dictionary = {}) -> Dictionary:
	var id := String(loc.get("id", ""))
	if id.is_empty() or not bool(loc.get("unlocked", false)):
		return {}
	var machine_v: Variant = loc.get("machine", null)
	if typeof(machine_v) != TYPE_DICTIONARY or machine_v == null:
		return {}
	var machine: Dictionary = machine_v
	if bool(machine.get("broken", false)):
		return {}
	var c_v: Variant = loc.get("concessione", null)
	if typeof(c_v) == TYPE_DICTIONARY:
		var c: Dictionary = c_v
		# Concessione scaduta/sospesa non e' servibile.
		if not bool(c.get("attiva", false)) or bool(c.get("scaduta", false)):
			return {}

	var district := _district_by_id(id, layout)
	if district.is_empty():
		return {}
	var pad: Rect2 = MapData.pad_for_in(layout, district)
	var point := _rect_center(pad)
	var node := _attach_point(id, point, road_graph, used_nodes)
	if node.is_empty():
		return {}

	var stock := clampi(int(machine.get("stock", 0)), 0, GameData.MACHINE_CAPACITY)
	var product_id := String(machine.get("product_id", ""))
	var prod := GameData.product_by_id(product_id)
	var price := float(machine.get("price", prod.get("price", 0.0)))
	var demand := _estimate_demand(loc, product_id, price, mods)
	var client := {
		"id": id,
		"node": node,
		"name": String(loc.get("name", id)),
		"stock": stock,
		"price": price,
		"demand": demand,
	}
	return {"client": client, "node": node, "point": point}

# Stima deterministica della domanda per ogni vendita periodica di DeliveryTrial.
# Riusa i fattori di bilanciamento di GameState (senza reputazione/usura, quindi
# pura e riproducibile) e comprime la domanda giornaliera nel turno di 2 ore:
#   daily = traffic * ritmo_settimanale * appeal_prodotto * elasticita_prezzo
#           * CONVERSION * (PREFERRED_BONUS se prodotto preferito)
#           * prestigio * modificatori del giorno di previsione
#   demand = clamp(round(daily / TRIAL_SALES_TICKS), 1, MACHINE_DAILY_CAP)
# Valori tipici (stazione/caffe', 120 passaggi): ~4 unita' per tick, in linea
# con i default di DeliveryTrial, cosi' le consegne risultano utili e sensate.
static func _estimate_demand(loc: Dictionary, product_id: String, price: float, mods: Dictionary = {}) -> int:
	var prod := GameData.product_by_id(product_id)
	var appeal := float(prod.get("appeal", 1.0))
	var list_price := float(prod.get("price", price))
	var price_factor := 1.0
	if price > 0.01 and list_price > 0.01:
		price_factor = clampf(pow(list_price / price, GameData.ELASTICITY), 0.2, 2.5)
	var daily := float(loc.get("traffic", 0)) * _avg_rhythm(loc) * appeal * price_factor * GameData.CONVERSION
	var preferred: Array = loc.get("preferiti", [])
	if not product_id.is_empty() and preferred.has(product_id):
		daily *= GameData.PREFERRED_BONUS
	# Issue #35: stesso moltiplicatore di prestigio applicato da _traffic_for
	# (i loc del layout non hanno ancora "prestige": 50 = neutro).
	daily *= GameData.prestige_traffic_multiplier(float(loc.get("prestige", 50.0)))
	daily *= float(mods.get("traffic_mult", 1.0)) \
			* float(mods.get("loc_traffic_mult", {}).get(loc.get("id", ""), 1.0)) \
			* float(mods.get("product_mult", {}).get(product_id, 1.0)) \
			* float(mods.get("price_factor_mult", 1.0))
	# Issue #38: la domanda per tick è limitata dal tetto GIORNALIERO di
	# vendite (MACHINE_DAILY_CAP), non dalla capienza delle scorte.
	return clampi(int(round(daily / float(TRIAL_SALES_TICKS))), 1, GameData.MACHINE_DAILY_CAP)


static func _avg_rhythm(loc: Dictionary) -> float:
	var ritmo_v: Variant = loc.get("ritmo", [])
	if typeof(ritmo_v) != TYPE_ARRAY:
		return 1.0
	var ritmo: Array = ritmo_v
	if ritmo.size() < 3:
		return 1.0
	# Media ponderata su settimana: 5 feriali + sabato + domenica.
	return (float(ritmo[0]) * 5.0 + float(ritmo[1]) + float(ritmo[2])) / 7.0


static func _district_by_id(id: String, layout: Dictionary) -> Dictionary:
	var districts: Array = layout.get("districts", [])
	for item in districts:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item
		if String(d.get("id", "")) == id:
			return d
	return {}


static func _rect_center(rect: Rect2) -> Vector2:
	return rect.position + rect.size * 0.5


# Ritorna la posizione mappa (tile) di un nodo cliente/depot dal config generato.
# Utile al disegno senza cambiare DeliveryTrial.
static func point_for_node(config: Dictionary, node_id: String) -> Vector2:
	var points_v: Variant = config.get("points", {})
	if typeof(points_v) != TYPE_DICTIONARY:
		return Vector2.ZERO
	var points: Dictionary = points_v
	var p: Variant = points.get(node_id, Vector2.ZERO)
	return p if typeof(p) == TYPE_VECTOR2 else Vector2.ZERO

# --- Grafo stradale -----------------------------------------------------------

# Costruisce un grafo 4-connesso sulle celle tile appartenenti a una qualsiasi
# road rect del layout. Ogni cella e' un nodo "x,y"; ogni adiacenza ortogonale
# vale 1 tile. Ritorna {nodes: Dictionary cella->true, roads: Array [a,b,min,km]}.
static func road_cells(layout: Dictionary) -> Dictionary:
	var cells := {}
	var roads_arr: Array = layout.get("roads", [])
	for rv in roads_arr:
		if typeof(rv) != TYPE_RECT2:
			continue
		var rect: Rect2 = rv
		var x0 := int(rect.position.x)
		var y0 := int(rect.position.y)
		var x1 := int(rect.end.x)
		var y1 := int(rect.end.y)
		for y in range(y0, y1):
			for x in range(x0, x1):
				cells[_cell_key(x, y)] = Vector2i(x, y)
	return cells


static func _build_road_graph(layout: Dictionary) -> Dictionary:
	var nodes := road_cells(layout)
	# Archi 4-connessi (solo verso destra e basso per evitare duplicati).
	var edges: Array = []
	var keys := nodes.keys()
	keys.sort() # determinismo
	for key in keys:
		var xy := _parse_cell(String(key))
		var x := int(xy.x)
		var y := int(xy.y)
		for dir in [Vector2i(1, 0), Vector2i(0, 1)]:
			var nk := _cell_key(x + dir.x, y + dir.y)
			if nodes.has(nk):
				edges.append([String(key), nk, _minutes(1.0), _km(1.0)])
	return {"nodes": nodes, "roads": edges}


static func nearest_road_cell(point: Vector2, cells: Dictionary) -> String:
	var best_key := ""
	var best_dist := INF
	for key in cells:
		var cell_center := Vector2(cells[key]) + Vector2(0.5, 0.5)
		var d := cell_center.distance_squared_to(point)
		# In caso di parità usa la chiave lessicograficamente minore.
		if d < best_dist or (d == best_dist and String(key) < best_key):
			best_dist = d
			best_key = String(key)
	return best_key


# L'arco fuori strada si usa nella prova guidata, non nel costo stradale BFS.
static func _attach_point(id: String, point: Vector2, road_graph: Dictionary, used_nodes: Dictionary = {}) -> String:
	var best_key := nearest_road_cell(point, road_graph["nodes"])
	if best_key.is_empty():
		return ""
	# Se il punto coincide con una cella gia' usata (raro), riusa il nodo cella.
	var node_id := String(id)
	if used_nodes.has(node_id):
		# non dovrebbe accadere: id unici per costruzione
		node_id = "%s@%s" % [id, best_key]
	# Arco di accesso: distanza euclidea in tile dal punto al centro della cella strada.
	var best_xy := _parse_cell(best_key)
	var road_center := Vector2(float(best_xy.x) + 0.5, float(best_xy.y) + 0.5)
	var dist_tiles := point.distance_to(road_center)
	# Evita arco a costo zero (stesso punto): minimo 0.25 tile di "manovra".
	var effective := maxf(dist_tiles, 0.25)
	road_graph["roads"].append([node_id, best_key, _minutes(effective), _km(effective)])
	return node_id


static func _cell_key(x: int, y: int) -> String:
	return "%d,%d" % [x, y]


static func _parse_cell(key: String) -> Vector2i:
	var parts := key.split(",")
	if parts.size() != 2:
		return Vector2i.ZERO
	return Vector2i(int(parts[0]), int(parts[1]))


static func _minutes(tiles: float) -> int:
	return maxi(1, int(round(tiles * MIN_PER_TILE)))


static func _km(tiles: float) -> float:
	return snappedf(tiles * KM_PER_TILE, 0.01)
