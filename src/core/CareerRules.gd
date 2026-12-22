extends RefCounted

const REQUIRED_MACHINES := 3
const REQUIRED_MARGIN := 80.0
const REQUIRED_REPUTATION := 55.0
const REQUIRED_DAYS := 3


static func objectives(game: Node) -> Dictionary:
	var machines := 0
	var margin := 0.0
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
	for loc in game.locations:
		if loc["unlocked"]:
			var machine: Variant = loc["machine"]
			var cost := 0.0
			if loc["concessione"]["scaduta"]:
				cost += game.renew_cost(loc["id"])
			if machine == null:
				cost += GameData.MACHINE_COST + minimum_stock
			else:
				if not loc["concessione"]["scaduta"] and not machine["broken"] and int(machine["stock"]) > 0:
					return true
				if machine["broken"]:
					cost += GameData.REPAIR_COST
				if int(machine["stock"]) == 0:
					cost += minimum_stock
			if game.cash >= cost:
				return true
		var public: bool = loc["tipo"] == "pubblico"
		if public and game.reputation < float(loc["rep_min"]):
			continue
		var entry_cost := snappedf(float(loc["canone_base"]) * GameData.RIVAL_MIN, 0.5) \
				if public else float(loc["patto"])
		if game.cash >= entry_cost + GameData.MACHINE_COST + minimum_stock:
			return true
	return false
