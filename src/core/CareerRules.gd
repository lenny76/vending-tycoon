extends RefCounted

const REQUIRED_MACHINES := 3
const REQUIRED_MARGIN := 80.0
const REQUIRED_REPUTATION := 55.0
const REQUIRED_DAYS := 3


static func objectives(game: Node) -> Dictionary:
	var machines := 0
	var margin := -float(game.hq_cost_7d()) - float(game.hq_delivery_cost_7d())
	for loc in game.locations:
		var finances: Dictionary = game.location_finances(loc["id"])
		margin += float(finances["net"])
		var machine: Variant = loc["machine"]
		if loc["unlocked"] and not loc["concessione"]["scaduta"] \
				and machine != null and not machine["broken"] \
				and (int(machine["stock"]) > 0 or float(finances["revenue"]) > 0.0):
			machines += 1
	return {"machines": machines, "margin": margin, "reputation": game.reputation}


static func meets_objectives(progress: Dictionary) -> bool:
	return int(progress["machines"]) >= REQUIRED_MACHINES \
		and float(progress["margin"]) >= REQUIRED_MARGIN \
		and float(progress["reputation"]) >= REQUIRED_REPUTATION


# Una partita è persa solo quando non esiste più una via per tornare a
# vendere. Per un bando futuro consideriamo l'offerta minima possibile.
static func can_recover(game: Node) -> bool:
	var minimum_stock := INF
	for product in GameData.PRODUCTS:
		minimum_stock = minf(minimum_stock, float(product["cost"]) * GameData.MACHINE_CAPACITY)
	# Vendere la sede, se presente, può liberare cassa per tornare operativi.
	var available := float(game.cash) + float(game.hq_offer(game.hq_site_id).get("resale", 0.0))
	# In alternativa tieni una macchina in magazzino e vendi solo il resto:
	# non contare contemporaneamente il ricavo e l'installazione della stessa macchina.
	var spares := int(game.hq_machines)
	var with_spare := float(game.cash) + int(game.hq_vehicles) * GameData.VEHICLE_RESALE \
			+ maxi(0, spares - 1) * GameData.MACHINE_WAREHOUSE_RESALE
	for loc in game.locations:
		if loc["unlocked"]:
			var machine: Variant = loc["machine"]
			var cost := 0.0
			if loc["concessione"]["scaduta"]:
				cost += game.renew_cost(loc["id"])
			if machine == null:
				if spares > 0 and with_spare >= cost + minimum_stock:
					return true
				cost += GameData.MACHINE_COST + minimum_stock
			else:
				if not loc["concessione"]["scaduta"] and not machine["broken"] and int(machine["stock"]) > 0:
					return true
				if machine["broken"]:
					cost += GameData.REPAIR_COST
				if int(machine["stock"]) == 0:
					cost += minimum_stock
			if available >= cost:
				return true
		var public: bool = loc["tipo"] == "pubblico"
		if public and game.reputation < float(loc["rep_min"]):
			continue
		var entry_cost := snappedf(float(loc["canone_base"]) * GameData.RIVAL_MIN, 0.5) \
				if public else float(loc["patto"])
		if spares > 0 and with_spare >= entry_cost + minimum_stock:
			return true
		if available >= entry_cost + GameData.MACHINE_COST + minimum_stock:
			return true
	return false
