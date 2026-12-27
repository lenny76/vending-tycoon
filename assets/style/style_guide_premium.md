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
  tagline "IL TUO IMPERO IN CITTÀ" (nessuna chip numerica: le vecchie «48 SEDI» / «6 FAMIGLIE URBANE» sono state rimosse perché dati del mondo v2). Vignetta + luce alto.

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

---

## 9. Secondo pacchetto premium — atlanti pronti per l'integrazione v0.22 (issue #61)

File **nuovi** in `assets/grafica_premium/` che affiancano gli atlas moderni con **stessa
griglia, stessi indici, stesso ingombro/centro** (scarto bbox ≤ 1–2 px, verifica PIL):
si integrano cambiando solo il percorso della risorsa, senza toccare la logica di
`_draw_building_frame` (72×72) né lo zoom.

### 9.1 File → griglia → ordine indici → costanti

| File (in `assets/grafica_premium/`) | Dimensioni | Griglia / cella | Ordine indici | Sostituisce (stesso contratto) |
|---|---|---|---|---|
| `edifici_citta_premium.png` | 288×288 RGBA | 4×4, celle 72×72 (riga per riga) | **0** station, **1** office, **2** park, **3** school, **4** hospital, **5** gym, **6** supermarket, **7** stadium, **8** university, **9** factory, **10** mall, **11** bus_terminal, **12** hq_centro, **13** hq_quartiere, **14** hq_periferia, **15** cella vuota (alpha 0) | `assets/ui/edifici_citta_moderno.png` → `BUILDING_ATLAS` (stessi indici di `BUILDING_FRAMES` / `SOUTH_BUILDING_FRAMES`) |
| `edifici_quartiere_premium.png` | 288×216 RGBA | 4×3, celle 72×72 | **0** market, **1** clinic, **2** library, **3** museum, **4** sports_center, **5** bakery, **6** cinema, **7** workshop, **8** swimming_pool, **9** post_office, **10** hotel, **11** coworking | `assets/ui/edifici_quartiere_moderno.png` → `NEIGHBORHOOD_ATLAS` (stessi indici di `SOUTH_BUILDING_FRAMES` / `NEIGHBORHOOD_FRAMES`) |
| `sedi_livelli_premium.png` | 432×72 RGBA | 6×1, celle 72×72 | **0→5** = livelli sede 1→6 (garage → campus logistico) | `assets/ui/sedi_livelli.png` → `HQ_ATLAS` (6×72×72, celle in orizzontale) |
| `prodotti_premium_6.png` | 768×128 RGBA | 6×1, celle 128×128 | **0** water, **1** soda, **2** coffee, **3** snack, **4** energy, **5** sandwich = ordine esatto di `GameData.PRODUCTS` e di `Main.PRODUCT_ICON_ORDER` | affianca `prodotti_premium.png` (5 celle, ordine diverso): da preferire per `PRODUCT_ICON_ORDER` a 6 voci; `PRODUCT_ICON_SIZE` va portato a `Vector2(128, 128)` (o scalato a 16 nel selettore) |
| `icona_app_1024.png` | 1024×1024 RGBA | — | — | export 2× di `sorgenti/icona_app.svg` (store/web); piastra r 224 equivalente, trasparente fuori |

Tutti gli atlas usano `BUILDING_CELL = Vector2(72, 72)`; nessun filtro nearest (vettoriale:
filtro lineare/mipmap come gli atlas moderni). Nessun `.import` è stato creato: Godot lo
genera al primo import.

### 9.2 Edifici città premium (15 frame, 72×72) — note di disegno

Piastra comune standard 54×50 (x 10–64, y 10–60, r 6) con ombra SE compatta `#0A0E16`
(alpha 46%, blur σ 1,4) che resta nell'ingombro originale; parco e lotti sede usano la
piastra grande 58×58 (8–66), stadio e centro commerciale la piastra larga 58×50 (x 8–66).
Ogni cella ha corpo gradiente (luce NW), facciata sud 7–9 px (~14–18%) più scura, luce di
bordo nord e bordo tonale; il colore di famiglia resta quello del quartiere (guida flat
moderno §6) con tetto/facciata leggibili dall'alto.

