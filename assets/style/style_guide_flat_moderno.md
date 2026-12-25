# Style guide — "Flat moderno con profondità"

Decisione del titolare (24/12/2026): si abbandona il look 8-bit (troppo minimale) per una
grafica **moderna flat con profondità**. Spiriti di riferimento: Mini Motorways, TheoTown
moderno, city-builder flat con pseudo-3D. Questa guida sostituisce il linguaggio retrò
(`MapData.COL`) per i nuovi asset; i file 8-bit esistenti restano in uso fino
all'integrazione e non vengono toccati.

## 0. Principi fissi

1. **Vista sempre dall'alto dritta.** Nessuna assonometria, nessuna isometria, nessuna
   prospettiva: si vede il "tetto" di ogni elemento, con un solo trucco pseudo-3D
   (faccciata sud più scura, §2).
2. **Leggibilità ridotta prima dell'estetica.** Il distributore occupa uno slot 3×2 tile
   (48×32 px di mappa) e viene disegnato a 32 px; le insegne stanno a 24 px; i passanti a
   8-16 px. Ogni dettaglio deve sopravvivere a quella scala: silhouette spesse, accenti di
   stato ad alto contrasto, mai dettagli fini come portatori di significato.
3. **Flat con profondità**: forme pulite e arrotondate, gradienti leggeri 2-3 toni per
   superficie, ombre portate morbide, nessun outline nero, nessun pixel grid,
   nessun fotorealismo, nessuna texture/rumore.
4. **Niente testo né emoji dentro gli sprite.** Le insegne sono riconosciute dalla
   silhouette del glyph, non da lettere.

## 1. Palette (HEX)

Toni evoluti (stessi idi della mappa attuale, saturazione/luminanza ripulite) così da
armonizzare con `MapData.COL` e `MapData.DISTRICTS_V2`.

### Terreno
| Ruolo | HEX | Note |
|---|---|---|
| Erba chiara (luce) | `#85A76E` | gradiente nord |
| Erba base | `#6F9159` | gradiente sud, resta "verde urbano" |

### Strade
| Ruolo | HEX | Note |
|---|---|---|
| Asfalto (nord/luce) | `#565B66` | gradiente verticale |
| Asfalto (sud/base) | `#474C56` | stesso idi del road 8-bit `#2E3036`, schiarito |
| Triglia centrale | `#E4C560` | evolue `road_line` `#D4BC5C` |

### Marciapiede / corsie
| Ruolo | HEX | Note |
|---|---|---|
| Marciapiede (nord) | `#C9C4B6` | grigio caldo chiaro |
| Marciapiede (sud) | `#BAB5A7` | giunti tonali, non neri |
| Cordolo ( bordo sud ) | `#A9A496` | banda di 1 tile-mondo |
| Pista ciclabile | `#8FAE86` | verde-grigio opzionale |

### Acqua / fiume
| Ruolo | HEX | Note |
|---|---|---|
| Fiume profondo | `#2E6386` | evolue `deep` `#2A5E79` |
| Fiume base | `#3E7CA0` | evolue `water` `#336D85` |
| Riflesso / shine | `#7FB7CF` | tratti arrotondati, alpha 45-60% |

### Quartieri — 6 toni urbani coordinati
Famiglie coordinadas; ogni quartiere mantiene il proprio idi (tabella in §6).

| Famiglia | HEX | Esempi |
|---|---|---|
| Blu pubblico/trasporti | `#6D92C0` | Stazione, Autostazione, Palazzetto |
| Sabbia uffici/cultura | `#B49767` | Ufficio, Museo |
| Azzurro sanità | `#8FC4E2` | Ospedale, Clinica |
| Verde parchi/sport | `#55A863` | Parco, Stadio, Coworking |
| Terracotta scuola/commercio | `#D0824E` | Scuola, Mercato, Panificio |
| Viola tempo libero | `#A87CC4` | Palestra, Cinema, Biblioteca |

