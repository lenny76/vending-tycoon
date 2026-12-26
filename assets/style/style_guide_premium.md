# Style guide — Grafica premium (fase v0.22 «Impatto immediato», issue #61)

Questa guida estende `assets/style/style_guide_flat_moderno.md` (che resta la base per
palette, luce e regole della mappa) con i token, le ricette e le specifiche del **primo
pacchetto di asset premium** in `assets/grafica_premium/`. Vale per tutti i nuovi asset
"flat premium": vista top-down dritta, luce da NW, ombre morbide blu-notte `#0A0E16`,
3–4 toni per volume, nessun outline nero, nessun rumore, nessun testo/emoji negli sprite.

---

## 1. Token colore premium

### Base (invariati dalla guida flat moderno)
| Ruolo | HEX |
|---|---|
| Inchiostro / ombra | `#0A0E16` (mai nero puro) |
| Sfondo UI | `#161A22` · card `#151E2B` · rialzato `#202E40` · bordo `#45586C` |
| Testo | `#EDF4FB` / `#F0F0EB` · secondario `#AEBCCA` · focus `#9AE2EE` |
| Accento | `#FADD60` (giallo) · triglia `#E4C560` |
| Erba | `#85A76E` → `#6F9159` · asfalto `#565B66` → `#474C56` · marciapiede `#C9C4B6` → `#BAB5A7` · cordolo `#A9A496` |
| Acqua | `#3E7CA0` → `#2E6386` · riflesso `#7FB7CF` |
| Distributore | corpo `#DE4E48` → `#C93B39`, facciata sud `#A83131`, luce bordo `#E86A5C`, vetro `#42556A` → `#1E2732`, trim `#EDEFF2` |
| LED stato | attivo `#3ECF6E` · scorte basse `#F2C94C` · guasto `#E5484D` |

### Estensioni premium (nuove, solo per gli asset di questo pacchetto)
| Ruolo | HEX | Uso |
|---|---|---|
| Oro moneta (luce → base → ombra) | `#FFEEA6` · `#F0CE62` · `#D6AE46` | moneta brand, marquee cinema, accenti |
| Oro ombra spessore | `#9C6E28` / `#8F6330` | bordo in rilievo della moneta |
| Rosso canopy (luce) | `#F06E60` → `#E4564D` | tettoia del distributore |
| Vetro chiaro (riflesso) | `#FFFFFF` alpha 7–16% | bande e bordi del vetro |
| Display | fondo `#0F1722` · testo `#9AE2EE` · errore `#E5484D` | display e stato guasto |
| Metallica | `#FFFFFF` → `#EDEFF2` → `#C5CCD6` | fessura moneta, maniglie, paraurti |
| Blu notte UI scuro | `#0C111A` → `#131C2A` → `#0A0E16` | sfondo splash/board |
| Superfici scure premium | `#151E2B` → `#0F1620`, bordo `#2B3B51` / `#465A73` | card e pannelli di board/splash |

### Identità prodotto (usata in distributore, prodotti premium, mappa)
| Prodotto | Luce | Base | Dettaglio | Note |
|---|---|---|---|---|
| Acqua (`water`) | `#A6DDF5` | `#3E9BD1` | etichetta `#F0F0EB`, tappo `#EDEFF2` | blu pulito |
| Caffè (`coffee`) | `#FAF6F0` | manica `#B67B4E` | coperchio `#5B3B2A`, chicco `#6B4A2F` | crema + marrone |
| Snack (`snack`) | `#FDE27A` | `#F2C94C` | emblema `#C98A2E`, fascia `#D0824E` | giallo ambra |
| Panino (`sandwich`) | `#F3CE8E` | `#D9A45C` | lattuga `#85A76E`, pomodoro `#DE4E48`, formaggio `#F7D46B` | cuneo a strati |
| Energy (`energy`) | `#B49BFF` | `#6C4FD8` | fulmine `#C8F56A`, bordi `#C9D0DC` | viola elettrico |

> `soda` (presente in `GameData.PRODUCTS` e in `Main.gd`) non è incluso in questo primo
> pacchetto: l'atlante `prodotti_premium.png` copre i 5 prodotti dell'incarico.