| # | Frame | Colore base | Segni distintivi premium |
|---|---|---|---|
| 0 | station | `#6D92C0` | botte vetrata con nervature e orologio, binario con rotaie a NE, pensilina a sud con lucernari + luce oro |
| 1 | office | `#B49767` | torre arretrata con 2 pannelli solari, terrazza giardino a O, atrio vetrato, unità tecnica |
| 2 | park | `#55A863` | prato a zone tonali, vialetti a croce, fontana centrale con acqua `#3E7CA0`, 10 alberi (tondo/lobi/fiorito), panchine, fiori |
| 3 | school | `#D0824E` | doppia falda con coppi, lucernaio oro, torretta campanaria, ingresso con gradini |
| 4 | hospital | `#8FC4E2` | eliporto bianco con croce `#DE4E48`, atrio vetrato, lucernario, unità tecniche |
| 5 | gym | `#A87CC4` | grande lucernaio vetrato con montanti chiari, faretti, ingresso con targa oro |
| 6 | supermarket | `#E8BC55` | 3 lucernari sul tetto, tenda a righe arancio/bianco (insegna), ingresso |
| 7 | stadium | `#5FC492` | anello sabbia `#EADDBF`, prato con linee bianche, aree e porte, ingresso con luci |
| 8 | university | `#6A6AC0` | aula magna con cupola raggiata e lanterna oro, porticato con 7 colonne, prato con alberi |
| 9 | factory | `#9BA0AA` | 3 tetti a shed con vetro a nord, fumaiolo con boccaporto, 3 portoni con strisce di sicurezza |
| 10 | mall | `#58BCC8` | atrio vetrato centrale a spina con montanti, due ali tonali, marquee oro all'ingresso |
| 11 | bus_terminal | `#D97E62` | corsia asfalto a E con autobus (fari accesi), seconda corsia con pensiline, sala d'attesa vetrata |
| 12 | hq_centro | `#A7ADB6` + ambra `#D89E54` | cornice ambra, magazzino 3 baie con pensilina ambra, blocco uffici vetrato, 2 furgoni |
| 13 | hq_quartiere | `#A7ADB6` + blu `#6E93C8` | cornice blu, deposito 4 baie + pannelli solari, ufficio a NE, blocco tecnico, 2 furgoni |
| 14 | hq_periferia | `#A7ADB6` + verde `#8FAE6E` | cornice verde, capannone 4 baie con tetto verde (sedum), serbatoio, ufficio, piazzale con 2 furgoni e alberi |

### 9.3 Edifici quartiere premium (12 frame, 72×72) — note di disegno

Piastra standard 54×50 identica alla città (stesso ingombro/centro).

| # | Frame | Colore base | Segni distintivi premium |
|---|---|---|---|
| 0 | market | `#E09A5E` | doppia tenda a righe, 4 cassette di frutta/verdura colorate, ingresso coperto con targa oro |
| 1 | clinic | `#BFDDEA` | corpo bianco con croce `#D4606A`, atrio vetrato, lucernario, unità tecniche |
| 2 | library | `#7E6FBE` | sala di lettura con 3 lucernari a cupola oro, lucernario lineare, portico con colonne |
| 3 | museum | `#C9AE6E` | tamburo con cupola raggiata e lanterna oro, porticato con 7 colonne, scalinata |
| 4 | sports_center | `#55A863` + campo `#62B4E4` | campo coperto azzurro con linee bianche, cerchio centrale oro, ingresso con targa oro |
| 5 | bakery | `#EFD09A` | tenda a righe calde, 3 pagnotte sul tetto con tagli, ingresso oro, comignolo |
| 6 | cinema | `#9262B8` | volta curva con stella-lucernaio, marquee oro a lampadine, ingresso viola scuro |
| 7 | workshop | `#78828F` | tetto ondulato, ingranaggio, portone a saracinesca con striscia di sicurezza, fusti |
| 8 | swimming_pool | `#3E7CA0` + acqua `#56B6D8` | vasca con 3 corsie, galleggianti, riflessi, lettini, trampolino, ingresso |
| 9 | post_office | `#D4606A` | busta bianca sul tetto con sigillo oro, fessura per la posta con bordo oro, cassetta gialla |
| 10 | hotel | `#E09CBD` | tetto a H con file di balconi/lucernari, piscina sul tetto, pensilina con 3 stelle oro |
| 11 | coworking | `#9CC470` | padiglione vetrato con montanti, terrazza verde con deck e alberi, pannello solare, ingresso vetrato |

### 9.4 Sedi livelli premium (6 celle 72×72) — evoluzione per livello

Stessa logica di crescita dell'atlas originale (copertura alpha>24: 24% → 39% → 48% → 54%
→ 58% → 63%); accento (recinzione/cartello) lasciato a CityMap come nell'atlas attuale.
Tetti `#EAEDF2 → #C9CED7`, uffici `#D6DCE5`, vetri `#4E6A86 → #22303F` / chiari
`#D6ECFA`, pannelli solari `#3B4C62 → #232F3F`, piazzale `#D9DDE4 → #BFC6D0`, prato
`#8FC088 → #67A06C`; furgoni con strisce di colore (ambra, blu, rosso, verde).