### Lotto sede
| Ruolo | HEX | Note |
|---|---|---|
| Calcestruzzo lotto | `#A7ADB6` | piastra neutra "pronta a costruire" |
| Accento ambra (hq_centro) | `#D89E54` | evolue `HQ_COLS` |
| Accento azzurro (hq_quartiere) | `#6E93C8` | evolue `HQ_COLS` |
| Accento verde (hq_periferia) | `#8FAE6E` | evolue `HQ_COLS` |

### Distributore e accenti di stato
| Ruolo | HEX | Note |
|---|---|---|
| Corpo (nord/luce) | `#DE4E48` | evolue `machine` `#CE4040` — il rosso resta il brand |
| Corpo (sud/base) | `#C93B39` | gradiente verticale |
| Facciata sud | `#A83131` | banda inferiore ~15% più scura |
| Highlight bordo nord | `#E86A5C` | alpha ~40% |
| Vetro (nord) | `#2E3947` | gradiente |
| Vetro (sud) | `#222B36` | riflettore bianco alpha 8-10% |
| Trim / dettagli chiari | `#EDEFF2` | evolue `machine_g` |
| Display errore | `#17202B` | solo stato guasto |
| **LED attivo** | `#3ECF6E` | hue 140° |
| **LED scorte basse** | `#F2C94C` | hue 45° |
| **LED guasto** | `#E5484D` | hue 358° |

### Neutri UI (invariati rispetto a oggi)
`bg #161A22`, `text #F0F0EB`, `text_dim #B0B4BC`, `highlight #FADD60`.

## 2. Ombra portata e luce

