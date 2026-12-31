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

# Locazioni e concessioni:
#  - "pubblico": si ottiene con un bando (asta giornaliera), si paga un canone/giorno.
#  - "privato":  si ottiene con un accordo diretto, si paga un patto una tantum.
# Entrambi hanno una durata; alla scadenza c'è un periodo di grazia per il
# rinnovo, altrimenti si perde la locazione (e il distributore).
# "preferiti" = prodotti con domanda bonus in quella locazione.
# "traffic" = potenziale di persone/transito al giorno; "max_machines" =
# distributori installabili nel cliente (2-4), scelto in modo esplicito e
# sempre entro gli slot fisici del lotto (uno slot da 3 tile sul fronte
# strada, vedi MapData.pads_for_in). Ogni distributore in più copre la
# richiesta di un altro prodotto oppure divide quella dello stesso prodotto.
const LOCATIONS := [
	{"id": "station",  "name": "Stazione", "traffic": 120, "max_machines": 2, "tipo": "pubblico", "canone": 16.0, "durata": 30, "rep_min": 0,  "preferiti": ["coffee", "snack"]},
	{"id": "office",   "name": "Ufficio",  "traffic": 85,  "max_machines": 3, "tipo": "privato",  "patto": 450.0, "durata": 45, "rep_min": 0,  "preferiti": ["coffee", "energy"]},
	{"id": "park",     "name": "Parco",    "traffic": 60,  "max_machines": 2, "tipo": "pubblico", "canone": 5.0,  "durata": 30, "rep_min": 52, "preferiti": ["water", "snack"]},
	{"id": "school",   "name": "Scuola",   "traffic": 100, "max_machines": 2, "tipo": "pubblico", "canone": 10.0, "durata": 30, "rep_min": 58, "preferiti": ["snack", "sandwich"]},
	{"id": "hospital", "name": "Ospedale", "traffic": 90,  "max_machines": 3, "tipo": "pubblico", "canone": 14.0, "durata": 30, "rep_min": 65, "preferiti": ["water", "sandwich"]},
	{"id": "gym",      "name": "Palestra", "traffic": 55,  "max_machines": 2, "tipo": "privato",  "patto": 210.0, "durata": 45, "rep_min": 0,  "preferiti": ["water", "energy"]},
]