### Famiglie urbane (edifici premium)
| # | Famiglia | Base | Luce `+24%` | Sud `−20%` | Esempi |
|---|---|---|---|---|---|
| 0 | Pubblico & trasporti | `#6D92C0` | `#88ABD6` | `#587AA8` | Stazione, Autostazione, Metro |
| 1 | Uffici & cultura | `#B49767` | `#C9AE81` | `#8C7249` | Ufficio, Museo, Biblioteca |
| 2 | Sanità | `#8FC4E2` | `#A9D7EF` | `#6E9DBD` | Ospedale, Clinica, Farmacia |
| 3 | Sport & parchi | `#55A863` | `#6CC17C` | `#3F8E4E` | Palazzetto, Stadio, Parco |
| 4 | Scuola & commercio | `#D0824E` | `#E59B67` | `#A5603A` | Scuola, Mercato, Panificio |
| 5 | Tempo libero | `#A87CC4` | `#C29ADB` | `#8560A2` | Cinema, Palestra, Teatro |

---

## 2. Luce, ombre e profondità (ricette applicate)

- **Luce da NW**, ombra **SE** in `#0A0E16`. Nessuna ombra nera pura, nessun bordo nero.
- **Facciata sud**: banda inferiore pari a ~14–18% dell'altezza, 12–20% più scura del corpo
  (distributore: corpo 670 px → banda sud da y 600 a 670 + plinto; edifici 72 px: banda 5–8 px).
- **Riflesso bordo nord**: linea bianca/warm alpha 28–65%, 1,4–6 px a seconda della scala.
- **Riflessi vetro**: 1 banda larga inclinata alpha 7–9% + 1 banda stretta alpha 6–7% + gradiente
  superiore `#FFFFFF` 16% → 0% su 70 px + bordo sinistro alpha 14–16%. Mai più di 3 strati.
- **Moneta oro** (firma del brand): spessore sotto `#9C6E28`/`#8F6330` offset (+0, +6 px a 56 px
  di raggio), faccia con gradiente `#FFEEA6 → #F0CE62 → #D6AE46`, anello interno, fessura
  `#A87A2E`, arco di luce bianca alpha 65%, scintilla a 4 punte.

| Asset | Ombra portata (dx, dy / blur σ / alpha) | Note |
|---|---|---|
| Distributore premium 512×768 | (+22, +24) / 14 / 34% | alone caldo `#DE4E48` 7% dietro il corpo; bordo canvas ≤ 5/255 |
| Icona app 512 | (+18, +24) / 18 / 50% | ombra moneta (+4, +8) / 8 / 45% |
| Prodotti 128×128 | contatto a piè + ellisse (+8, +5) / 4,2 / 36% | 4 px trasparenti minimi in basso |
| Edifici 72×72 | (+1,7…+2,1, +2,9…+3,0) / 2,1 / 34% | resta nella cella (alpha bordo ≤ 5/255) |
| Alberi 32×32 | (+20%, +24% del raggio) / 1,7 / 34% | alpha bordo 0 |
| Distributore mappa 32 px | (+2, +2,2) / 1,9 / 36% | cella 32×32 |
| Passanti 32×32 | (+2,4, +3,2) / 1,5 / 34% | 3 ellissi sfumate senza filtro (AniCraft) |
| Auto/bici 48×80 | (+2,6, +4,0) / 3,4 / 36% | fari accesi con glow |
| Furgoni 48×80 | (+2,6, +4,6) / 3,4 / 36% | celle traslate di −3 px per margine |

- **Splash/board**: bagliori radiali (rosso `#DE4E48` 30%, acqua `#3E7CA0` 34%, oro `#FADD60`
  16%), vergine/vignetta radiale `#0A0E16` fino a 62% ai bordi, luce superiore bianca 10%.

---

## 3. Tipografia (solo splash e board, mai negli sprite)

- Font: **Manrope** variabile (`assets/fonts/Manrope.ttf`), convertito in tracciati nei sorgenti
  vettoriali (nessuna dipendenza da font installati a runtime).