- **Direzione luce**: da nord-ovest (alto-sinistra). L'ombra si getta a sud-est
  (basso-destra); la faccia **sud** di ogni volume è **12-18% più scura** del corpo
  (distributore: 15-18%, banda inferiore ≈ 16% dell'altezza); il bordo **nord** riceve un
  highlight interno **+8-14%** più chiaro (alpha 15-40%).
- **Colore ombra**: blu notte `#0A0E16`, **mai nero puro**.
- **Parametri** (offset x,y / blur / opacità):
  - scala mappa (tile 16 px): `(+1.5, +2)` / blur 2-3 / 22-28%;
  - sprite 32 px (distributore): `(+2, +3)` / blur 3-4 / 25-30%;
  - insegna 24 px: `(+1.5, +2)` / blur 2 / 25%;
  - prototipo 256 px (sheet distributore): `(+8, +12)` / blur 10-12 / 30%;
  - prototipo 128 px (insegne): `(+5, +7)` / blur 8 / 28%;
  - prototipo 64 px (passanti): `(+2, +4)` / blur 4 / 25%.
- L'ombra **non oltrepassa mai ~25% del sprite** e non deve sporcare i vicini: su mappa
  resta dentro il pad/lotto dell'elemento.

## 3. Angoli, raggi, bordi

- **Raggi** come frazione del lato minore: lotti/edifici 10-14%; corpo distributore 17%;
  vetro 7-8%; piastra insegna 23%; capsule/passanti 50% (tondi). I tile di superficie
  (erba/asfalto/acqua) restano squadrati per.tile in continuo.
- **Bordi**: nessun outline nero né scuro pesante. Separazione solo tonale: bordo più
  scuro dello stesso idi (25-30% di darken, 1 px a scala di gioco, 2-3 px sui prototipi)
  ed eventuale highlight interno nord bianco 15-20%.
- **Gradienti**: 2-3 toni per superficie, verticali (nord chiaro → sud scuro), mai più di
  tre stop; i riflettenti (vetro, acqua) sono bande/tratti con alpha, non mesh.

## 4. Do / Don't

**DO**: gradienti 2-3 toni per superficie; ombre morbide blu-notte con offset sud-est;
angoli arrotondati coerenti; facciata sud 12-18% più scura per fingere l'altezza; accenti
di stato alla massima saturazione su corpo desaturato; silhouette spesse e chiuse che
reggono a 16-24 px; palette unica coordinata con `MapData.COL`. **DON'T**: outline neri
pesanti; pixel grid / scalini duri / aliasing voluto; fotorealismo, rumore, texture
fotografiche; isometria o prospettiva; testo o emoji dentro gli sprite; più di 3 toni per
superficie; ombre dure o nere; dettagli fini come unico portatore di significato (a 32 px
non si leggono).

## 5. I tre stati del distributore a 32 px

Il corpo (rosso, forma, ombra) è **identico** nei tre stati: lo stato si legge solo per
**LED (primario)** + **segnale strutturale (secondario)**, mai per dettagli fini.

| Stato | LED (alto-destra, ~4-5 px a 32 px) | Segnale strutturale |
|---|---|---|
| Attivo | verde `#3ECF6E` + glow | vetro pieno: 3 ripiani con prodotti colorati, riflettore acceso |
| Scorte basse | giallo `#F2C94C` + glow | vetro semi-vuoto: un solo ripiano con 2 prodotti, vetro spento (overlay scuro) |
| Guasto | rosso `#E5484D` + glow | vetro spento + display errore (strip scura con 2 barre rosse) + sportellino di servizio aperto (tacca scura a destra, battente fuori dal corpo) |

Verifica alla scala di gioco: i tre LED hanno hue 140°/45°/358° — distinguibili anche a
16-24 px e per daltonismo (verde/giallo/rosso + segnali strutturali diversi). A 32 px il
riempimento del vetro (pieno/mezzo/spento) e la tacca dello sportello restano leggibili.

## 6. File prototipo e griglie (per l'integrazione Godot)

| File | Griglia | Cella | Ordine celle |
|---|---|---|---|
| `assets/prototipi/distributore_moderno.png` (768×256, RGBA) | 1×3 | 256×256 | col 1 attivo, col 2 scorte basse, col 3 guasto (frame 0/1/2 come oggi) |
| `assets/prototipi/insegne_moderno.png` (768×512, RGBA) | 6×4 | 128×128 | ordine `GameData.LOCATIONS` + `EXPANDED_LOCATIONS` (station…coworking) |
| `assets/mappa/passanti_moderno.png` (256×128, RGBA) | 4×2 | 64×64 | 8 varianti abiti/capelli/pelli |
| `assets/style/tiles_concept_moderno.png` (512×128, opaco) | 1×4 | 128×128 | erba, asfalto+corsia, marciapiede, acqua |

Riduzione per la mappa: distributore 256→32 (come `MACHINE_FRAME_SIZE`), insegne
128→24 (come `DISTRICT_SIGN_SIZE`), passanti 64→8 (come `CITIZEN_FRAME_SIZE`, 16 se si
vuole più corpo), tile 128→16.

### 24 quartieri → colore evoluto (stesso idi di `MapData.DISTRICTS_V2`)
station `#6D92C0` · office `#B49767` · hospital `#8FC4E2` · park `#55A863` · school
`#D0824E` · gym `#A87CC4` · supermarket `#E8BC55` · stadium `#5FC492` · university
`#6A6AC0` · factory `#9BA0AA` · mall `#58BCC8` · bus_terminal `#D97E62` · market
`#E09A5E` · clinic `#BFDDEA` · library `#7E6FBE` · museum `#C9AE6E` · sports_center
`#62B4E4` · bakery `#EFD09A` · cinema `#9262B8` · workshop `#78828F` · swimming_pool
`#62DCEC` · post_office `#D4606A` · hotel `#E09CBD` · coworking `#9CC470`.
Glyph bianco su piastre scure/medie, glyph ink `#232833` su piastre chiare (luminanza
relativa > 0.35: supermarket, stadium, clinic, museum, bakery, coworking).

## 7. Rationale di armonizzazione

La palette evolve `MapData.COL` senza tradirlo: il terreno resta verde urbano (si schiarisce
da `#384840` a un sage `#6F9159`), l'acqua resta blu (`#336D85`→`#3E7CA0`), le strade resta
grigie con la triglia giallo-evoluta (`#D4BC5C`→`#E4C560`); il rosso del distributore
(`#CE4040`) resta il brand e diventa `#DE4E48` con facciata sud `#A83131`. I 24 colori
quartiere conservano esattamente l'idi di `DISTRICTS_V2` (stessa tinta, pulizia
saturazione), così lotti e insegne restano riconducibili alla mappa attuale; le ombre
blu-notte `#0A0E16` discendono dal `bg #161A22` e le piastre chiare dei passanti dal
`machine_g`. Il risultato: stessa città riconosciuta dall'alto, ma con profondità morbida
in stile Mini Motorways invece del flat 8-bit.