# Contratti aggiuntivi della città v2. "ritmo" contiene i moltiplicatori
# del transito nei feriali, il sabato e la domenica, nell'ordine.
const EXPANDED_LOCATIONS := [
	{"id": "supermarket", "name": "Supermercato", "traffic": 92, "max_machines": 2, "tipo": "privato", "patto": 330.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "snack"], "ritmo": [1.0, 1.35, 1.15]},
	{"id": "stadium", "name": "Stadio", "traffic": 73, "max_machines": 2, "tipo": "pubblico", "canone": 10.0, "durata": 30, "rep_min": 58, "preferiti": ["soda", "water"], "ritmo": [0.65, 1.85, 1.35]},
	{"id": "university", "name": "Università", "traffic": 114, "max_machines": 4, "tipo": "pubblico", "canone": 13.0, "durata": 30, "rep_min": 56, "preferiti": ["coffee", "sandwich"], "ritmo": [1.10, 0.60, 0.35]},
	{"id": "factory", "name": "Fabbrica", "traffic": 78, "max_machines": 3, "tipo": "privato", "patto": 270.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "energy"], "ritmo": [1.10, 0.65, 0.40]},
	{"id": "mall", "name": "Centro commerciale", "traffic": 125, "max_machines": 2, "tipo": "privato", "patto": 510.0, "durata": 45, "rep_min": 0, "preferiti": ["soda", "snack"], "ritmo": [0.90, 1.40, 1.25]},
	{"id": "bus_terminal", "name": "Autostazione", "traffic": 88, "max_machines": 3, "tipo": "pubblico", "canone": 9.0, "durata": 30, "rep_min": 52, "preferiti": ["coffee", "water"], "ritmo": [1.10, 0.85, 0.75]},
	{"id": "market", "name": "Mercato", "traffic": 95, "max_machines": 2, "tipo": "pubblico", "canone": 11.0, "durata": 30, "rep_min": 52, "preferiti": ["water", "snack"], "ritmo": [0.85, 1.65, 1.40]},
	{"id": "clinic", "name": "Clinica", "traffic": 73, "max_machines": 2, "tipo": "privato", "patto": 300.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "coffee"], "ritmo": [1.20, 0.65, 0.50]},
	{"id": "library", "name": "Biblioteca", "traffic": 59, "max_machines": 2, "tipo": "pubblico", "canone": 6.0, "durata": 30, "rep_min": 52, "preferiti": ["coffee", "water"], "ritmo": [1.10, 0.95, 0.50]},
	{"id": "museum", "name": "Museo", "traffic": 85, "max_machines": 3, "tipo": "pubblico", "canone": 10.0, "durata": 30, "rep_min": 57, "preferiti": ["water", "sandwich"], "ritmo": [0.80, 1.40, 1.45]},
	{"id": "sports_center", "name": "Palazzetto", "traffic": 80, "max_machines": 3, "tipo": "pubblico", "canone": 9.0, "durata": 30, "rep_min": 55, "preferiti": ["water", "energy"], "ritmo": [0.85, 1.45, 1.30]},
	{"id": "bakery", "name": "Panificio", "traffic": 58, "max_machines": 2, "tipo": "privato", "patto": 230.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "soda"], "ritmo": [1.0, 1.15, 0.60]},
	{"id": "cinema", "name": "Cinema", "traffic": 90, "max_machines": 2, "tipo": "privato", "patto": 380.0, "durata": 45, "rep_min": 0, "preferiti": ["soda", "snack"], "ritmo": [0.75, 1.65, 1.35]},
	{"id": "workshop", "name": "Officina", "traffic": 61, "max_machines": 2, "tipo": "privato", "patto": 235.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "energy"], "ritmo": [1.20, 0.80, 0.35]},
	{"id": "swimming_pool", "name": "Piscina", "traffic": 76, "max_machines": 3, "tipo": "pubblico", "canone": 9.0, "durata": 30, "rep_min": 54, "preferiti": ["water", "energy"], "ritmo": [0.85, 1.45, 1.25]},
	{"id": "post_office", "name": "Posta", "traffic": 74, "max_machines": 2, "tipo": "pubblico", "canone": 8.0, "durata": 30, "rep_min": 52, "preferiti": ["water", "coffee"], "ritmo": [1.15, 0.8, 0.45]},
	{"id": "hotel", "name": "Albergo", "traffic": 98, "max_machines": 3, "tipo": "privato", "patto": 415.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "sandwich"], "ritmo": [0.90, 1.30, 1.20]},
	{"id": "coworking", "name": "Coworking", "traffic": 70, "max_machines": 2, "tipo": "privato", "patto": 280.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "sandwich"], "ritmo": [1.25, 0.55, 0.40]},
	# Fascia C.
	{"id": "theater", "name": "Teatro", "traffic": 88, "max_machines": 2, "tipo": "pubblico", "canone": 10.0, "durata": 30, "rep_min": 55, "preferiti": ["soda", "snack"], "ritmo": [0.85, 1.55, 1.25]},
	{"id": "pizzeria", "name": "Pizzeria", "traffic": 82, "max_machines": 3, "tipo": "privato", "patto": 310.0, "durata": 45, "rep_min": 0, "preferiti": ["soda", "sandwich"], "ritmo": [1.00, 1.45, 1.10]},
	{"id": "metro", "name": "Metro", "traffic": 118, "max_machines": 3, "tipo": "pubblico", "canone": 15.0, "durata": 30, "rep_min": 62, "preferiti": ["coffee", "water"], "ritmo": [1.15, 0.95, 0.85]},
	{"id": "pharmacy", "name": "Farmacia", "traffic": 66, "max_machines": 2, "tipo": "privato", "patto": 260.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "coffee"], "ritmo": [1.10, 0.85, 0.50]},
	{"id": "council", "name": "Municipio", "traffic": 108, "max_machines": 3, "tipo": "pubblico", "canone": 14.0, "durata": 30, "rep_min": 64, "preferiti": ["coffee", "water"], "ritmo": [1.20, 0.70, 0.45]},
	{"id": "gallery", "name": "Galleria d'arte", "traffic": 76, "max_machines": 3, "tipo": "pubblico", "canone": 8.0, "durata": 30, "rep_min": 56, "preferiti": ["water", "coffee"], "ritmo": [0.85, 1.45, 1.40]},
	{"id": "research", "name": "Centro ricerche", "traffic": 86, "max_machines": 4, "tipo": "privato", "patto": 380.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "energy"], "ritmo": [1.20, 0.55, 0.35]},
	{"id": "planetarium", "name": "Planetario", "traffic": 70, "max_machines": 2, "tipo": "pubblico", "canone": 7.0, "durata": 30, "rep_min": 54, "preferiti": ["water", "snack"], "ritmo": [0.75, 1.50, 1.55]},
	{"id": "academy", "name": "Accademia", "traffic": 84, "max_machines": 2, "tipo": "privato", "patto": 320.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "sandwich"], "ritmo": [1.15, 0.80, 0.45]},
	{"id": "nightclub", "name": "Discoteca", "traffic": 96, "max_machines": 2, "tipo": "privato", "patto": 360.0, "durata": 45, "rep_min": 0, "preferiti": ["energy", "soda"], "ritmo": [0.60, 1.90, 1.20]},
	{"id": "courthouse", "name": "Tribunale", "traffic": 100, "max_machines": 3, "tipo": "pubblico", "canone": 12.0, "durata": 30, "rep_min": 60, "preferiti": ["coffee", "water"], "ritmo": [1.25, 0.60, 0.35]},
	{"id": "florist", "name": "Fioraio", "traffic": 62, "max_machines": 2, "tipo": "privato", "patto": 220.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "snack"], "ritmo": [1.00, 1.25, 1.05]},
	# Fascia D.
	{"id": "harbor", "name": "Porto", "traffic": 110, "max_machines": 3, "tipo": "pubblico", "canone": 13.0, "durata": 30, "rep_min": 60, "preferiti": ["water", "sandwich"], "ritmo": [1.15, 0.95, 0.80]},
	{"id": "fish_market", "name": "Pescheria", "traffic": 74, "max_machines": 2, "tipo": "privato", "patto": 280.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "coffee"], "ritmo": [1.10, 1.35, 0.70]},
	{"id": "lido", "name": "Lido", "traffic": 78, "max_machines": 2, "tipo": "pubblico", "canone": 7.0, "durata": 30, "rep_min": 53, "preferiti": ["water", "soda"], "ritmo": [0.70, 1.80, 1.70]},
	{"id": "bike_shop", "name": "Negozio bici", "traffic": 58, "max_machines": 2, "tipo": "privato", "patto": 210.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "energy"], "ritmo": [1.05, 1.25, 0.85]},
	{"id": "convention", "name": "Centro congressi", "traffic": 104, "max_machines": 4, "tipo": "privato", "patto": 470.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "sandwich"], "ritmo": [1.20, 0.75, 0.40]},
	{"id": "botanical", "name": "Orto botanico", "traffic": 68, "max_machines": 2, "tipo": "pubblico", "canone": 6.0, "durata": 30, "rep_min": 55, "preferiti": ["water", "snack"], "ritmo": [0.80, 1.50, 1.55]},
	{"id": "brewery", "name": "Birrificio", "traffic": 90, "max_machines": 3, "tipo": "privato", "patto": 390.0, "durata": 45, "rep_min": 0, "preferiti": ["soda", "sandwich"], "ritmo": [0.90, 1.65, 1.00]},
	{"id": "observatory", "name": "Osservatorio", "traffic": 64, "max_machines": 2, "tipo": "pubblico", "canone": 6.0, "durata": 30, "rep_min": 56, "preferiti": ["coffee", "snack"], "ritmo": [0.75, 1.55, 1.60]},
	{"id": "ice_rink", "name": "Pattinaggio", "traffic": 72, "max_machines": 2, "tipo": "pubblico", "canone": 8.0, "durata": 30, "rep_min": 54, "preferiti": ["energy", "water"], "ritmo": [0.80, 1.50, 1.45]},
	{"id": "tech_hub", "name": "Polo tecnologico", "traffic": 102, "max_machines": 3, "tipo": "privato", "patto": 430.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "energy"], "ritmo": [1.25, 0.55, 0.35]},
	{"id": "tram_depot", "name": "Deposito tram", "traffic": 86, "max_machines": 3, "tipo": "pubblico", "canone": 9.0, "durata": 30, "rep_min": 54, "preferiti": ["coffee", "water"], "ritmo": [1.15, 0.90, 0.70]},
	{"id": "spa", "name": "Terme", "traffic": 80, "max_machines": 3, "tipo": "privato", "patto": 350.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "sandwich"], "ritmo": [0.90, 1.35, 1.30]},
]

