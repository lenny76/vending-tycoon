# Analisi mappa v3 (world_version 3) — issue #62

> Stato: fasi 1–3 completate (geometria, core/dati/salvataggi, mappa/UI) e rilasciate in v0.23.

## Decisioni
- **Griglia:** 192×232 tile (world 3072×3712 px, ~2,3× l'area di v2), vista top-down dritta.
- **7 strisce orizzontali di lotti** (8 tile di altezza), di cui 4 esistenti (v2) + 3 nuove fasce sud E/F/G.
- **72 locazioni** = 48 esistenti (v2) + 24 nuove (`GameData.V3_LOCATIONS`). Id/nomi fissi qui sotto.
- **12 lotti sede** 10×6 = 8 esistenti + 4 nuovi (`hq_nord`, `hq_lungofiume`, `hq_sud_d`, `hq_sud_e`).
- **Compatibilità:** i salvataggi v1/v2 restano sulla loro mappa; le nuove partite useranno v3. `CURRENT_WORLD`/`LATEST_WORLD` e `SaveSystem` da aggiornare in fase core (gameplay), non in fase geometria.
- Riferimenti di stile/UX: TheoTown (principale), OpenTTD (scala), Pocket City 2 (mobile), Mini Motorways (traffico), SimCity 4 (vocazioni).

## Geometria v3 concordata
- Regione v2 traslata di **+32 in x** (offset OVEST=32): strade, 48 quartieri, 8 lotti sede, blocchi e fiume mantengono le posizioni relative.
- Fiume esteso a tutta larghezza: `Rect2(0,48,192,8)`. Arterie N/S/C/D esistenti estese a x 0..192 (`y=30,72,104,122`).
- Strade locali esistenti traslate +32 in x (`x=46,90,138`): nord `y=0..48`, sud `y=56..232`. Nuovo ponte est `Rect2(172,0,2,104)` (terzo ponte, attraversa il fiume).
- Nuove arterie sud a tutta larghezza: `y=150`, `y=182`, `y=210` (h 2).
- Nuove strisce lotti (8 tile): **E y=152..160**, **F y=184..192**, **G y=212..220**; 8 lotti per striscia, 2 per colonna tra le verticali `x=46,90,138` (vicolo di 1 tile tra i due lotti della colonna, margini 0-2 tile dai bordi liberi; ogni lotto affacciato all'arteria).
- Nuovi lotti sede: `hq_nord` `(8,24,10,6)` (tocca arteria N), `hq_lungofiume` `(162,40,10,6)` (tocca ponte est), `hq_sud_d` `(20,144,10,6)` e `hq_sud_e` `(164,144,10,6)` (toccano arteria E). Da verificare nel validatore: nessuna sovrapposizione con lotti/strade/fiume/blocchi e distanza strada ≤ 2.
- Blocchi urbani v3: blocchi v2 traslati +32, più blocchi decorativi nelle fasce libere new (margini laterali 0..32 e 160..192, fasce tra le strisce e bordi), con zone di vocazione (residential/commercial/industrial/green) senza sovrapposizioni.
- Validatore `MapData.layout_errors(layout)` deve restare vuoto; test geometria v3 in `tools/test_layout.gd`.

## Nuove 24 locazioni (id, nome, fascia)
### Fascia E (y 152)
| id | nome | tipo | traffico | max | costo | rep_min | preferiti | ritmo (fer/sab/dom) |
|---|---|---|---|---|---|---|---|---|
| airport | Aeroporto | pubblico | 122 | 4 | canone 18 | 64 | coffee, energy | 1.15, 1.00, 0.85 |
| high_school | Liceo | pubblico | 96 | 2 | canone 10 | 56 | snack, soda | 1.15, 0.65, 0.30 |
| dental_clinic | Studio dentistico | privato | 68 | 2 | patto 280 | 0 | water, coffee | 1.20, 0.65, 0.45 |
| media_library | Mediateca | pubblico | 62 | 2 | canone 6 | 52 | coffee, water | 1.05, 0.95, 0.55 |
| electronics | Negozio elettronica | privato | 74 | 2 | patto 300 | 0 | energy, soda | 1.00, 1.35, 1.15 |
| bookstore | Libreria | privato | 56 | 2 | patto 210 | 0 | coffee, sandwich | 1.05, 1.05, 0.65 |
| community_center | Centro civico | pubblico | 78 | 3 | canone 8 | 50 | water, coffee | 1.10, 0.90, 0.60 |
| veterinary | Clinica veterinaria | privato | 60 | 2 | patto 240 | 0 | water, snack | 1.15, 0.75, 0.50 |

### Fascia F (y 184)
| id | nome | tipo | traffico | max | costo | rep_min | preferiti | ritmo |
|---|---|---|---|---|---|---|---|---|
| aquarium | Acquario | pubblico | 92 | 3 | canone 11 | 58 | water, snack | 0.75, 1.55, 1.55 |
| science_museum | Museo della scienza | pubblico | 84 | 3 | canone 9 | 56 | coffee, sandwich | 0.95, 1.35, 1.30 |
| food_hall | Mercato coperto | privato | 88 | 3 | patto 360 | 0 | sandwich, soda | 0.95, 1.45, 1.20 |
| bowling | Bowling | privato | 80 | 2 | patto 320 | 0 | soda, snack | 0.70, 1.70, 1.45 |
| arcade | Sala giochi | privato | 78 | 2 | patto 300 | 0 | energy, soda | 0.70, 1.65, 1.50 |
| live_club | Live club | privato | 90 | 2 | patto 370 | 0 | energy, soda | 0.60, 1.90, 1.15 |
| skate_park | Skate park | pubblico | 66 | 2 | canone 5 | 50 | energy, water | 0.80, 1.55, 1.55 |
| hostel | Ostello | privato | 86 | 3 | patto 340 | 0 | water, coffee | 0.95, 1.30, 1.15 |

### Fascia G (y 212)
| id | nome | tipo | traffico | max | costo | rep_min | preferiti | ritmo |
|---|---|---|---|---|---|---|---|---|
| business_park | Parco aziendale | privato | 98 | 4 | patto 420 | 0 | coffee, energy | 1.25, 0.55, 0.35 |
| logistics_hub | Centro logistico | privato | 104 | 3 | patto 390 | 0 | coffee, water | 1.20, 0.70, 0.40 |
| data_center | Data center | privato | 70 | 2 | patto 330 | 0 | coffee, energy | 1.25, 0.60, 0.35 |
| solar_farm | Parco solare | privato | 48 | 2 | patto 190 | 0 | water, soda | 1.00, 1.05, 1.00 |
| print_shop | Tipografia | privato | 64 | 2 | patto 250 | 0 | coffee, snack | 1.20, 0.80, 0.40 |
| kindergarten | Asilo | pubblico | 72 | 2 | canone 6 | 50 | water, snack | 1.15, 0.55, 0.30 |
| water_park | Parco acquatico | pubblico | 86 | 3 | canone 10 | 57 | water, soda | 0.55, 1.80, 1.80 |
| marina | Marina | pubblico | 94 | 3 | canone 11 | 59 | water, sandwich | 0.90, 1.45, 1.35 |

## Nuovi lotti sede (nomi)
- `hq_nord` → «Lotto nord»
- `hq_lungofiume` → «Lotto lungofiume»
- `hq_sud_d` → «Lotto sud D»
- `hq_sud_e` → «Lotto sud E»

## Fasi
1. **Geometria** (mappa-ui): MapData v3 + test geometria; v2 intatto.
2. **Core/dati/save** (gameplay): GameData v3, `world_version` 3 / LATEST_WORLD, SaveSystem, RoadDistance cache per mondo, GameState gate `>=2`, test v3 + v2 legacy + bilancio.
3. **Mappa/UI** (mappa-ui): CityMap/Minimap/UI con world 3, fit/zoom/LOD, etichette, 72 locazioni/12 sedi; screenshot 430×930 e 1280×720.
4. **Collaudo/release** (verifica+coordinatore): suite completa, smoke, prestazioni, README/CHANGELOG, v0.23.
