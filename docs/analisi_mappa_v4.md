# Mappa v4 — geometria procedurale per seme (issue #73)

## Fase 1: contratto

`MapData.layout_for_seed(seed, 4)` e `MapData.generate_layout(seed, 4)` chiamano
`MapData.expanded_v4_layout(seed)`. La griglia resta quella di v3: 192×232 tile
da 16 px (3072×3712 px). Il dizionario espone `roads`, `districts`, `river`,
`bridges`, `blocks`, `hq_sites`, `grid_w`, `grid_h`, `world_w`, `world_h` e
`world_version: 4`. Le coordinate geometriche sono in tile; un pad centrato
può usare mezze tile, come nelle versioni precedenti.

I 72 ID, nomi e colori delle locazioni e i 12 ID e nomi delle sedi vengono
dai cataloghi v3. Il limite commerciale resta `GameData.location_def(id)
["max_machines"]`: è un input alla geometria, non viene derivato dal numero
di slot fisici. Le sedi restano 10×6. I mondi v1/v2/v3 conservano i generatori,
i validatori e i layout esistenti; il mondo predefinito non cambia in questa
fase. Il seme 0 è procedurale in v4 e rimane legacy solo in v1.

## Algoritmo

1. Un `RandomNumberGenerator` locale, inizializzato con il seme della partita,
   determina quota e spessore del fiume e il numero e la posizione di 2–3 assi
   nord–sud. Solo questi assi, elencati anche in `bridges`, passano sull'acqua.
2. In ciascuna colonna e su ciascuna sponda, si scelgono numero e posizione
   dei tagli orizzontali indipendentemente. I tagli riservano strade da 2 tile
   e distribuiscono lo spazio rimanente tra isolati di altezza minima 25 tile.
   Gli assi sono collegati dalle strade interne alle colonne. Vicoli corti,
   con un solo sbocco, partono dagli assi.
3. Ogni isolato riserva due fronti su strada verticale, separati dal corridoio
   del vicolo, e due su strade orizzontali, separati lateralmente. Il lato
   verticale e, dove possibile, il bordo orizzontale si scelgono per isolato
   o per fronte. I rettangoli decorativi occupano la superficie libera dietro
   i fronti orizzontali, anche se il relativo fronte non viene assegnato.
4. Si mescolano i fronti con Fisher–Yates usando lo stesso RNG e si assegnano
   senza rimpiazzo alle locazioni e poi alle sedi. Misure dei lotti e offset
   lungo strada variano entro il fronte riservato. L'ordine di catalogo negli
   array finali è stabile; ciò che varia è la geometria di ogni ID.

La costruzione non usa tentativi di piazzamento, scansioni della griglia o
fallback. Anche nel caso minimo (3 colonne, 2 isolati a nord e 5 a sud per
colonna) produce 21×4 = 84 fronti: esattamente il fabbisogno. Nel caso massimo
ci sono 64 fronti per orientamento, meno di 72, quindi le locazioni usano
necessariamente entrambi gli orientamenti. Le colonne sono larghe almeno 42
tile; ciò lascia due fronti orizzontali di almeno 14 tile, mentre i fronti
verticali sono lunghi almeno 9 tile. Ogni fronte può ospitare qualunque
contratto attuale (fino a 4 macchine, quindi da 12 tile orizzontali o 8
verticali) oppure una sede. Se in futuro aumenta il massimo contrattuale,
verificare questi margini insieme ai test prima di cambiare il catalogo.

## Invarianti e test

Il generatore lascia almeno 1 tile dalle strade non serventi: ogni lotto
tocca la propria strada e non dipende dall'ordine di spareggio di
`pad_for_in`, `pads_for_in` o `max_slots_for_in`. Il validatore v4 verifica
dimensioni, ID e metadati, occupazione, capacità, pad, fronti e ponti.
Le uniche sovrapposizioni ammesse sono le intersezioni ortogonali tra strade
e gli attraversamenti del fiume dichiarati come ponti. La rete si verifica
con una visita sul grafo dei rettangoli stradali: con coordinate intere,
la presenza di una cella in comune o di un bordo condiviso di almeno una
tile equivale alla connettività a quattro vicini. Un contatto diagonale non
collega due strade.

`tools/test_mappa_v4.gd` (incluso nel runner) verifica 64 semi, compresi 0 e
semi negativi. Confronta la geometria anche senza ID, prova layout manomessi
e, su cinque semi, usa `RoutePlanner.road_cells` / `nearest_road_cell` per
verificare la raggiungibilità di tutte le sedi e dei pad singoli e multipli
con una BFS sulle celle. `tools/test_layout.gd` continua a coprire v1/v2/v3.