# Le 24 nuove locazioni della città v3 (world_version 3, issue #62): tre
# fasce sud (E/F/G) di MapData.DISTRICTS_V3_NEW. Id e nomi combaciano con
# la geometria; i valori (traffico, costi, rep_min, preferiti, ritmo) dalla
# tabella di docs/analisi_mappa_v3.md. Durata come in EXPANDED_LOCATIONS:
# 30 giorni per il pubblico, 45 per il privato.
const V3_LOCATIONS := [
	# Fascia E.
	{"id": "airport", "name": "Aeroporto", "traffic": 122, "max_machines": 4, "tipo": "pubblico", "canone": 18.0, "durata": 30, "rep_min": 64, "preferiti": ["coffee", "energy"], "ritmo": [1.15, 1.00, 0.85]},
	{"id": "high_school", "name": "Liceo", "traffic": 96, "max_machines": 2, "tipo": "pubblico", "canone": 10.0, "durata": 30, "rep_min": 56, "preferiti": ["snack", "soda"], "ritmo": [1.15, 0.65, 0.30]},
	{"id": "dental_clinic", "name": "Studio dentistico", "traffic": 68, "max_machines": 2, "tipo": "privato", "patto": 280.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "coffee"], "ritmo": [1.20, 0.65, 0.45]},
	{"id": "media_library", "name": "Mediateca", "traffic": 62, "max_machines": 2, "tipo": "pubblico", "canone": 6.0, "durata": 30, "rep_min": 52, "preferiti": ["coffee", "water"], "ritmo": [1.05, 0.95, 0.55]},
	{"id": "electronics", "name": "Negozio elettronica", "traffic": 74, "max_machines": 2, "tipo": "privato", "patto": 300.0, "durata": 45, "rep_min": 0, "preferiti": ["energy", "soda"], "ritmo": [1.00, 1.35, 1.15]},
	{"id": "bookstore", "name": "Libreria", "traffic": 56, "max_machines": 2, "tipo": "privato", "patto": 210.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "sandwich"], "ritmo": [1.05, 1.05, 0.65]},
	{"id": "community_center", "name": "Centro civico", "traffic": 78, "max_machines": 3, "tipo": "pubblico", "canone": 8.0, "durata": 30, "rep_min": 50, "preferiti": ["water", "coffee"], "ritmo": [1.10, 0.90, 0.60]},
	{"id": "veterinary", "name": "Clinica veterinaria", "traffic": 60, "max_machines": 2, "tipo": "privato", "patto": 240.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "snack"], "ritmo": [1.15, 0.75, 0.50]},
	# Fascia F.
	{"id": "aquarium", "name": "Acquario", "traffic": 92, "max_machines": 3, "tipo": "pubblico", "canone": 11.0, "durata": 30, "rep_min": 58, "preferiti": ["water", "snack"], "ritmo": [0.75, 1.55, 1.55]},
	{"id": "science_museum", "name": "Museo della scienza", "traffic": 84, "max_machines": 3, "tipo": "pubblico", "canone": 9.0, "durata": 30, "rep_min": 56, "preferiti": ["coffee", "sandwich"], "ritmo": [0.95, 1.35, 1.30]},
	{"id": "food_hall", "name": "Mercato coperto", "traffic": 88, "max_machines": 3, "tipo": "privato", "patto": 360.0, "durata": 45, "rep_min": 0, "preferiti": ["sandwich", "soda"], "ritmo": [0.95, 1.45, 1.20]},
	{"id": "bowling", "name": "Bowling", "traffic": 80, "max_machines": 2, "tipo": "privato", "patto": 320.0, "durata": 45, "rep_min": 0, "preferiti": ["soda", "snack"], "ritmo": [0.70, 1.70, 1.45]},
	{"id": "arcade", "name": "Sala giochi", "traffic": 78, "max_machines": 2, "tipo": "privato", "patto": 300.0, "durata": 45, "rep_min": 0, "preferiti": ["energy", "soda"], "ritmo": [0.70, 1.65, 1.50]},
	{"id": "live_club", "name": "Live club", "traffic": 90, "max_machines": 2, "tipo": "privato", "patto": 370.0, "durata": 45, "rep_min": 0, "preferiti": ["energy", "soda"], "ritmo": [0.60, 1.90, 1.15]},
	{"id": "skate_park", "name": "Skate park", "traffic": 66, "max_machines": 2, "tipo": "pubblico", "canone": 5.0, "durata": 30, "rep_min": 50, "preferiti": ["energy", "water"], "ritmo": [0.80, 1.55, 1.55]},
	{"id": "hostel", "name": "Ostello", "traffic": 86, "max_machines": 3, "tipo": "privato", "patto": 340.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "coffee"], "ritmo": [0.95, 1.30, 1.15]},
	# Fascia G.
	{"id": "business_park", "name": "Parco aziendale", "traffic": 98, "max_machines": 4, "tipo": "privato", "patto": 420.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "energy"], "ritmo": [1.25, 0.55, 0.35]},
	{"id": "logistics_hub", "name": "Centro logistico", "traffic": 104, "max_machines": 3, "tipo": "privato", "patto": 390.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "water"], "ritmo": [1.20, 0.70, 0.40]},
	{"id": "data_center", "name": "Data center", "traffic": 70, "max_machines": 2, "tipo": "privato", "patto": 330.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "energy"], "ritmo": [1.25, 0.60, 0.35]},
	{"id": "solar_farm", "name": "Parco solare", "traffic": 48, "max_machines": 2, "tipo": "privato", "patto": 190.0, "durata": 45, "rep_min": 0, "preferiti": ["water", "soda"], "ritmo": [1.00, 1.05, 1.00]},
	{"id": "print_shop", "name": "Tipografia", "traffic": 64, "max_machines": 2, "tipo": "privato", "patto": 250.0, "durata": 45, "rep_min": 0, "preferiti": ["coffee", "snack"], "ritmo": [1.20, 0.80, 0.40]},
	{"id": "kindergarten", "name": "Asilo", "traffic": 72, "max_machines": 2, "tipo": "pubblico", "canone": 6.0, "durata": 30, "rep_min": 50, "preferiti": ["water", "snack"], "ritmo": [1.15, 0.55, 0.30]},
	{"id": "water_park", "name": "Parco acquatico", "traffic": 86, "max_machines": 3, "tipo": "pubblico", "canone": 10.0, "durata": 30, "rep_min": 57, "preferiti": ["water", "soda"], "ritmo": [0.55, 1.80, 1.80]},
	{"id": "marina", "name": "Marina", "traffic": 94, "max_machines": 3, "tipo": "pubblico", "canone": 11.0, "durata": 30, "rep_min": 59, "preferiti": ["water", "sandwich"], "ritmo": [0.90, 1.45, 1.35]},
]