- Pesi: 800 (titoli/wordmark), 700 (etichette, tagline, chip), 600 (note, sottotitoli).
- Splash: wordmark "VENDING" (gradiente `#FFFFFF → #F4F7FB → #C9D6E4`) + "TYCOON"
  (gradiente `#FFF3B8 → #FADD60 → #DDB445`), size 219 px, tracking 6 px; eyebrow `#9AE2EE`
  25 px tracking 6,2; tagline 38 px `#E9EFF6`; chip 23 px. Contrasto misurato sul fondo reale:
  **14,4:1** (VENDING) e **11,4:1** (TYCOON).
- Board: titolo 34 px, intestazioni 16–17,5 px, etichette 10,3–12,2 px (solo a schermo intero
  1280×960), testi su chip scuri `#0B111B` 86%.

---

## 4. Specifiche asset (griglie, ordine celle, uso)

| File (in `assets/grafica_premium/`) | Dimensioni | Griglia / cella | Ordine e uso |
|---|---|---|---|
| `splash_vending.png` | 1920×1080 RGB | — | splash/boot: eroe distributore, moneta, skyline + pattern città top-down, wordmark |
| `splash_vending_1280.png` | 1280×720 RGB | — | variante export diretto 1280×720 |
| `icona_app_512.png` | 512×512 RGBA | — | icona app (piastra arrotondata r 112, trasparente fuori) |
| `icona_app_192.png` | 192×192 RGBA | — | icona PWA (stessa sorgente, export 0,375×) |
| `distributore_premium.png` | 512×768 RGBA | — | illustrazione per pannello macchina (fronte funzionale, prodotti, display, LED) |
| `prodotti_premium.png` | 640×128 RGBA | 5×1, celle 128×128 | **water, coffee, snack, sandwich, energy** (ordine incarico; vedi §6 per la mappa verso `PRODUCT_ICON_ORDER`) |
| `mappa_premium_board.png` | 1280×960 RGB | — | concept board: scena top-down 1,985×, 6 famiglie, verifica scala 1:1 e ×3 |
| `edifici_premium_famiglie.png` | 432×72 RGBA | 6×1, celle 72×72 | famiglie 0→5: pubblico, uffici, sanità, sport, scuola, tempo libero |
| `alberi_premium.png` | 128×32 RGBA | 4×1, celle 32×32 | 0 tondo, 1 a lobi, 2 conifera, 3 fiorito |
| `distributore_premium_mappa.png` | 96×32 RGBA | 3×1, celle 32×32 | 0 attivo (LED `#3ECF6E`), 1 scorte basse (LED `#F2C94C`), 2 guasto (LED `#E5484D` + display errore + sportello aperto) |
| `cittadini_premium.png` | 128×128 RGBA | 4×4, celle 32×32 | **righe** = archetipi 0 studente, 1 impiegato, 2 casalinga, 3 operaio; **colonne** = frame camminata 0→3 |
| `veicoli_premium.png` | 288×80 RGBA | 6×1, celle 48×80 | 0 auto rossa, 1 auto blu, 2 auto bianca, 3 bici, 4 furgone città, 5 furgone consegna Vending Tycoon. Tutti rivolti a **nord**, fari accesi; ruotare in engine |

### Sorgenti modificabili (`assets/grafica_premium/sorgenti/`)
- **VectorCraft** (`.vectorcraft`, vettoriale nativo editabile): `splash_vending`, `icona_app`,
  `distributore_premium`, `prodotti_premium`, `mappa_premium_board`,
  `edifici_premium_famiglie`, `alberi_premium`, `distributore_premium_mappa`, `veicoli_premium`.
- **PhotoCraft** (`.pcraft`, rifinitura raster con livelli): `splash_vending` (luce radiale
  Screen 10% + vignetta inferiore Multiply 30%), `icona_app` (luce 13% + base Multiply 16%),
  `distributore_premium` (luce calda 14% + base Multiply 20%), `prodotti_premium` (luce 9%).
  I livelli gradient sono mascherati sulla trasparenza dello sprite (nessun alone fuori sagoma).
- **AniCraft** (`.anicraft`): `cittadini_premium.anicraft`, stage 128×128, 4 layer
  (`studente`, `impiegato`, `casalinga`, `operaio`), un keyframe per layer con la striscia
  128×32 dei 4 frame; export PNG trasparente del frame 0.
