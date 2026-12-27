# Mappa v5 - geometria procedurale (attivata nel core)

Stato: **attivata nel core** (`GameData.PROCEDURAL_V5_WORLD = 5`,
`GameData.LATEST_WORLD = 5`): le nuove partite usano v5; nessun salvataggio o
layout v1-v4 cambia (i salvataggi v4 continuano a caricare il loro mondo, le
fixture v3/v4 restano esplicite). La geometria si raggiunge con
`MapData.layout_for_seed(seed, 5)`, `MapData.generate_layout(seed, 5)` e
`MapData.layout_errors(layout)` con `world_version == 5`. Il renderer
(`CityMap`) consuma ora le chiavi extra: in v5 `_draw_urban_blocks` legge
`block_zones` e disegna il tessuto compatto con lo stile della zona
(`_block_v5`, punto 4 sotto); i mondi v1-v4 mantengono il percorso storico
invariato.

## File

- `src/map/MapGeometryV5.gd` (nuovo): generatore e validatore v5. Non ha
  `class_name`: `MapData` lo carica per percorso (`load`) dentro i due rami v5
  di `layout_for_seed` e `layout_errors`, evitando riferimenti ciclici.
- `src/map/MapData.gd`: aggiunti solo due rami v5 (nessuna modifica ai
  generatori/validatori v1-v4).
- `src/core/GameData.gd`, `src/core/RoadDistance.gd`, `src/core/SaveSystem.gd`,
  `src/core/GameState.gd`: attivazione v5 nel core (costante di mondo, seme
  delle distanze per i mondi procedurali, commenti; nessuno schema nuovo).
- `tools/test_mappa_v5.gd` (nuovo): test su 64 semi + confronto con v4.
- `tools/test_mappa_v5_core.gd` (nuovo): contratto core dell'attivazione —
  nuova partita v5, distanze per seme e cache a 64 bit, round-trip
  salvataggio, diagnostica, non-regressione di v4/v3/v1.
- `src/map/CityMap.gd` (fase UI): renderer compatto v5 (`_block_v5` e zone)
  con percorso v1-v4 invariato; nessun cambiamento grafico/logico ai mondi
  legacy.
- `tools/test_mappa_v5_ui.gd` (nuovo): test UI headless del tessuto v5
  (zone, lotti a filo bordo, minimappa, zoom/fit, overlay «Rete»).
- `tools/test_mappa_v4_ui_explicit.gd` (nuovo): test UI headless del mondo v4
  forzato esplicitamente (non-regressione del percorso storico).
- `docs/analisi_mappa_v5.md` (questa nota).

## Contratto del layout

Stessa griglia e stesse chiavi di v4, per restare compatibile con `CityMap` e
`Minimap` senza toccarli:

- `roads`, `districts`, `river`, `bridges`, `blocks`, `hq_sites`,
  `grid_w`/`grid_h` (192x232), `world_w`/`world_h` (3072x3712),
  `world_version: 5`;
- 72 quartieri e 12 sedi dai cataloghi v3 (`DISTRICTS_V2 + DISTRICTS_V3_NEW`,
  `HQ_SITES_V2 + HQ_SITES_V3_NEW`), con `id`, `name`, `color` (solo
  quartieri), `rect` e in piu `zone` (vocazione dell'isolato d'origine);
- `blocks`: rettangoli decorativi; in piu `block_zones`, array di stringhe
  parallelo a `blocks` con la zona del tessuto (`residential`, `commercial`,
  `industrial`, `green`);
- `isolati`: array di `{rect, zone}` (rettangoli liberi da strade non locali,
  con la vocazione). Contengono anche le strade locali (`stubs`) e la chiave
  interna `interior` usata solo in generazione.

I consumatori attuali ignorano le chiavi extra; per il consumo futuro (renderer
che legge `block_zones`/`isolati`) non serve un nuovo formato.

## Pipeline (6 fasi, una funzione statica ciascuna)

1. **Terreno** `_terrain`: fiume a tutta larghezza (y 76..92, spessore 6..9),
   acqua non edificabile, attraversato solo dagli assi verticali (ponti).