const LEGACY_WORLD := 1
# Mondo delle fixture (_reset_state), non quello delle nuove partite.
const CURRENT_WORLD := 2
const FIXED_CITY_WORLD := 3
const PROCEDURAL_CITY_WORLD := 4
const PROCEDURAL_V5_WORLD := 5
# Le nuove partite usano il mondo più recente (v5); i salvataggi mantengono
# il loro mondo. v5 condivide i cataloghi v3 (72 locazioni, 12 lotti sede).
const LATEST_WORLD := PROCEDURAL_V5_WORLD
const CITY_EVENTS := {
	"heatwave": {"name": "Ondata di calore", "description": "Più richiesta di bevande fresche, meno di caffè, panini e snack.",
		"effects": {"product_mult": {"water": 1.25, "soda": 1.25, "energy": 1.25,
			"coffee": 0.90, "sandwich": 0.90, "snack": 0.90}}},
	"rain": {"name": "Giorno di pioggia", "description": "Meno passanti; caffè e panini sono più richiesti.",
		"effects": {"traffic_mult": 0.85, "product_mult": {"coffee": 1.20, "sandwich": 1.20}}},
	"stadium_concert": {"name": "Concerto allo Stadio", "description": "Il traffico allo Stadio raddoppia.",
		"loc_ids": ["stadium"], "effects": {"traffic_mult": 2.0}},
	"university_exams": {"name": "Esami all'Università", "description": "Più passanti all'Università, in Ufficio e al Coworking.",
		"loc_ids": ["university", "office", "coworking"], "effects": {"traffic_mult": 1.60}},
	"blackout": {"name": "Blackout serale", "description": "Meno passanti e maggior rischio di guasto.",
		"effects": {"traffic_mult": 0.85, "breakdown_mult": 1.50}},
	"health_inspection": {"name": "Controllo igienico", "description": "Multa di €25 per ogni distributore guasto.",
		"effects": {"fine_per_broken": 25.0}},
	"van_strike": {"name": "Sciopero dei furgoni", "description": "Una squadra in meno per le consegne automatiche.",
		"effects": {"delivery_team_delta": -1}},
}
const ECONOMIC_CYCLES := {
	"boom": {"name": "Boom economico", "description": "Crescono i passaggi e la domanda.",
		"effects": {"traffic_mult": 1.10}},
	"crisis": {"name": "Crisi economica", "description": "Diminuiscono i passaggi e la domanda.",
		"effects": {"traffic_mult": 0.90}},
	"inflation": {"name": "Inflazione", "description": "Scorte più care e domanda più debole a parità di prezzo.",
		"effects": {"cost_mult": 1.15, "price_factor_mult": 0.93}},
}
const SURPRISES := {
	"viral_post": {"lucky": true, "name": "Post virale", "description": "Più passanti in zona per un giorno.",
		"effects": {"traffic_mult": 1.50}},
	"supplier_gift": {"lucky": true, "name": "Omaggio del fornitore", "description": "Fino a 20 unità gratis in un distributore.",
		"effects": {"stock_delta": 20}},
	"tax_refund": {"lucky": true, "name": "Rimborso comunale", "description": "Il Comune versa €60 in cassa.",
		"effects": {"cash_delta": 60.0}},
	"good_press": {"lucky": true, "name": "Articolo positivo", "description": "La reputazione può salire di 3 punti.",
		"effects": {"reputation_delta": 3.0}},
	"vandalism": {"lucky": false, "name": "Atto vandalico", "description": "Un distributore funzionante viene danneggiato.",
		"effects": {"break_machine": true}},
	"spoilage": {"lucky": false, "name": "Scorte deteriorate", "description": "Fino a 20 unità da scartare in un distributore.",
		"effects": {"stock_delta": -20}},
	"cash_theft": {"lucky": false, "name": "Furto in cassa", "description": "Spariscono fino a €40 dalla cassa.",
		"effects": {"cash_delta": -40.0}},
	"bad_press": {"lucky": false, "name": "Recensione negativa", "description": "La reputazione può scendere di 3 punti.",
		"effects": {"reputation_delta": -3.0}},
	"roadworks": {"lucky": false, "name": "Lavori stradali", "description": "Meno passanti in zona per un giorno.",
		"effects": {"traffic_mult": 0.75}},
}
const _LUCKY_SURPRISES := ["viral_post", "supplier_gift", "tax_refund", "good_press"]
const _UNLUCKY_SURPRISES := ["vandalism", "spoilage", "cash_theft", "bad_press", "roadworks"]
const CYCLE_DAYS := 7
const _DRY_EVENTS := ["heatwave", "stadium_concert", "university_exams",
	"blackout", "health_inspection", "van_strike"]