---

*Sheet generati programmaticamente (composizione a mano concessa dal brief) con script
Python/PIL: `gen_flat_moderno.py` (temp di sessione). Verifiche: PNG RGBA validi, alpha
negli angoli, LED per stato campionati (hue 140/45/358°), anteprime a 32/24/16/8 px
controllate visivamente.*

## Stato integrazione (25/12/2026)

Atlanti mappa flat-moderno prodotti (PNG RGBA, griglie esatte per l'integrazione Godot;
tiles_moderno opaco RGB/RGBA):

| File | Dimensioni | Griglia | Contenuto |
|---|---|---|---|
| `assets/mappa/tiles_moderno.png` | 64×16 | 1×4, celle 16×16 | frame 0 erba, 1 asfalto (gradiente nord chiaro→sud scuro), 2 marciapiede (giunti `#A9A496`), 3 acqua (banda `#2E6386` + shine); lati opposti combacianti, tileable |
| `assets/ui/edifici_citta_moderno.png` | 288×288 | 4×4, celle 72×72 | frame 0-14 stesso ordine di `edifici_citta.svg` (station, office, park, school, hospital, gym, supermarket, stadium, university, factory, mall, bus_terminal, hq_centro, hq_quartiere, hq_periferia); frame 15 trasparente |
| `assets/ui/edifici_quartiere_moderno.png` | 288×216 | 4×3, celle 72×72 | frame 0-11 stesso ordine di `edifici_quartiere.svg` (market, clinic, library, museum, sports_center, bakery, cinema, workshop, swimming_pool, post_office, hotel, coworking) |
| `assets/mappa/tessuto_quartieri_moderno.png` | 144×144 | 3×3, celle 48×48 | frame 0-2 case residenziali (falde, camino, ingresso/giardino), 3-5 commerciali (vetrine/tende), 6-8 capannoni (nervature, baie); stesso ordine di `tessuto_quartieri.svg` |

Regole applicate a tutti gli asset: luce da NW con ombra morbida SE `#0A0E16` (~27%,
blur), facciata sud 12-18% più scura, 2-3 toni per superficie, angoli arrotondati 10-14%,
nessun outline nero/testo/emoji; margine trasparente ≥2 px per cella (≥1-2 px sul tessuto),
verificato via script PIL (dimensioni esatte, bounding box alpha per cella, campionamento
palette). Tools: PhotoCraft (tiles), VectorCraft (atlanti edifici/tessuto), export raster
scale 1:1 con artboard trasparente.

Gli atlas SVG 8-bit `assets/ui/edifici_citta.svg`, `assets/ui/edifici_quartiere.svg` e
`assets/mappa/tessuto_quartieri.svg` restano nel repo come **legacy non più usato dalla
mappa** (sostituiti dagli PNG sopra).

## Dettagli città (issue #46)

- Arredo sui marciapiedi, senza ingombrare strisce o corsie. Segnaletica a glifi,
  opaca di giorno; al buio il nucleo caldo dei lampioni resta piccolo, con alone
  progressivo. Il rosso e il verde dei semafori non modificano la simulazione.
- Tetti con un accento tecnico, chiome tonde/affusolate/a lobi e superfici d'acqua
  a due toni. Parcheggi della sede con accento del lotto e uno stallo per furgone.