- **SVG** di partenza di ogni sorgente (rigenerabili): splash, icona, distributore, prodotti,
  board, atlanti mappa, `cittadini_strip_*.svg`, `cittadini_premium_foglio.svg` (foglio 4×4
  di riferimento), `veicoli_premium.svg`.

---

## 5. Anatomia degli asset principali

### Distributore premium (512×768 e varianti)
- Canvas 512×768 trasparente; corpo 368×670 traslato a (68, 20), raggio 62 (17% del lato),
  plinto 50 px sotto. Tettoia 0–114 (gradiente `#F06E60 → #E4564D`), piastra insegna bianca
  con chevron "V" rosso + 2 monete oro (nessun testo).
- Vetrina: bezel `#9E2F30 → #7D2324` (8 px), vetro `#42556A → #1E2732`, 4 ripiani
  (`#A9BCCB` 90%) con 5 prodotti per ripiano: riga 1 acqua/energy alternati, riga 2 caffè,
  riga 3 snack, riga 4 panini. Riflessi vetro a 3 strati.
- Colonna comandi 58×404 (`#2C3B4E → #19212D`): LED attivo (glow blur 8), display `#0F1722`
  con barre `#9AE2EE`, tastiera 3×4 (tasto conferma `#FADD60`), fessura moneta metallica,
  lettore card con chip oro, tasto resto oro, feritoie.
- Fascia sud (da y 600): sportello di ritiro `#873032 → #5F1D1F` con bocca `#3A0F12`,
  maniglia metallica, targhetta brand con moneta oro.

### Icona app (512 e 192)
- Piastra 484×484 r 112 (`#27374D → #18222F → #0F1620`), arco stradale tonale con triglia
  tratteggiata, 2 scintille. Distributore 240×390 r 42 centrato a sinistra (3 ripiani:
  acqua, caffè, energy; LED verde; sportello), moneta oro r 62 in basso a destra.
- Verifica a 48 px (downscale Lanczos del 192): piastra, sagoma rossa, vetro a 3 fasce di
  colore, LED verde e moneta oro restano leggibili; alpha 0 agli angoli.

### Splash (1920×1080)
- Sfondo `#0B1019 → #131C2A → #0A0E16` + 3 bagliori radiali; 54 particelle e 5 scintille.
- Pattern città top-down nella fascia bassa (y 560–1080): blocchi tinti delle 6 famiglie con
  lucine, strada orizzontale e 3 verticali, triglia `#E4C560`, 2 attraversamenti, parco con
  alberi, fiume `#2E6386/#3E7CA0` con riflessi; velo sfumato `#0C111A` per arretrare la città.
- Skyline premium (19 torri, base y 1016, altezze 210–430, più alte dietro l'eroe, più basse
  sotto il wordmark), finestre accese oro/ciano/bianco, foschia di base.
- Eroe: distributore premium in scala 0,86 a (200, 302), anelli decorativi, 4 prodotti
  fluttuanti (acqua, caffè, energy, snack), moneta oro r 56 con alone.
- Wordmark a x = 778: eyebrow `#9AE2EE`, "VENDING" avorio, "TYCOON" oro, regola oro+ciano,
  tagline "IL TUO IMPERO IN CITTÀ", chip "48 SEDI" e "6 FAMIGLIE URBANE". Vignetta + luce alto.

### Concept board (1280×960)
- Header; pannello scena 816×656 con cornice arrotondata r 26 (bordo `#465A73`): scena mondo
  400×320 px (25×20 tile) mostrata a 1,985× (offset 50,5 / 111,5).
  - Mondi: erba `#8BAE74 → #6C8E57` con 6 macchie tonali; strada orizzontale y 140–172 e
    verticale x 176–208; marciapiedi 8 px con giunti; triglia; 4 zebre; 3 frecce; 6 lotti
    (76–78 × 106–112, r 9, calcestruzzo tinto famiglia + accento); parco SE1 con laghetto,
    sentiero, panchine, fiori; lotto sede SE2 con bordo ambra `#D89E54`, stalli e furgone.
  - Edifici 72×72 nelle 6 famiglie, 17 alberi, 11 lampioni, 2 distributori 32 px (scorte basse
    e attivo) sulla piazzola `#BCC1C9`, 21 passanti 8–16 px.