const _CYCLE_SLOTS := ["", "", "", "boom", "crisis", "inflation"]

# Stessa formula del meteo esistente (CityMap.rain_on_day). Il core non
# dipende dalla scena; la mappa potrà delegare qui senza cambiare calendario.
static func rain_on_day(seed_value: int, on_day: int) -> bool:
	return absi(hash("%d:%d" % [seed_value, on_day])) % 4 == 0


static func _calendar_roll(seed_value: int, index: int, domain: String) -> int:
	# Diffonde le differenze fra stringhe vicine prima del modulo.
	var value := absi(hash("%s:%d:%d" % [domain, seed_value, index]))
	for _i in range(2):
		value = (((value >> 16) ^ value) * 0x45d9f3b) & 0xffffffff
	return (value >> 16) ^ value


static func city_event_id(seed_value: int, on_day: int) -> String:
	if on_day < 1:
		return ""
	if rain_on_day(seed_value, on_day):
		return "rain"
	# Un ottavo dei giorni asciutti ospita un altro evento (1 slot su 8).
	var roll := _calendar_roll(seed_value, on_day, "event")
	@warning_ignore("integer_division")
	return _DRY_EVENTS[roll / 8 % _DRY_EVENTS.size()] if roll % 8 == 0 else ""


static func economic_cycle_id(seed_value: int, on_day: int) -> String:
	if on_day < 1:
		return ""
	@warning_ignore("integer_division")
	var block := (on_day - 1) / CYCLE_DAYS
	var current: String = _CYCLE_SLOTS[_calendar_roll(seed_value, block, "cycle") % _CYCLE_SLOTS.size()]
	# Due estrazioni identiche consecutive: il secondo blocco è neutro,
	# così uno stesso ciclo visibile non si prolunga oltre sette giorni.
	if not current.is_empty() and block > 0:
		if current == _CYCLE_SLOTS[_calendar_roll(seed_value, block - 1, "cycle") % _CYCLE_SLOTS.size()]:
			return ""
	return current


# Imprevisti: molto rari e mai ravvicinati. Ogni blocco di
# SURPRISE_BLOCK_DAYS giorni può ospitare al massimo un imprevisto, scelto
# dentro i primi SURPRISE_WINDOW_DAYS giorni del blocco con probabilità
# SURPRISE_CHANCE_PCT: frequenza attesa ~1% dei giorni (≈1 ogni 100) e
# distanza minima garantita di (SURPRISE_BLOCK_DAYS - SURPRISE_WINDOW_DAYS + 1)
# = 46 giorni tra due imprevisti consecutivi.
const SURPRISE_BLOCK_DAYS := 60
const SURPRISE_WINDOW_DAYS := 15
const SURPRISE_CHANCE_PCT := 60

# Magnitudine legata alla rarità: più un imprevisto è raro, più è grosso.
# Livello 1 «Minore» (60% degli imprevisti), 2 «Maggiore» (30%),
# 3 «Eccezionale» (10%). Gli effetti numerici si scalano di `scale`; i
# moltiplicatori di traffico scalano la distanza da 1 (con un minimo 0,35).
const SURPRISE_TIERS := {
	1: {"name": "Minore", "scale": 1.0},
	2: {"name": "Maggiore", "scale": 1.6},
	3: {"name": "Eccezionale", "scale": 2.4},
}

