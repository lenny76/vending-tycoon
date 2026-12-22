class_name GameData
extends RefCounted

# ---------------------------------------------------------------------------
# Dati statici di bilanciamento. Tunare qui, non nella logica.
# ---------------------------------------------------------------------------

# Prodotti: cost = costo all'ingrosso/unita, price = prezzo di listino base,
# appeal = quanto attira i clienti (moltiplicatore della domanda).
const PRODUCTS := [
	{"id": "water",    "name": "Acqua",        "cost": 0.25, "price": 1.00, "appeal": 1.2},
	{"id": "soda",     "name": "Soda",         "cost": 0.40, "price": 1.50, "appeal": 1.1},
	{"id": "coffee",   "name": "Caffè",        "cost": 0.50, "price": 2.00, "appeal": 1.3},
	{"id": "snack",    "name": "Snack",        "cost": 0.60, "price": 2.00, "appeal": 1.0},
	{"id": "energy",   "name": "Energy Drink", "cost": 0.90, "price": 3.00, "appeal": 1.4},
	{"id": "sandwich", "name": "Panino",       "cost": 1.20, "price": 4.00, "appeal": 1.2},
]

# Locazioni: traffic = passaggi/giorno, rent = affitto/giorno, unlock = costo sblocco.
const LOCATIONS := [
	{"id": "station",  "name": "Stazione", "traffic": 120, "rent": 18, "unlock": 0},
	{"id": "office",   "name": "Ufficio",  "traffic": 85,  "rent": 12, "unlock": 0},
	{"id": "park",     "name": "Parco",    "traffic": 60,  "rent": 7,  "unlock": 150},
	{"id": "school",   "name": "Scuola",   "traffic": 100, "rent": 9,  "unlock": 220},
	{"id": "hospital", "name": "Ospedale", "traffic": 90,  "rent": 14, "unlock": 320},
	{"id": "gym",      "name": "Palestra", "traffic": 55,  "rent": 6,  "unlock": 260},
]

const MACHINE_COST := 250.0
const MACHINE_CAPACITY := 40
const REPAIR_COST := 40.0

# Fattori di bilanciamento (da rifinire playtestando).
const CONVERSION := 0.20     # conversione passaggi -> clienti interessati
const ELASTICITY := 1.2      # sensibilità della domanda al prezzo
const WEAR_PER_DAY := 0.6    # usura base giornaliera
const WEAR_PER_SALE := 0.04  # usura per ogni vendita


static func product_by_id(id: String) -> Dictionary:
	for p in PRODUCTS:
		if p["id"] == id:
			return p
	return {}