| Livello | Cella | Composizione |
|---|---|---|
| 1 | 0 | rimessa 37×32 (17–54, 19–52): tetto chiaro, ufficio a NE, 1 baia con saracinesca e pensilina |
| 2 | 1 | deposito: blocco uffici a NE, capannone con lucernario, corte con vetrata, 2 baie |
| 3 | 2 | capannone: ala servizi a NO, ufficio a NE con vetrata e solare, magazzino con 2 solari e 3 baie, piazzale con stalli e aiuola |
| 4 | 3 | complesso: torre a NE (vetrata + solare), corpo largo da y 18 con 3 solari e 4 baie, piazzale con 2 furgoni e locale impianti, aiuola |
| 5 | 4 | hub logistico: torre a NE (vetrata + 2 solari), magazzino con 2 solari e 5 baie, piazzale con 3 furgoni e giardino alberato |
| 6 | 5 | campus logistico: torre vetrata con fascia verde, magazzino con 2 solari, 6 baie e locale impianti, piazzale con 4 furgoni e giardino, viale alberato a SO |

### 9.5 Prodotti premium 6 celle (128×128) — ordine `GameData.PRODUCTS`

`prodotti_premium_6.png` = celle 0–5: **water, soda, coffee, snack, energy, sandwich**.
Le celle water/coffee/snack/energy/sandwich sono le stesse di `prodotti_premium.png`
(riposizionate: bbox identiche a ±1 px), con la stessa ombra di contatto e luce PhotoCraft
(uniforme, Screen 5%). La nuova cella **soda** (indice 1) è una lattina blu-turchese:
corpo `#1F93B2 → #3CCBE2 → #6FE3F0 → #2AA9C6` (gradiente orizzontale), bordi metallici
`#F4F8FB → #B9C6D2`, fascia con onda bianca `#FFFFFF → #D6F6FB`, bollicine bianche
alpha 78%, apertura sul bordo superiore, riflesso verticale alpha 38%. Bbox (41,25,97,124),
copertura 23,8% — coerente con energy (42,25,97,124, 22,9%). Alpha ai confini di cella ≤ 1
(colonne) e 12 (riga inferiore, ombra di contatto come nelle altre celle).

Mappa consigliata per `PRODUCT_ICON_ORDER = ["water", "soda", "coffee", "snack", "energy",
"sandwich"]`: indice cella = indice nell'array (0→5) con `PRODUCT_ICON_SIZE = Vector2(128, 128)`;
`prodotti_premium.png` (water, coffee, snack, sandwich, energy) resta come sorgente storico
del primo pacchetto.

### 9.6 Verifiche del secondo pacchetto

- Riapertura PIL di tutti i PNG: dimensioni esatte (288×288, 288×216, 432×72, 768×128,
  1024×1024), modo RGBA, pesi 20–186 KB, nessun file vuoto/corrotto.
- Confronto bbox/centro/copertura con gli atlas originali (soglia alpha>24):
  - città: scarto bbox massimo **1 px** su tutti i 15 frame, centro ≤ 0,8 px, copertura
    54,5% vs 54,3% (standard), 65,3% vs 64,7% (park/hq), 55,9% vs 57,4% (stadium), 57,4% vs
    58,2% (mall); cella 15 vuota come l'originale.
  - quartiere: scarto bbox massimo **1 px**, centro ≤ 0,8 px, copertura 54,5% vs 54,3%.
  - sedi: scarto bbox ≤ 1 px (liv1 −2 px in basso), centro ≤ 1,1 px, copertura entro ±2 punti.
- Alpha ai confini di cella: **0** su tutte le colonne/righe di separazione (città, quartiere,
  sedi, prodotti); nessun attraversamento tra celle adiacenti.
- Passata PhotoCraft (Screen caldo uniforme 5–6% mascherato sulla trasparenza): delta medio
  +3,5…+6 RGB sui pixel opachi, **0** differenze RGB fuori sagoma, alpha invariato (≤ 4/255
  solo sui bordi antialiasing).
- Campionamenti fascia sud (13,56) coerenti con le famiglie (es. `#617C9F` blu, `#97805B`
  sabbia, `#7AA2B8` azzurro, `#59A67F` verde menta, `#AB7149` terracotta, `#8D6CA1` viola;
  accenti sede `#D89E54`/`#6E93C8`/`#8FAE6E`).
- Leggibilità a 36 px (downscale Lanczos 72→36): copertura 55–68%, deviazione std luminanza
  interna 27–54 (dettaglio tetti mantenuto), distanza minima del colore medio tra celle
  14,5 (città) e 19,1 (quartiere): celle distinguibili anche a zoom ridotto.
- `icona_app_1024.png`: angoli alpha 0, 85,2% opachi, bbox (28,28,996,1024) come l'export 512.

### 9.7 Sorgenti e rigenerazione (secondo pacchetto, in `sorgenti/`)