# Il giorno 1 è di apertura: il primo giorno simulato da advance_day è il 2.
static func surprise_id(seed_value: int, on_day: int) -> String:
	if on_day < 2:
		return ""
	var offset := on_day - 2
	@warning_ignore("integer_division")
	var block := offset / SURPRISE_BLOCK_DAYS
	var start := 2 + block * SURPRISE_BLOCK_DAYS
	var exists_roll := _calendar_roll(seed_value, block, "imprevisti-blocco")
	if exists_roll % 100 >= SURPRISE_CHANCE_PCT:
		return ""
	var pos := _calendar_roll(seed_value, block, "imprevisti-posizione") % SURPRISE_WINDOW_DAYS
	if on_day != start + pos:
		return ""
	# Polarità e tipo dal blocco (un solo imprevisto per blocco).
	var kind := _calendar_roll(seed_value, block, "imprevisti-tipo")
	var pool := _LUCKY_SURPRISES if kind % 2 == 0 else _UNLUCKY_SURPRISES
	@warning_ignore("integer_division")
	return pool[(kind / 2) % pool.size()]


# Livello di magnitudine dell'imprevisto del giorno (1 Minore, 2 Maggiore,
# 3 Eccezionale): dipende dal blocco, quindi è stabile per tutto il blocco.
static func surprise_tier(seed_value: int, on_day: int) -> int:
	if on_day < 2:
		return 1
	var offset := on_day - 2
	@warning_ignore("integer_division")
	var block := offset / SURPRISE_BLOCK_DAYS
	var roll := _calendar_roll(seed_value, block, "imprevisti-livello") % 100
	if roll < 60:
		return 1
	if roll < 90:
		return 2
	return 3


static func surprise_tier_name(tier: int) -> String:
	var entry: Dictionary = SURPRISE_TIERS.get(clampi(tier, 1, 3), SURPRISE_TIERS[1])
	return String(entry["name"])


# Effetti dell'imprevisto scalati per il livello di magnitudine.
static func surprise_effects(id: String, tier: int) -> Dictionary:
	var base: Dictionary = {}
	if SURPRISES.has(id):
		base = (SURPRISES[id].get("effects", {}) as Dictionary).duplicate(true)
	var level := clampi(tier, 1, 3)
	var scale := float((SURPRISE_TIERS[level] as Dictionary)["scale"])
	if base.has("break_machine"):
		base.erase("break_machine")
		base["break_count"] = level
	if is_equal_approx(scale, 1.0):
		return base
	if base.has("traffic_mult"):
		var t := float(base["traffic_mult"])
		if t > 1.0:
			base["traffic_mult"] = snappedf(1.0 + (t - 1.0) * scale, 0.01)
		else:
			base["traffic_mult"] = snappedf(maxf(0.35, 1.0 - (1.0 - t) * scale), 0.01)
	if base.has("stock_delta"):
		var sd := int(base["stock_delta"])
		base["stock_delta"] = (1 if sd >= 0 else -1) * roundi(absi(sd) * scale)
	if base.has("cash_delta"):
		var cd := float(base["cash_delta"])
		base["cash_delta"] = (1.0 if cd >= 0.0 else -1.0) * float(roundi(absf(cd) * scale))
	if base.has("reputation_delta"):
		var rd := float(base["reputation_delta"])
		base["reputation_delta"] = (1.0 if rd >= 0.0 else -1.0) * float(roundi(absf(rd) * scale))
	return base


# Descrizione coerente con gli effetti effettivi (numeri scalati inclusi).
static func surprise_description(id: String, fx: Dictionary) -> String:
	match id:
		"viral_post":
			return "Più passanti in zona per un giorno (traffico ×%.2f)." % float(fx.get("traffic_mult", 1.5))
		"supplier_gift":
			return "Fino a %d unità gratis in un distributore." % int(fx.get("stock_delta", 20))
		"tax_refund":
			return "Il Comune versa €%d in cassa." % int(fx.get("cash_delta", 60.0))
		"good_press":
			return "La reputazione può salire di %d punti." % int(fx.get("reputation_delta", 3.0))
		"vandalism":
			var n := int(fx.get("break_count", 1))
			if n <= 1:
				return "Un distributore funzionante viene danneggiato."
			return "Fino a %d distributori funzionanti vengono danneggiati." % n
		"spoilage":
			return "Fino a %d unità da scartare in un distributore." % int(absf(float(fx.get("stock_delta", -20))))
		"cash_theft":
			return "Spariscono fino a €%d dalla cassa." % int(absf(float(fx.get("cash_delta", -40.0))))
		"bad_press":
			return "La reputazione può scendere di %d punti." % int(absf(float(fx.get("reputation_delta", -3.0))))
		"roadworks":
			return "Meno passanti in zona per un giorno (traffico ×%.2f)." % float(fx.get("traffic_mult", 0.75))
	return String(SURPRISES.get(id, {}).get("description", ""))


static func surprise_target_index(seed_value: int, on_day: int, count: int) -> int:
	return _calendar_roll(seed_value, on_day, "imprevisti-bersaglio") % count