- HUD: moneta, calendario e reputazione in celle da 18 px, accanto alle label (non
  al posto delle label). Nel menu, marchio distributore/moneta a 32 px e traccia
  urbana desaturata dietro la card. Gli SVG restano sorgenti vettoriali editabili.

## Design system e atmosfera (issue #51)

- **Superfici:** `src/VendingTheme.gd` governa i controlli nativi e i
  componenti costruiti in `Main.gd`: inchiostro/ombra `#0A0E16`, card
  `#151E2B`, superficie rialzata `#202E40` e bordo `#45586C`. Usare
  raggio 9 per i controlli, 12–18 per contenitori, interspazi 4–8 px.
  Non usare trasparenze sotto testo denso; l'ombra separa, non sostituisce
  il bordo. In evidenza, usare il giallo `MapData.COL["highlight"]` con
  testo scuro; focus ciano `#9AE2EE`, distinto dallo stato selezionato.
- **Testo:** Manrope variabile (SIL OFL, `assets/fonts/OFL.txt`), titoli e
  metriche in peso 700. Titolo scheda 16 px, corpo 13, dettagli 12,
  CTA 15 e secondarie 14. Testo primario `#EDF4FB`, secondario `#AEBCCA`,
  stati verde `#96DC8C`, corallo `#FFA398`, ambra `#FFD778`; associare
  sempre uno stato importante a una parola o a un simbolo riconoscibile.
- **HUD:** prima i valori (cassa e previsione, giorno, reputazione), poi
  le azioni; desktop una fascia, portrait due righe. Target touch 44 px
  in portrait. La barra di avanzamento vive nella card dell'orologio.
  Dati evidenzia la modalità attiva ed esplicita il significato dei colori.
  Schede con header tonale e tasto di chiusura sempre raggiungibile.
- **Dati:** grafico settimanale divergente, asse zero fisso e griglia
  simmetrica; importi con segno anche quando il colore non si distingue.
  Usare ellissi solo su righe con spazio vincolato, con il testo
  completo nel tooltip/nome accessibile quando necessario.
- **Città:** ombra SE su corti e corpi, facciata sud più scura; palette
  di quartieri/sedi e geometria dei lotti invariate. L'alba scalda il terreno,
  il crepuscolo vira al blu e il blackout spegne luci civiche e finestre
  ma non fari dei veicoli. Sotto zoom 0,72 ridurre riflessi, pioggia,
  ombre dei passanti e animazioni minute; non nascondere LED, avvisi o
  indicatori di concessione. Dettagli fissi su `_static`, posizioni
  decorative precalcolate per seme e luci/meteo su `_fx`.
- **Brand e movimento:** SVG modificabili (marchio 64×64, veduta urbana
  960×720, glifi 72×18); vignetta statica applicata dal menu.
  Le brevi dissolvenze non spostano i bersagli; niente loop sul menu.
  `VT_REDUCE_MOTION=1` disattiva le transizioni cosmetiche dell'interfaccia.

## Sedi per livello (issue #56)

- `assets/ui/sedi_livelli.svg` è il sorgente editabile; il PNG RGBA omonimo è
  l'atlante Godot 432×72: sei celle da 72×72, livelli 1→6 da sinistra a
  destra (frame 0→5). Il garage lascia più spazio libero; anche il campus
  conserva almeno 4 px trasparenti intorno alla sagoma e all'ombra.
- Vista zenitale, spigoli arrotondati, tetti chiari a 2–3 toni, facciate
  sud più scure e ombra morbida verso SE (`#0A0E16`, ~26%). Cemento
  neutro, vetrate azzurre, solare blu scuro e verde tenue: l'accento della
  sede resta a recinzione, cartello e label disegnati da CityMap.
- A 40–65 px il livello si legge dall'ingombro, dal numero di baie (1→6)
  e dalla sagoma degli uffici, fino al campus vetrato con parcheggio. I
  dettagli sul tetto sono secondari; niente contorni neri, testo o emoji.