| Seme | Locazioni su strade verticali | Centri x distinti | Centri y distinti | Strade |
|---:|---:|---:|---:|---:|
| 0 | 33/72 (45,8%) | 55 | 63 | 35 |
| 1 | 42/72 (58,3%) | 52 | 62 | 43 |
| 2 | 34/72 (47,2%) | 54 | 61 | 34 |
| 42 | 34/72 (47,2%) | 54 | 62 | 34 |
| 12345 | 38/72 (52,8%) | 55 | 61 | 46 |

## Fase 2 — core: LATEST_WORLD=4, RoadDistance seed-aware, salvataggi

Le nuove partite partono in v4 con 72 locazioni e 12 lotti sede, gli stessi
cataloghi del v3 (inclusi i bersagli degli imprevisti). `CURRENT_WORLD`
rimane v2 per le fixture. Lo schema di salvataggio non cambia: al
caricamento si mantengono `world_version` e `seed` originali, senza
promuovere i mondi precedenti. La sede singola dello schema 1 è ammessa
solo in v2.

`RoadDistance.distance(world_version, site_id, location_id, seed_value := 0)`
usa `MapData.generate_layout(seed_value, 4)` in v4; la cache distingue mondo
e seme intero, con chiave seme 0 per v2/v3 e nessuna distanza per v1.
`GameState.hq_road_distance` passa il seme attivo; copertura, preventivi e
consegne usano la stessa rete. `CityMap` usa già versione e seme della
partita. `RoutePlanner.build_config` riceve il layout dal chiamante: non
ha chiamanti in gioco o nelle anteprime; i chiamanti v2 dei test restano
validi e `test_mappa_v4_core.gd` lo prova anche sul layout attivo v4.
L’accesso stradale delle sedi v4 parte dal fronte reale del lotto; v2/v3 conservano il centro e le distanze storiche.

I test verificano il round-trip di v4 (stesso layout), la compatibilità
di v2/v3 (v3 resta fisso), la diagnostica da snapshot e, su due semi
distinti, distanze, copertura, preventivi e costo del giro di consegne.

## Fase 3 — resa mappa/UI e verifiche

- **Fiume:** in v4 l'impalcato è l'intersezione di ciascun asse in
  `bridges` con `river`. Parapetti e ombre sono limitati all'impalcato,
  i riflessi non lo attraversano, e la minimappa ne evidenzia la posizione.
  Sulle rive l'asse ha marciapiedi normali. Gli arredi seguono i bracci
  degli incroci; il traffico e la tipologia dei blocchi non dipendono
  dall'ordine fisso dei quartieri v3.
- **Lotti:** il fronte è ricavato dai pad. Il retro ospita le sagome
  degli atlanti esistenti, i vialetti e le luci; i pad verticali non
  condividono più l'ingombro dei distributori o degli avvisi. Un clic su
  un pad occupato apre quello slot; il lotto e gli slot liberi mantengono
  l'accesso al pannello della locazione. Sedi e attività condividono il
  filtro anticollisione per i nomi; il lotto puntato ha la priorità.
  Il fit desktop mostra l'intera città con margini laterali, il portrait
  riempie la vista e permette di esplorare con pan e minimappa.
- **Rotte:** in gioco le anteprime e i consuntivi continuano a usare
  `RoadDistance` col seme attivo; le fermate grafiche risolvono gli ID
  sui pad del layout corrente. Nessun chiamante UI pianifica un percorso
  via `RoutePlanner.build_config`. Un cambio di layout scarta anche
  l'eventuale polilinea precedente. Nessuna nuova API di simulazione.
- **Verifiche:** `tools/test_mappa_v4_ui.gd` avvia una partita col campo
  seme vuoto e con semi espliciti, verifica impalcati/riflessi, ingombri,
  fit, minimappa, clic su sede e slot, anteprima Rete, ripristino da
  salvataggio e resa legacy dei ponti/lotti v3. `tools/run_tests.ps1`:
  **27/27**, zero `FAIL` e zero `SCRIPT ERROR`. Smoke Windows non-headless
  per i semi 1 e 42 a 1280×720 e 430×930: PNG delle dimensioni richieste,
  fiume e ponti visibili, due dettagli della Stazione con pad affiancati
  verticalmente, exit 0 e nessun `SCRIPT ERROR`. Riproducibile con
  `VT_DEMO=1`, `VT_DEMO_SEED=1` o `42`, `VT_SHOT=1`, `VT_SHOT_PATH` e
  `--resolution`; `VT_DEMO_DETAIL=station` inquadra la Stazione.