const STARTING_CASH := 1200.0
const MARKET_SURVEY_COST := 40.0
const MARKET_INTEL_DAYS := 7
const MARKET_INTEL_REP_FREE := 75.0
const WEEKDAYS := ["Lun", "Mar", "Mer", "Gio", "Ven", "Sab", "Dom"]
const HQ_RESALE_FRACTION := 0.70
const HQ_LOT_PRICE := 180.0
const HQ_MAX_LEVEL := 6
const HQ_RESOURCE_KEYS := ["vehicles", "staff", "technicians", "machines"]

# I lotti fisici stanno in MapData. L'ordine del catalogo è stabile.
const HQ_SITES := {
	"hq_centro": {"name": "Garage centrale"},
	"hq_quartiere": {"name": "Deposito di quartiere"},
	"hq_periferia": {"name": "Capannone periferico"},
	"hq_sud_a": {"name": "Lotto sud A"},
	"hq_sud_b": {"name": "Lotto sud B"},
	"hq_sud_c": {"name": "Lotto sud C"},
	"hq_ovest": {"name": "Lotto ovest"},
	"hq_est": {"name": "Lotto est"},
}
# I quattro nuovi lotti sede di world v3 (issue #62): stessi nomi di
# MapData.HQ_SITES_V3_NEW (la geometria sta lì, qui solo il catalogo testi).
# Il catalogo v3 = HQ_SITES + questi quattro, in questo ordine.
const HQ_SITES_V3_NEW := {
	"hq_nord": {"name": "Lotto nord"},
	"hq_lungofiume": {"name": "Lotto lungofiume"},
	"hq_sud_d": {"name": "Lotto sud D"},
	"hq_sud_e": {"name": "Lotto sud E"},
}

# --- Cataloghi per mondo (issue #62) -----------------------------------------
# Cache statiche dei cataloghi derivati: i dati sono costanti, la ricerca
# lineare di location_def/hq_sites_for_world resta O(n) ma senza ricalcoli.
static var _locations_by_world: Dictionary = {}
static var _hq_catalog_cache: Dictionary = {}

# I mondi "espansi" hanno lotti sede, magazzino e consegne su strada (v2+).
static func is_expanded_world(world: int) -> bool:
	return world == CURRENT_WORLD or uses_v3_catalog(world)


static func uses_v3_catalog(world: int) -> bool:
	return world == FIXED_CITY_WORLD or world == PROCEDURAL_CITY_WORLD \
			or world == PROCEDURAL_V5_WORLD


# I mondi procedurali rigenerano il layout dal seme di partita (v4, v5); i
# mondi fissi (v2, v3) ignorano il seme.
static func is_procedural_world(world: int) -> bool:
	return world == PROCEDURAL_CITY_WORLD or world == PROCEDURAL_V5_WORLD


# Catalogo locazioni del mondo: 1 => LOCATIONS (6), 2 => +EXPANDED (48),
# 3/4/5 => +V3 (72). Mondo ignoto => LOCATIONS (fallback conservativo v1).
static func locations_for_world(world: int) -> Array:
	if _locations_by_world.has(world):
		return _locations_by_world[world]
	var defs: Array = LOCATIONS
	if world == CURRENT_WORLD:
		defs = LOCATIONS + EXPANDED_LOCATIONS
	elif uses_v3_catalog(world):
		defs = LOCATIONS + EXPANDED_LOCATIONS + V3_LOCATIONS
	_locations_by_world[world] = defs
	return defs


# Catalogo lotti sede del mondo, in ordine di catalogo: v1 => vuoto (nessun
# lotto sede), v2 => HQ_SITES (8), v3/v4/v5 => HQ_SITES + HQ_SITES_V3_NEW (12).
static func hq_sites_for_world(world: int) -> Dictionary:
	if _hq_catalog_cache.has(world):
		return _hq_catalog_cache[world]
	var catalog: Dictionary = {}
	if world == CURRENT_WORLD:
		catalog = HQ_SITES
	elif uses_v3_catalog(world):
		catalog = HQ_SITES.merged(HQ_SITES_V3_NEW)
	_hq_catalog_cache[world] = catalog
	return catalog

# Unità consegnabili per veicolo in un giro giornaliero (capienza furgone).
# Issue #38: 160 = due distributori pieni da 80 (MACHINE_CAPACITY).
const VEHICLE_CAPACITY := 160
const VEHICLE_STOPS := 4
# Issue #58: guardia contro gli split di rifornimento minimi e costosi. Una
# sosta aggiuntiva per un cliente viene rinviata se porta al massimo
# SPLIT_GUARD_MAX_UNITS unità e il suo trasporto costa più di
# SPLIT_GUARD_MIN_TRANSPORT, a meno che la prima sosta non copra già la
# domanda giornaliera prevista della locazione (scaffali pieni).
const SPLIT_GUARD_MAX_UNITS := 10
const SPLIT_GUARD_MIN_TRANSPORT := 5.0
const VEHICLE_PRICE := 180.0
const VEHICLE_RESALE := 126.0
const VEHICLE_UPKEEP := 4.0
const STAFF_HIRE_COST := 25.0
const STAFF_WAGE := 14.0
# Tecnici (issue #25): ogni tecnico assunto ripara UNA macchina guasta al
# giorno (spesa REPAIR_COST a carico della cassa); i posti sono limitati
# dal livello della sede.
const TECHNICIAN_HIRE_COST := 40.0
const TECHNICIAN_WAGE := 18.0
# Commerciale unico aziendale: stipendio giornaliero senza costo di ingresso.
# Lo sblocco richiede una sede operativa (almeno una squadra) e una rete
# minima di macchine attive distribuite su piu' concessioni attive.
const COMMERCIAL_SALARY := 14.0
const COMMERCIAL_WAGE := COMMERCIAL_SALARY
const COMMERCIAL_MIN_MACHINES := 3
const COMMERCIAL_MIN_CONCESSIONS := 2