2. **Viario** `_road_network`: gerarchia
   - assi verticali a piena altezza (4..6, anche `bridges`), con colonne tra
     essi larghe 14..46 tile;
   - lungofiume (uno per sponda) + collettori orizzontali a tutta larghezza
     che dividono ogni sponda in 3..6 bande (altezza 12..30 tile; almeno 2
     bande per sponda sono portate ad almeno 18 tile);
   - strade locali `_locals`: 2..4 stub verticali (lunghi 4..11, larghi 2) che
     nascono da un collettore e penetrano nell'isolato restando a >= 1 tile da
     ogni altra strada; niente stub nei parchi.
   Gli **isolati** sono i rettangoli colonna x banda (griglia regolare stile
   SimCity, molto piu' compatta di v4: area media ~520-750 tile² contro
   blocchi/bande da 25+ tile di altezza di v4).
3. **Vocazioni** `_vocations`: ogni isolato riceve una zona PRIMA di
   lottizzare: industria lungo il fiume, centro commerciale compatto,
   anello residenziale, periferia mista, verde intenzionale (piazze/giardini,
   max 1 per banda) e minimi per zona (5 commerciali, 12 residenziali,
   8 industriali, 4 verdi). La zona guida forma/densita' dei lotti, non gli id.
4. **Parcellazione** `_parcellate`: lotti **anonimi** con fronte, misura e
   accesso, senza alcun id:
   - colonne laterali lungo le avenue (fronte verticale, larghezza 4..6);
   - file superiore e inferiore lungo i collettori (fronte orizzontale,
     profondita' 4..6);
   - interno libero destinato al tessuto; gli isolati `green` non producono
     lotti (tutto parco).
   I lotti sono consecutivi (fronte continuo) e le file sono tagliate attorno
   alle strade locali con 1 tile di rispetto, cosi' ogni lotto ha **un solo
   fronte stradale** a distanza 0 (nessun pareggio, requisito del validatore).
5. **Tipizzazione** `_typify`: prima i 12 lotti sede (10x6, fronte
   orizzontale, preferenza per la zona commerciale, avanzi a tessuto), poi i 72
   id in ordine di capacita' decrescente (4 -> 3 -> 2) con ordine mescolato dal
   seme dentro ogni fascia. Per ogni id si sceglie tra le parcelle idonee
   (`floor(larghezza/3)` su fronte orizzontale o `floor(altezza/2)` su fronte
   verticale >= `max_machines`, stessa regola di `max_slots_for_in`):
   - preferenza morbida per la vocazione affine (liste `INDUSTRIAL_IDS`,
     `COMMERCIAL_IDS`, altrimenti residenziale);
   - preferenza per la capacita' esatta (non si spreca un lotto grande);
   - scelta uniforme col RNG del seme tra i candidati rimasti.
   Se un id non trova parcella, `generate()` riprova l'intera geometria con un
   seme derivato deterministico (`seed + attempt * 1000003`, max 8 tentativi):
   stesso seme => stesso layout, sempre.
6. **Tessuto** `_tessuto`: riempie lo spazio rimasto con blocchi decorativi
   coerenti con la zona (nessuna evoluzione storica): avanzi delle parcelle e
   lotti anonimi non tipizzati (fusi in blocchi continui lungo la stessa
   riga/colonna della stessa zona) + griglia di blocchi negli interni degli
   isolati (misure per zona in `ZONE`, passaggi di 1 tile), parchi negli
   isolati verdi. Nessun blocco interseca strade, fiume o lotti.

## Invarianti verificati da `MapGeometryV5.layout_errors`

- dimensioni v5, fiume a tutta larghezza con due sponde;
- strade: Rect2 interi in griglia, larghezza 2, lunghezza >= 4, almeno una
  strada locale (<= 11); ponti = assi verticali che attraversano entrambe le
  sponde; nessun asse parallelo sovrapposto; strada nel fiume solo se ponte;
  rete connessa (BFS sui rettangoli + BFS indipendente sulle celle del planner
  nel test);
- 72 quartieri + 12 sedi da catalogo (id unici, nome/colore), lotti non
  sovrapposti a strade/fiume/altri lotti, sede 10x6, quartiere lato >= 4,
  fronte stradale **univoco** a distanza 0 (`_v4_access_road`), slot fisici
  >= `max_machines`, pad 3x2 (singoli e multipli) validi, fronti sia
  orizzontali sia verticali;
- `isolati` validi (dentro griglia, senza sovrapposizioni ne' con strade non
  locali/fiume, vocazione nota); ogni quartiere, sede e blocco cade dentro un
  isolato; la `zone` dichiarata coincide con quella dell'isolato; `block_zones`
  parallelo a `blocks` con zone note.

## Verifiche eseguite

- `tools/test_mappa_v5.gd`: 64 semi (inclusi 0, 1, 2, 42, estremi interi),
  0 fallimenti: validatore pulito, determinismo completo
  (`layout_for_seed == generate_layout`), v5 diversa da v4 per gli stessi semi,
  geometrie tutte distinte, id/capacita'/pad, BFS indipendente, casi negativi
  (inclusi quelli specifici v5: isolati mancanti, `block_zones` spaiato,
  vocazione ignota, isolati sovrapposti, zona incoerente), copertura piena
  griglia (isolati + strade non locali + fiume = 192x232) e strade locali
  dentro gli isolati.
- `tools/test_layout.gd`: 0 fallimenti.
- `tools/test_mappa_v4.gd`: 64 semi, 0 fallimenti.
- Altre regressioni mappa: `test_avvisi_mappa.gd`, `test_mappa_v4_core.gd`,
  `test_mappa_v4_ui.gd`, `test_slot_mappa.gd`: tutti verdi.
- Confronto con v4 (semi 1 e 42, metriche calcolate dal test):

| metrica | v4 seme 1 | v5 seme 1 | v4 seme 42 | v5 seme 42 |
|---|---|---|---|---|
| strade | 43 | 19 | 34 | 20 |
| isolati | - | 60 (area media 625) | - | 70 (area media 530) |
| blocchi decorativi | 49 | 453 (area media 60) | 38 | 473 (area media 56) |
| copertura suolo edificabile (lotti+sedi+tessuto) | 18,1% | 82,2% | 17,3% | 81,3% |
| concessioni+sedi | 12,1% | 9,9% | 12,8% | 10,1% |
| lotti con fronte a strada | 100% | 100% | 100% | 100% |
| lotti a contatto con un altro lotto | 0% | 41,7% | 0% | 36,9% |
| fronte stradale occupato da costruito | - | 70,0% | - | 58,8% |
| lotti tipizzati integrati in fronti continui | - | 92,9% | - | 84,5% |

Lo schema ASCII v4|v5 per i semi 1 e 42 non e' nel repo: il test lo scrive
solo se e' impostata la variabile d'ambiente `V5_OUT_DIR`. Esempio:
`$env:V5_OUT_DIR = "$env:TEMP"; godot --headless --path . --script res://tools/test_mappa_v5.gd`.

## Fase UI: renderer compatto v5 e verifiche end-to-end

- `tools/test_mappa_v5_ui.gd` (nuovo, headless): su semi 1 e 42 verifica
  `block_zones` parallelo a `blocks` (453/473 blocchi), le 4 zone
  distinguibili nel tessuto, il fallback difensivo di `urban_block_zone`, i
  lotti a filo bordi con corpi/targhe/pad interni (7 su seme 1, 11 su seme 42),
  hitbox delle sedi valide anche a filo bordo, click sulla minimappa, fit/zoom
  sulla griglia 192x232 e overlay «Rete» (attivazione + focus/anteprima con
  `level_override`, WHAT-IF indipendente dall'economia). 25 controlli, tutti
  verdi. In headless `_draw` non viene invocato: qui si verifica solo il
  contratto dati/logico.
- `tools/test_mappa_v4_ui_explicit.gd` (nuovo, headless): il mondo v4 va
  forzato DOPO `start_new_game` (che riporta sempre a `LATEST_WORLD`):
  `game.world_version = 4; game._init_locations(); game.changed.emit()`.
  Su semi 7 e 42 verifica layout attivo identico a `layout_for_seed(seed, 4)`,
  assenza della chiave `block_zones` (renderer storico invariato), contenzione
  di corpi/targhe/pad di tutti i quartieri (in v4 i lotti non toccano i bordi),
  nomi e hitbox delle 12 sedi, minimappa, fit/zoom e HUD. 18 controlli, tutti
  verdi. I mondi v1-v3 restano coperti da `test_mappa_v4_ui.gd`/`test_mappa_v4.gd`.
- Suite completa `tools/run_tests.ps1` (PS7): **31/31 verdi** (29 preesistenti
  + i due nuovi test UI), 0 `SCRIPT ERROR`, 0 `FAIL`.
- Smoke portrait `VT_SMOKE_PORTRAIT=1`: exit 0, 0 errori di script.
- Screenshot reali (fuori dal repo, cartella temporanea utente
  `opencode/vt_v5_ui/`): semi 1 e 42 a 1280x720 e 430x930, piu' un dettaglio
  ravvicinato (`VT_DEMO_DETAIL=station`) e uno con overlay «Rete»
  (`VT_OVERLAY=distance`). Dimensioni PNG verificate; ispezione visiva:
  tessuto compatto con zone distinguibili (verde/industriale/grigio,
  commerciale/torrato, residenziale chiaro), strade con attraversamenti, auto,
  alberi, targhe dei quartieri e HUD/minimap corretti anche in portrait.
  Questo e' l'unico percorso in cui il codice `_draw` di `_block_v5` viene
  realmente eseguito (headless non disegna).

## Cosa manca per renderer e attivazione

Non modificato per vincolo di perimetro; da coordinare con l'orchestratore:

1. **Catalogo/attivazione mondo** (`src/core/GameData.gd`) — **fatto**:
   `PROCEDURAL_V5_WORLD := 5`, `uses_v3_catalog` esteso al 5 (quindi
   `is_expanded_world`, `locations_for_world` 72 e `hq_sites_for_world` 12
   seguono automaticamente), `LATEST_WORLD = PROCEDURAL_V5_WORLD`; nuovo
   helper `is_procedural_world(world)` per i mondi guidati dal seme.
2. **Distanze** (`src/core/RoadDistance.gd`) — **fatto**: il seme del layout
   viene passato per ogni mondo procedurale (`is_procedural_world`: v4 e v5);
   i mondi fissi (v2, v3) continuano con la geometria deterministica. La
   cache per (mondo, seme intero a 64 bit) esisteva già ed è invariata.
3. **Salvataggi** (`src/core/SaveSystem.gd`) — **fatto**: la validazione
   passa da `is_expanded_world`, che ora include v5; nessuno schema nuovo
   (`SCHEMA_VERSION` resta 2), aggiornati solo i commenti. I salvataggi
   v1-v4 restano validi e invariati.
4. **Renderer** (`src/map/CityMap.gd`) — **fatto**: `_draw_urban_blocks`
   dirama su `_layout_wv >= 5` PRIMA del codice storico; in v5 legge
   `layout["block_zones"]` e disegna ogni blocco con lo stile della sua zona
   (`_block_v5` + `_block_v5_residential/_commercial/_industrial/_green`,
   frame 0-8 dell'URBAN_ATLAS, TREE_SHEET e palette MapData.COL; `green` e
   il fallback `_` rendono un parco). Il percorso v1-v4 e' intatto: stessa
   formula di rng per blocco e stesso ordine di chiamata. Helper statico
   `CityMap.urban_block_zone(zones, index)` con fallback difensivo
   `"plaza"` (indici fuori gamma o zona sconosciuta), usato dai test in
   modalita' headless. `Minimap.gd` non richiede modifiche (verificato:
   legge solo chiavi gia' presenti). Lo strato statico si ridisegna solo a
   rebuild del layout (guardie `_layout_seed`/`_layout_wv`): nessun lavoro
   ripetuto per frame malgr la densita' (~450-470 blocchi contro ~40 in v4).
5. **Evidenza lotti/fronti**: i lotti tipizzati di v5 sono meno estesi in
   area di v4 (9,9-10,1% contro 12,1-12,8%) ma molto piu' integrati
   (41,7% contro 0% di lotti a contatto, 84-93% dei lotti affiancati da tessuto
   sullo stesso fronte) e il suolo edificabile e' coperto all'81-82% contro il
   17-18% di v4. Se si vorra' piu' area per i singoli lotti, i parametri da
   toccare sono `ZONE[*]["seg"]` (ampiezza segmenti di fronte) e
   `STRIP_MIN`/`STRIP_MAX` (profondita' file).