- Colonna destra: 6 card famiglia 180×194 (edificio 1,3×, nome, esempi, 3 toni, HEX).
- Striscia inferiore 1200×168: a scala reale 1:1 (3 edifici 72, 3 distributori 32, passanti
  16/12/8, albero 32, tile 16) e dettagli ×3 (distributore 96, passanti 48/24, albero 96) +
  4 note tonali.

### Edifici di famiglia (72×72, top-down, senza testo)
| # | Sagoma | Tetto / segni distintivi |
|---|---|---|
| 0 | sala 62×34 r 6 + pensilina sud | botte vetrata `#D3E4F6 → #A3C1E4` con nervature, orologio bianco, 2 lucernari, pensilina a strisce |
| 1 | base a L 58×36 + torre arretrata 35×27 | torre chiara `#E0C99E → #C2A678`, 2 pannelli solari `#2E3947` con riflesso blu, giardino pensile, atrio vetrato |
| 2 | base 60×32 + ala centrale 22×38 | eliporto bianco con croce `#DE4E48`, atrio vetrato `#E6F7FE`, unità tecniche |
| 3 | palazzetto ovale 58×43 r 14 | anello sabbia `#EADDBF → #CDBB96`, prato `#8FD698 → #6FBF7E` con linee bianche, ingresso sud |
| 4 | corte a C + cortile 30×30 | coppi terracotta (`+luce`), lucernaio oro, torretta campanaria, cortile verde con sentiero e albero |
| 5 | corpo 60×40 r 8 + volta 50×26 r 13 | volta viola chiara con nervature, stella-lucernaio, marquee oro `#FFE98C → #EDC64E` a lampadine, proiettore |

---

## 6. Note per l'integrazione (CityMap / Main.gd — a cura del coordinatore)

Nessuno script, scena o asset esistente è stato modificato in questo incarico.

- **Icona app**: `icona_app_512.png` (e `icona_app_192.png` per PWA) come `config/icon` /
  manifest; fuori dalla sagoma è trasparente (piastra r 112 su 512).
- **Splash**: `splash_vending.png` (1920×1080) o `splash_vending_1280.png` come schermata di
  avvio (`ColorRect`/`TextureRect` in `Main.gd` o boot splash). Nessun testo da rifare: il
  wordmark è già vettoriale nell'immagine.
- **Pannello macchina**: `distributore_premium.png` (512×768 RGBA) al posto/accanto al
  distributore disegnato; LED e display sono parte dell'illustrazione (stato attivo).