static func hq_radius(level: int) -> int:
	return 20 + 5 * level if level > 0 else 0


static func hq_capacity(level: int) -> Dictionary:
	return {"vehicles": level, "staff": level, "technicians": level,
		"storage": 2 * level, "radius": hq_radius(level)}


static func hq_upkeep(level: int) -> float:
	return 6.0 + 2.0 * (level - 1) if level > 0 else 0.0


static func hq_upgrade_cost(level: int) -> float:
	return 150.0 * level if level > 0 and level < HQ_MAX_LEVEL else 0.0


static func weekday(on_day: int) -> String:
	return WEEKDAYS[posmod(on_day - 1, WEEKDAYS.size())]

const MACHINE_COST := 250.0
const MACHINE_WAREHOUSE_RESALE := MACHINE_COST * HQ_RESALE_FRACTION
# Issue #38: capienza del distributore 40 -> 80 (svuotamento ~2 -> ~4 giorni).
const MACHINE_CAPACITY := 80
# Issue #38: tetto delle vendite GIORNALiere per distributore, pari al vecchio
# valore effettivo di capacità: con 80 unità in scorta e domanda alta, una
# macchina vende al massimo 40 unità/giorno (vendite e ricavi invariati).
const MACHINE_DAILY_CAP := 40
const REPAIR_COST := 40.0

# Concessioni
const GRACE_DAYS := 7             # giorni di grazia per il rinnovo dopo la scadenza
const PREFERRED_BONUS := 1.25     # moltiplicatore domanda sui prodotti preferiti
const RENEW_PUBLIC_RENTS := 3.0   # rinnovo pubblico = N canoni giornalieri
const RENEW_PRIVATE_FRAC := 0.5   # rinnovo privato = frazione del patto
const RIVAL_MIN := 0.8            # offerta rivale: range moltiplicativo sul canone base
const RIVAL_MAX := 1.4

# Reputazione (v0.6.0): delta applicati dalla simulazione (GameState).
# Estratti come costanti qui, non nella logica, per bilanciare la crescita
# della reputazione senza toccare il codice:
#  - REP_SOLD_OUT_BONUS: una macchina che va a sold-out segnala domanda alta;
#  - REP_NOSALE_PENALTY: una macchina che non vende nulla (scorte esaurite
#    o domanda insufficiente) segnala cattiva gestione;
#  - REP_LOSS_PENALTY: si perde la concessione (mancato rinnovo entro la
#    grazia) e la reputazione ne risente.
const REP_SOLD_OUT_BONUS := 0.6
const REP_NOSALE_PENALTY := 0.25
const REP_LOSS_PENALTY := 2.0

# Fattori di bilanciamento (da rifinire playtestando).
const CONVERSION := 0.20     # conversione passaggi -> clienti interessati
const ELASTICITY := 1.2      # sensibilità della domanda al prezzo
const WEAR_PER_DAY := 0.6    # usura base giornaliera
const WEAR_PER_SALE := 0.04  # usura per ogni vendita

# Guasti legati all'usura (issue #24): la probabilità di guasto cresce al
# calare della condizione. Sopra BREAKDOWN_SAFE_CONDITION il rischio è nullo;
# a condizione 0 raggiunge BREAKDOWN_MAX_CHANCE (interpolazione lineare).
# Con BREAKDOWN_SAFE_CONDITION = 50 e BREAKDOWN_MAX_CHANCE = 0.30 una
# condizione 25 dà 15% (come il vecchio tasso fisso sotto soglia).
const BREAKDOWN_SAFE_CONDITION := 50.0
const BREAKDOWN_MAX_CHANCE := 0.30


static func prestige_traffic_multiplier(score: float) -> float:
	return 1.0 + clampf((score - 50.0) / 50.0, -1.0, 1.0) * 0.12


static func breakdown_chance(condition: float) -> float:
	if condition >= BREAKDOWN_SAFE_CONDITION:
		return 0.0
	return BREAKDOWN_MAX_CHANCE * clampf((BREAKDOWN_SAFE_CONDITION - condition) / BREAKDOWN_SAFE_CONDITION, 0.0, 1.0)


static func product_by_id(id: String) -> Dictionary:
	for p in PRODUCTS:
		if p["id"] == id:
			return p
	return {}


# Tipo di distributore per prodotto (issue #63, v0.22): tre famiglie distinte
# in mappa e nel pannello. Caffè -> "coffee"; snack e panini -> "snack";
# bibite (acqua, soda, energy) e fallback -> "drinks". Helper unico condiviso
# da CityMap, Main e test.
const MACHINE_TYPES := ["coffee", "snack", "drinks"]


static func machine_type_for_product(product_id: String) -> String:
	match product_id:
		"coffee":
			return "coffee"
		"snack", "sandwich":
			return "snack"
		_:
			return "drinks"


# Definizione di una locazione per id (LOCATIONS + EXPANDED_LOCATIONS +
# V3_LOCATIONS). Helper di sola lettura usato da GameState/SaveSystem per
# lookup (es. max_machines di una locazione salvata). Id sconosciuto => {}.
static func location_def(id: String) -> Dictionary:
	for d in LOCATIONS:
		if String(d["id"]) == id:
			return d
	for d in EXPANDED_LOCATIONS:
		if String(d["id"]) == id:
			return d
	for d in V3_LOCATIONS:
		if String(d["id"]) == id:
			return d
	return {}