- `edifici_citta_premium.{svg,vectorcraft,pcraft}`, `edifici_quartiere_premium.{svg,vectorcraft,pcraft}`,
  `sedi_livelli_premium.{svg,vectorcraft,pcraft}`, `prodotti_premium_6.{svg,vectorcraft,pcraft}`;
  `icona_app_1024.png` deriva da `sorgenti/icona_app.svg` (nessun nuovo sorgente).
- Pipeline: generazione SVG parametrica → VectorCraft (export PNG scala 1, salvataggio
  `.vectorcraft`) → PhotoCraft (selezione da trasparenza + gradiente Screen uniforme
  mascherato → `.pcraft` → export PNG finale). Nessuna modifica a `src/`, `tools/`,
  `project.godot`, `assets/ui/` o agli altri file di `assets/grafica_premium/`.

---

## 10. Terzo pacchetto premium — distributori per tipo (issue #63, v0.22)

Tre tipi di distributore riconoscibili a colpo d'occhio in mappa (32 px) e nel pannello
grande (512×768), con stati coerenti (attivo / scorte basse / guasto) e LED nella **stessa
posizione** dell'atlante esistente, così gli overlay dinamici del gioco restano allineati.

### 10.1 File → griglia → ordine → costanti

| File (in `assets/grafica_premium/`) | Dimensioni | Griglia / cella | Ordine | Uso |
|---|---|---|---|---|
| `distributori_tipi_mappa.png` | 96×96 RGBA | **3 colonne × 3 righe**, celle 32×32 | **righe (dall'alto): 0 caffè, 1 snack, 2 bibite** · **colonne: 0 attivo (LED `#3ECF6E`), 1 scorte basse (LED `#F2C94C`), 2 guasto (LED `#E5484D`)** · indice lineare `frame = riga*3 + colonna` | sostituisce `distributore_premium_mappa.png` (che resta per il tipo unico) quando il tipo è noto: `Regione = Rect2(col*32, riga*32, 32, 32)` con `MACHINE_FRAME_SIZE = Vector2(32, 32)` |
| `distributore_caffe_premium.png` | 512×768 RGBA | — | tipo caffè | pannello macchina per `coffee` |
| `distributore_snack_premium.png` | 512×768 RGBA | — | tipo snack | pannello macchina per `snack`, `sandwich` |
| `distributore_bibite_premium.png` | 512×768 RGBA | — | tipo bibite | pannello macchina per `water`, `soda`, `energy` |

Sorgenti nuovi in `sorgenti/`: `distributori_tipi_mappa.{svg,vectorcraft}`,
`distributore_caffe_premium.{svg,vectorcraft,pcraft}`,
`distributore_snack_premium.{svg,vectorcraft,pcraft}`,
`distributore_bibite_premium.{svg,vectorcraft,pcraft}`.

### 10.2 Mapping prodotto → tipo (per CityMap / Main)

| Prodotto (`GameData.PRODUCTS`) | Tipo | Riga atlante mappa | Illustrazione pannello |
|---|---|---|---|
| `coffee` | Caffè | 0 | `distributore_caffe_premium.png` |
| `snack` | Snack | 1 | `distributore_snack_premium.png` |
| `sandwich` | Snack | 1 | `distributore_snack_premium.png` |
| `water` | Bibite | 2 | `distributore_bibite_premium.png` |
| `soda` | Bibite | 2 | `distributore_bibite_premium.png` |
| `energy` | Bibite | 2 | `distributore_bibite_premium.png` |

Suggerimento d'integrazione (nessuno script è stato modificato in questo incarico):

```gdscript
const MACHINE_TYPE_BY_PRODUCT := {
    "coffee": 0, "snack": 1, "sandwich": 1, "water": 2, "soda": 2, "energy": 2,
}
# riga = MACHINE_TYPE_BY_PRODUCT.get(prodotto, 0); colonna = stato (0 attivo, 1 scorte basse, 2 guasto)
# regione atlante 32 px = Rect2(colonna * 32, riga * 32, 32, 32)
# illustrazione pannello: tipo 0 -> distributore_caffe_premium.png, 1 -> distributore_snack_premium.png, 2 -> distributore_bibite_premium.png
```

Un distributore con più prodotti (es. `coffee` + `snack`) usa il tipo del prodotto
principale/selezionato; il fallback sul tipo unico `distributore_premium_mappa.png` resta
valido (stessi LED e stessa semantica di stato).

### 10.3 Atlante mappa per tipo (32×32) — geometria e LED per overlay

Coordinate nella cella 32×32 (identiche per i tre tipi, come `distributore_premium_mappa.png`):

| Elemento | Coordinate | Note |
|---|---|---|
| **LED di stato (nucleo)** | centro **(21.5, 9.6)** → pixel (21, 10) | colore pieno: attivo `#3ECF6E`, scorte basse `#F2C94C`, guasto `#E5484D` (pixel identici all'atlante esistente, hue 140°/45°/358°); alone blur 1,1 attorno al centro |
| Display colonna | (19.6–23.4, 11.5–14.3) | barra chiara (tema del tipo) o `#E5484D` in guasto |
| Tasto resto oro | (21.5, 16.0) | caffè/snack; (21.5, 16.2) bibite |
| Moneta brand | centro **(24.6, 21.8)**, r 3.25 | oro `#E9C55E`, bordo `#8F6330` |
| Display errore (guasto) | dentro la vetrina (8–9 px larghi) | `#17202B` con 2 barre `#E5484D` |
| Sportello di servizio aperto | tacca `#141B25` + battente a destra, y ≈ 13.1–19.4 | solo colonna 2 (guasto) |

Sagome volutamente diverse (tutte con alpha 0 sui bordi di cella, bbox alpha>24):
- **caffè** (riga 0): corpo stretto x 6.5–26.1, y 4.0–26.6 (bbox 6,4–28,27; copertura ~50%),
  corpo marrone `#B47445 → #96592F → #74421F`, tettoia crema `#FBF4E8 → #E4D0B2` con trim oro
  `#E4C560`, vetrina-finestra con tazzina crema, caffè `#6B4226` e vapore.
- **snack** (riga 1): corpo largo x 1.8–27.0, y 4.2–26.8 (bbox 1,4–28,27; copertura ~61%),
  arancio `#F9AC4C → #E8852C → #C9631E`, tettoia a righe giallo/crema `#FFD663 → #F19734`,
  vetrina larga con 3 ripiani colorati (bustine gialle/arancio/rosse, merendine rosa/crema,
  panini).
- **bibite** (riga 2): corpo alto x 4.0–26.0, y 1.8–27.2 (bbox 4,1–28,27; copertura ~61%),
  azzurro/turchese `#58BAE2 → #2F89B6 → #216A92`, tettoia `#8ADAF4 → #3FA2CE` con fascia
  ghiaccio, vetrina alta con bottiglie d'acqua `#6FC4EC`, lattine soda `#4FD8EA`, energy
  `#8F76EC` e goccioline di condensa.

Stati: **0 attivo** = vetrina piena + LED verde; **1 scorte basse** = velo scuro 34% sulla
vetrina, pochi prodotti residui, LED giallo; **2 guasto** = vetrina spenta (velo 50%),
display errore con 2 barre rosse, sportello aperto a destra, LED rosso. Il corpo e la
geometria restano identici nei tre stati dello stesso tipo.

### 10.4 Illustrazioni grandi 512×768 (stessa composizione di `distributore_premium.png`)

Stessa sagoma esterna, stesso ingombro e stesso alpha del distributore esistente (canvas
512×768, corpo 368×670 r 62 traslato (68, 20), plinto, ombra SE, piastra insegna con
emblema + 2 monete oro, colonna comandi con LED verde, sportello, targhetta brand con
moneta, riflessi vetro a 3 strati, stessa passata PhotoCraft Screen radiale 14% + Multiply
inferiore 20%).

| Tipo | Corpo / tettoia | Insegna (senza testo) | Vetrina / elementi distintivi |
|---|---|---|---|
| Caffè | `#C47E4C → #9C5E33 → #784522` · tettoia `#D8925A → #9C5A30`, fascia oro con lampadine crema | tazzina con piattino, caffè e 2 volute di vapore | 3 pulsanti formato, vapore, grande tazzina con caffè e piattino, ripiano di bicchieri take-away, 5 tazzine impilate, erogatore metallico a 2 ugelli con vaschetta e gocce |
| Snack | `#FAAD4D → #E8852C → #C9631E` · tettoia `#FFC45C → #DE7C2A`, fascia oro con lampadine | bustina con crimpature e stella oro | 4 ripiani: bustine (giallo/arancio/rosso), merendine (rosa/crema), panini, bustine (arancio/rosso/giallo); vetrina ambra `#57432D → #20150D` |
| Bibite | `#57B8E0 → #2F89B6 → #20678E` · tettoia `#82D4F1 → #3893BF`, fascia ghiaccio e gocce | goccia d'acqua con bollicine | luce fredda superiore, 4 ripiani: bottiglie d'acqua, lattine soda turchese, lattine energy viola, acqua/soda alternate; gocce e scie di condensa sul vetro; vetrina blu `#3C7091 → #132C3E` |

Colori comuni: piastra insegna `#FCFBF7 → #E7E2D6`, oro `#FBE58F → #DDB94E`, metallo
`#FFFFFF → #EDEFF2 → #C5CCD6`, LED verde `#3ECF6E` (nucleo a (395, 176) nell'immagine).

### 10.5 Verifiche del terzo pacchetto

- Riapertura PIL: `distributori_tipi_mappa.png` 96×96 RGBA (8,7 KB); le 3 illustrazioni
  512×768 RGBA (116,6 / 125,9 / 127,7 KB); nessun file vuoto/corrotto.
- Atlante mappa: 9 celle 32×32, bbox alpha>24 — caffè (6,4,28,27), snack (1,4,28,27),
  bibite (4,1,28,27); alpha ai confini di cella ≤ 2/255; **pixel LED (21,10) identico
  all'atlante esistente** per tutti i 9 frame (`#3ECF6E`, `#F2C94C`, `#E5484D`; hue
  140°/45°/358°); i 3 stati differiscono in ogni riga (diff pixel attivo↔guasto 59–60 k su
  snack/bibite, 33 k su caffè); riduzione Lanczos a 24 e 16 px: copertura 50–64%, colori
  medi distinti (caffè `#826E50`, snack `#AD7C46`, bibite `#558B9E`).
- Illustrazioni grandi: bbox alpha>24 = **(68, 18, 467, 754)** identica a
  `distributore_premium.png` per caffè e snack, bibite −1 px a sinistra (alone della goccia
  sul bordo, pixel x=67 con alpha ≤ 24); alpha bordo canvas **5/255** (= base); opachi 64,8%
  (= base); differenza alpha vs base: media 0,08–0,12, max 26 solo sul perimetro di alone;
  passata PhotoCraft: 0 differenze RGB fuori sagoma; LED verde a (395,176) `#55D47E`
  (hue 139°).
- Sorgenti: gli SVG sono la verità geometrica; `.vectorcraft` e `.pcraft` sono i sorgenti
  nativi modificabili. L'atlante mappa è esportato direttamente da VectorCraft (nessuna
  passata PhotoCraft) per mantenere esatti i colori LED.

---

## 11. Splash verticale dedicato (fix mobile portrait, v0.22)

Su mobile portrait lo splash orizzontale 16:9 viene tagliato ai lati in «cover»: il nuovo
`splash_vending_portrait.png` è la variante verticale 9:16 dedicata, con lo stesso
linguaggio dello splash orizzontale (sfondo `#0B1019 → #131C2A → #0A0E16`, bagliori
radiali, skyline premium, pattern città top-down, eroe `distributore_premium` con moneta
oro e prodotti fluttuanti, wordmark Manrope in tracciati).

### 11.1 Griglia d'uso degli splash

| Orientamento schermo | File | Dimensioni | Note |
|---|---|---|---|
| Orizzontale (desktop/landscape, aspect ≥ 1) | `splash_vending.png` oppure `splash_vending_1280.png` | 1920×1080 / 1280×720 RGB | invariati (primo pacchetto) |
| **Verticale (mobile portrait, aspect < 1)** | **`splash_vending_portrait.png`** | **1080×1920 RGB**, ~518 KB | nuovo; usa questo quando il viewport è portrait (es. 430×930, 360×800) |

Sorgenti nuovi in `sorgenti/`: `splash_vending_portrait.svg`, `.vectorcraft`, `.pcraft`
(stessa passata PhotoCraft dello splash orizzontale: Screen radiale caldo 10% + Multiply
inferiore 30%).

### 11.2 Composizione e fascia sicura

- **Fascia sicura contenuti chiave: x 130–950** (76% centrale della larghezza). Tutti gli
  elementi con significato ricadono in **x 160–923**: eyebrow a (271–299), wordmark
  "VENDING" (161–923, baseline 492, size 182,3 px) e "TYCOON" oro (175–905, baseline 662),
  regola oro/ciano (y ≈ 712), tagline "IL TUO IMPERO IN CITTÀ" (y ≈ 740–777), fascia chips
  lasciata libera (y 812–860, chip numeriche rimosse), eroe distributore (x 348–731, y 930–1658,
  scala 1,04), moneta oro (736–846, y 1570–1665, r 56), 4 prodotti fluttuanti
  (x 161–227 e 856–915). Restano fuori solo decorazioni (scintille/alone) e lo sfondo.
- **Verifica cover (ritaglio centrale)**:
  - 430×930 (aspect 0,462): scala cover 0,4844, sorgente visibile x 96–984 → crop 8,9% per
    lato; margini nel target: VENDING 32/29 px, TYCOON 38/38 px, eroe 122 px per lato e
    151 px dal basso.
  - 360×800 (aspect 0,45): scala 0,4167, sorgente visibile x 108–972 → crop 10,0% per lato;
    margini: VENDING 22/20 px, TYCOON 28/28 px, eroe 100 px per lato e 129 px dal basso.
  - Test prudenziale con crop 14% per lato (x 151–929): tutti i contenuti chiave restano
    interamente dentro.
- **Contrasto wordmark** (pixel reali su sfondo misurato `#201E28`): VENDING 14,4:1,
  TYCOON 10,9:1 (≥ 10:1). Testi più piccoli: eyebrow 29,7 px, tagline 40 px, chip 24 px a
  1080 di larghezza (≈ 12 / 16 / 10 px su schermo 430 px): nessun testo minuto.
- **Struttura verticale**: wordmark centrato in alto (y 264–860); eroe con anelli
  decorativi (raggi 330/372/418 attorno a (540, 1300)), ombra a terra e pozza di luce;
  città top-down nella fascia y 1380–1920 (blocchi delle 6 famiglie con lucine, strada
  orizzontale y 1582–1638 con triglia `#E4C560`, due strade verticali x 120 e 918, fiume
  `#2E6386/#3E7CA0` in basso), skyline a 15 torri con base y 1776 (altezze 170–310, più
  alte dietro l'eroe), velo e foschia; particelle e scintille.
- **Colori ai bordi / barre**: media bordi alto `#292931` (luce superiore), basso `#080B11`,
  sinistra `#141A25`, destra `#191B25`. Per eventuali barre/letterbox usare `#0B1019` in
  alto e `#0A0E16` in basso (o `#0C111A` uniforme), coerenti con lo sfondo.
- **Colori chiave campionati**: corpo eroe `#D34F4A`, piastra `#F0EEE8`, LED `#5AD580`
  (verde, hue ≈ 140°), moneta oro (`#936C2C` sul foro / oro `#F0CE62` sulla faccia), acqua
  `#F1F1EC/#A6DDF5`, caffè `#C28A5D`, energy `#876EDE`, snack `#E1BB4B`, albero `#52915E`.

### 11.3 Verifiche dello splash verticale

- PIL: `splash_vending_portrait.png` 1080×1920, modo RGB, 518 KB (530 594 byte), nessun
  file vuoto; `splash_vending_portrait.svg`/`.vectorcraft`/`.pcraft` presenti in `sorgenti/`.
- Crop cover simulati (Lanczos) a 430×930 e 360×800: wordmark, eroe e moneta integralmente
  visibili con i margini sopra riportati.
- Campionamento pixel di LED, oro, eroe e prodotti coerente con la palette della guida;
  nessun `.import` creato da questo incarico.

## 12. Fase 2 grafica AAA (issue #66): menu premium, effetti, cittadini e veicoli estesi

> Nota: sezione completata dal coordinatore sugli asset prodotti da `grafica-temporanea` (GPT-6.2 Sol interrotto dal limite di utilizzo dopo aver salvato i file).

### 12.1 File → griglia → uso
| File | Dimensioni | Griglia / celle | Uso e note |
|---|---|---|---|
| `menu_sfondo_premium.png` | 1920×1080 RGB | scena unica 16:9 | Sfondo del menu principale (in `Main.gd` con `STRETCH_KEEP_ASPECT_COVERED` + overlay/scrim). Composizione con interesse ai lati e centro calmo per la card menu; luminanza media misurata: centro (78,101,108), lati (110,119,118)/(96,109,113), alto (110,125,126), basso (85,96,99). |
| `logo_vending_premium.png` | 512×512 RGBA | marchio unico, alpha bordo 0 (bbox 14,16–498,500) | Logo/brand mark premium per la riga brand del menu (38×38) e riuso. |
| `popup_euro_premium.png` | 256×40 RGBA | 4 celle orizzontali 64×40 | Pop-up «+€» animato (comparsa → pieno → salita → dissolvenza); disegnare a ~24–32 px di altezza in mappa (`POPUP_FRAME_SIZE` 64×40, 4 fotogrammi). |
| `particelle_premium.png` | 64×32 RGBA | griglia 4×2 di celle 16×16 | Riga 0: moneta oro in rotazione (4 frame); riga 1: scintilla/stella (4 frame). Per particelle di vendita/rifornimento/consegna. |
| `pioggia_schizzi_premium.png` | 144×24 RGBA | 6 celle orizzontali 24×24 | Schizzi/cerchi d'acqua per impatti pioggia (colori azzurro `#90C7DA`). |
| `cittadini_premium_8.png` | 128×256 RGBA | 4 colonne (fotogrammi) × 8 righe (archetipi), celle 32×32 | Righe 0–3 identiche a `cittadini_premium.png` (studente, impiegato, casalinga, operaio; confronto pixel: 16 384/16 384 identici); righe 4–7 nuovi archetipi (turista, sportivo, anziano, rider). Variante passante 0..7 → riga; `citizen_cell_origin(variant, frame)` = (frame·32, variant·32). |
| `veicoli_premium_esteso.png` | 480×80 RGBA | 10 celle orizzontali 48×80 (nord in alto) | Celle 0–5 identiche a `veicoli_premium.png` (auto rossa/blu/bianca, bici, furgone città, furgone consegna VT; confronto pixel: 23 040/23 040 identici); celle 6 scooter, 7 taxi, 8 autobus urbano, 9 camion. |

Sorgenti in `assets/grafica_premium/sorgenti/` (`menu_sfondo_premium.*`, `logo_vending_premium.*`, `cittadini_premium_8.*`, SVG dei fotogrammi pop-up `frame_popup66_*`, ecc.).

### 12.2 Note per l'integrazione (Main.gd / CityMap.gd)
- Menu: sostituire `MENU_CITY` con `menu_sfondo_premium.png` e `MENU_LOGO` con `logo_vending_premium.png`; l'overlay scuro del menu può essere alleggerito (es. 0.72–0.78) mantenendo card e scrim per il contrasto del testo.
- Pop-up vendite: `POPUP_SHEET = popup_euro_premium.png`, `POPUP_FRAME_SIZE = Vector2(64,40)`, 4 frame in base a `age / POPUP_TTL`; scala di disegno ~60% della cella.
- Partecipazioni: particelle 16×16 da `particelle_premium.png` (riga 0 monete, riga 1 scintille) per burst su pop-up vendite/glint rifornimento/consegne.
- Pioggia: schizzi 24×24 da `pioggia_schizzi_premium.png` (6 frame) sui punti `wet` del piano dettagli.
- Cittadini: aggiornare `CITIZEN_SHEET` a `cittadini_premium_8.png`; il foglio è 4×8 e `variant` 0..7 ora è la riga (non più `v % 4`); aggiornare i test in `test_layout.gd`.
- Veicoli: aggiornare `VEHICLE_SHEET` a `veicoli_premium_esteso.png` (le celle 0–5 restano valide); per la varietà usare celle 6–9 con scala appropriata (scooter 0.75×, taxi 1.0×, bus 1.5×, camion 1.7×).

### 12.3 Verifiche
- PIL: dimensioni/mode come in tabella; tutte le celle non vuote (pop-up 4/4, particelle 8/8, pioggia 6/6, cittadini 32/32, veicoli 10/10); righe cittadini 0–3 e celle veicoli 0–5 identiche ai fogli precedenti; logo alpha 0 ai quattro angoli.
- Verifiche visive in gioco: da fare al momento dell'integrazione (`Main.gd`/`CityMap.gd`), con suite 22/22 e screenshot 1280×720 / 430×930.

---

## 13. Fase 3 — Icone HUD premium (issue #68)

| File | Dimensioni | Griglia / celle | Ordine da sinistra a destra |
|---|---|---|---|
| `assets/grafica_premium/icone_hud_premium.png` | 384×96 RGBA (29 992 byte) | 4×1, celle 96×96 | **0** Moneta/Euro · **1** Agenda/Giorno · **2** Stella/Reputazione · **3** Stato/Città |

Stessa semantica di `assets/ui/hud_glyphs.svg`: moneta oro con € inciso, calendario blu
con anelli e caselle, stella oro a cinque punte con luce interna, badge blu-notte con LED
verde. Luce NW, spessore e ombra morbida SE; nessun testo oltre a `€` (tracciato).
In `assets/grafica_premium/sorgenti/`: `icone_hud_premium.svg` (tracciati SVG),
`icone_hud_premium.vectorcraft` (quattro livelli vettoriali) e `icone_hud_premium.pcraft`
(quattro livelli raster). VectorCraft MCP per il master 1×; PhotoCraft MCP per separare i
frame in livelli ed esportare il PNG finale.

**Integrazione prevista in `Main.gd` (non applicata):** puntare `HUD_GLYPHS` al PNG,
mantenere gli indici e in `_hud_icon(frame)` usare `AtlasTexture.region =
Rect2(frame * 96, 0, 96, 96)` con `filter_clip = true`. Sul `TextureRect` impostare
`EXPAND_IGNORE_SIZE` e `STRETCH_KEEP_ASPECT_CENTERED` al posto di `STRETCH_KEEP_CENTERED`,
così la regione viene ridotta, non solo centrata. Usare `custom_minimum_size` di 18×18 px
per l'HUD compatto o 22×22 px per la variante più grande e non espandere lo slot oltre
la misura desiderata.

**Verifiche:** PNG riaperto in Pillow; alpha esattamente 0 sui quattro bordi di tutte
le celle. Ritaglio per frame e riduzione Lanczos a **18×18** e **22×22**: anteprima su
`#151E2B` e `#202E40` con € e anelli/caselle ancora leggibili, sagoma a cinque punte e
LED verde riconoscibili. Campioni su `#151E2B`, a 18 / 22 px: contrasto locale
€–faccia oro **4,85:1 / 5,88:1**, casella–pagina **3,70:1 / 5,96:1**, LED–ghiera
**4,81:1 / 5,56:1**. Nessuna verifica in Godot in questa fase.