- **Prodotti premium** (`PRODUCT_ICON_SIZE` 128×128): l'atlante segue l'ordine dell'incarico
  `["water", "coffee", "snack", "sandwich", "energy"]` (indici 0→4), mentre
  `GameData.PRODUCTS` / `Main.PRODUCT_ICON_ORDER` sono `["water", "soda", "coffee", "snack",
  "energy", "sandwich"]` (6 voci, 16 px). Mappa consigliata:
  `water→0, coffee→1, snack→2, sandwich→3, energy→4`; `soda` resta sull'atlante attuale
  (o su un'icona dedicata futura). Per un menu a 6 voci occorre un atlante 6×128.
- **Edifici mappa** (`edifici_premium_famiglie.png`, 6×72×72, stesso formato degli atlas
  `edifici_*_moderno.png`): indici 0→5 = pubblico/trasporti (`station`, `bus_terminal`,
  `metro`), uffici/cultura (`office`, `museum`, `library`, `coworking`, `research`),
  sanità (`hospital`, `clinic`, `pharmacy`), sport/parchi (`park`, `stadium`,
  `sports_center`, `swimming_pool`), scuola/commercio (`school`, `market`, `supermarket`,
  `bakery`, `mall`), tempo libero (`gym`, `cinema`, `theater`, `nightclub`). La mappatura
  puntuale sui 48 id di `GameData` resta al coordinatore; i 24 colori quartiere della guida
  flat moderno restano validi per lotti/insegne.
- **Distributore mappa** (`distributore_premium_mappa.png`, 96×32, celle 32×32): stessa
  semantica di `distributore_moderno.png` (frame 0 attivo, 1 scorte basse, 2 guasto), stessa
  `MACHINE_FRAME_SIZE = Vector2(32, 32)`. Pensato per `TextureFilter` lineare (vettoriale,
  non pixel art).
- **Passanti** (`cittadini_premium.png`, 128×128, celle 32×32): cella = `(col_frame*32,
  riga_archetipo*32)`; i 4 frame sono un ciclo di camminata a 4 passi (bob −0,9 px su 1 e 3).
  Se usati a 16 px in mappa, dimezzare (o `scale` 0.5) e ruotare in base alla direzione; a
  8 px resta la sagoma con accento colore (come `CITIZEN_FRAME_SIZE`).
- **Alberi** (`alberi_premium.png`, 128×32): 4 varianti 32×32, sostituibili 1:1 agli alberi
  disegnati in codice; a 16–24 px ridurre.
- **Veicoli** (`veicoli_premium.png`, 288×80, celle 48×80): nord = alto; auto 0–2, bici 3
  (con ciclista), furgone città 4, furgone consegna VT 5 (livrea rossa, moneta oro, LED verdi,
  fari accesi). Per il traffico orizzontale ruotare ±90°; i fari sono già accesi (nessun
  cambio per alba/crepuscolo/blackout, coerente con la nota #51 sui fari dei veicoli).
- **Nessun `.import`** è stato generato: Godot li creerà al primo avvio/import; per gli atlas
  basta `AtlasTexture` con regione = cella (nessun filtro nearest: usare lineare).

---

## 7. Verifiche eseguite

- Tutti i PNG riaperti con PIL: dimensioni, modo, alpha, peso; nessun file vuoto o corrotto.
- Alpha bordo cella per ogni atlante (edifici, alberi, distributore mappa, cittadini,
  veicoli, prodotti): nessun attraversamento di cella (alpha ai confini ≤ 5/255, 0 per
  alberi e cittadini).
- Campionamenti pixel: LED `#3ECF6E`/`#4CD278` sul distributore (pannello e mappa), corpo
  `#D8534D`/`#D64743`, fascia sud `#AA3232` (−14% dopo la passata PhotoCraft), vetro,
  moneta oro `#EED57C`, icona a 48 px, contrasto wordmark 14,4:1 / 11,4:1 sullo sfondo reale,
  board: colori delle 6 card e dei 6 edifici, macchina 32 px e LED nella scena, cornice e
  chip scuri leggibili.
- Foto di controllo: le passate PhotoCraft non alterano l'alpha fuori sagoma (differenza RGB
  nulla dove alpha base = 0; alpha bordo canvas ≤ 5/255 in `distributore_premium.png`).
- Cittadini: bbox per cella dentro (2…29, 1…28); 4 frame diversi per ogni archetipo
  (differenza pixel > 54 000 per transizione); export AniCraft identico al foglio VectorCraft.

## 8. Strumenti e rigenerazione

- **VectorCraft** (MCP): apertura degli SVG di arte, `document.inspect`, export PNG
  (`document.export` scala 1 e 0,375 per l'icona 192, 0,6667 per lo splash 1280) e salvataggio
  dei `.vectorcraft`.
- **PhotoCraft** (MCP): rifinitura raster con `gradient.fill.create` (Screen/Multiply) e
  `select.loadSelection` da trasparenza per mascherare i livelli; salvataggio `.pcraft` ed
  export PNG finale.
- **AniCraft** (MCP): costruzione del foglio cittadini (4 layer, import SVG, export PNG
  trasparente, salvataggio `.anicraft`).
- **Python/PIL + fontTools** (script di sessione, non nel repo): composizione parametrica
  degli SVG (tracciati Manrope inclusi) e verifiche pixel.
- Per rigenerare: rieseguire gli script di generazione → riaprire gli SVG in VectorCraft →
  esportare PNG e `.vectorcraft` → applicare la passata PhotoCraft → per i cittadini
  ricostruire il documento AniCraft. Gli SVG in `sorgenti/` sono la verità geometrica; i
  `.vectorcraft`/`.pcraft`/`.anicraft` sono i sorgenti nativi modificabili nelle app.
