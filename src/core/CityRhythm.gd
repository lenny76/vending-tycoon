extends RefCounted

# I passaggi sono contati in quattro fasce. Le quote ripartiscono il
# transito giornaliero senza crearlo o perderlo per arrotondamento.
const PHASES := ["Mattina", "Pranzo", "Pomeriggio", "Sera"]
const BOUNDARIES := [360, 660, 840, 1080, 1440]
const DEFAULT_SHARES := [25, 30, 30, 15]
const SHARES := {
	"station": [50, 20, 20, 10], "office": [23, 49, 23, 5],
	"park": [16, 25, 40, 19], "school": [48, 36, 15, 1],
	"hospital": [31, 31, 24, 14], "gym": [12, 16, 27, 45],
	"supermarket": [18, 19, 39, 24], "stadium": [5, 10, 28, 57],
	"university": [35, 40, 22, 3], "factory": [46, 28, 20, 6],
	"mall": [10, 23, 41, 26], "bus_terminal": [44, 18, 24, 14],
}


static func minute_at(progress: float) -> int:
	return floori(lerpf(float(BOUNDARIES[0]), float(BOUNDARIES.back()), clampf(progress, 0.0, 1.0)))


static func phase_at(minute: int) -> int:
	for i in range(PHASES.size() - 1):
		if minute < int(BOUNDARIES[i + 1]):
			return i
	return PHASES.size() - 1


static func split(id: String, daily: int) -> Array[int]:
	var shares: Array = SHARES.get(id, DEFAULT_SHARES)
	var out: Array[int] = []
	var cumulative := 0
	var assigned := 0
	for share in shares:
		cumulative += int(share)
		var so_far := roundi(daily * cumulative / 100.0)
		out.append(so_far - assigned)
		assigned = so_far
	return out


static func peak(id: String) -> String:
	var shares: Array = SHARES.get(id, DEFAULT_SHARES)
	return PHASES[shares.find(shares.max())]
