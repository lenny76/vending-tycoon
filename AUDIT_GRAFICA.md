# Audit grafico sistematico — Vending Tycoon (fase 1)

- **Data:** 23/12/2026
- **Motore:** `F:\git\vendinggame\godot\Godot.exe` (progetto Godot 4.8, default 1100×720)
- **Schermo di cattura:** 1264×600 (working area 1264×552) → il WM clampa l'altezza finestra a ~581 px; per il portrait reale 430×930 è stato usato l'hook `VT_SMOKE_PORTRAIT=1` (resize via API, non clampato).
- **Vincoli rispettati:** nessuna modifica a `project.godot`, `src/`, `export_presets.cfg`, `build/`, `.github/`. Unico file aggiunto al repo: questo report. Screenshot e script helper in `C:\Users\Luca Scrigna\AppData\Local\Temp\opencode\vt_audit\`.
- **Rumore ambientale ignorato:** errori WASAPI (`audio_device_init … ERR_CANT_OPEN`) — nessuna periferica audio; il gioco esce comunque con codice 0.

---

## 1. Metodo

Per ogni schermata: processo Godot **senza** `--headless`, env `VT_SHOT=1` + `VT_SHOT_PATH=<png assoluto>`, argomento `--resolution <WxH>`; pulizia env dopo ogni run. Lo screenshot viene salvato dopo ~20 frame dal viewport texture e il gioco esce da solo.

Comandi esatti (pwsh), uno per screenshot:

| # | Schermo | Comando |
|---|---------|---------|
| 1 | Menu 1100×720 | `$env:VT_SHOT="1"; $env:VT_SHOT_PATH="C:\Users\Luca Scrigna\AppData\Local\Temp\opencode\vt_audit\menu_1100.png"; & "F:\git\vendinggame\godot\Godot.exe" --path "F:\git\vendinggame" --resolution 1100x720; Remove-Item Env:VT_SHOT, Env:VT_SHOT_PATH` |
| 2 | Menu 800×500 | idem con `--resolution 800x500`, path `menu_800.png` |
| 3 | Menu 430×930 | idem con `--resolution 430x930` + `$env:VT_SMOKE_PORTRAIT="1"` (prima del run), path `menu_430.png` |
| 4 | Demo 1100×720 | idem #1 + `$env:VT_DEMO="1"`, path `demo_1100.png` |
| 5 | Demo 800×500 | idem #2 + `$env:VT_DEMO="1"`, path `demo_800.png` |
| 6 | Demo 430×930 | idem #3 + `$env:VT_DEMO="1"`, path `demo_430.png` |
| 7 | Modal bando 1100×720 | idem #1 + `$env:VT_MODAL="station"`, path `modal_1100.png` |
| 8 | Modal bando 430×930 | idem #3 + `$env:VT_MODAL="station"`, path `modal_430.png` |
| 9 | Modal scadenza 1100×720 | idem #1 + `$env:VT_MODAL="station"; $env:VT_SCADUTA="station"`, path `modal_scaduta_1100.png` |

Gli script pwsh usati per le catture sono in `vt_audit\capture.ps1` e `vt_audit\capture_portrait.ps1`; i crop/zoom e le sonde pixel (System.Drawing, interpolazione nearest-neighbor) in `vt_audit\crops.ps1`, `crops2.ps1`, `scan_modal.ps1`, `scan_slider.ps1`, `crop_slider.ps1/2.ps1`.

Analisi visiva su ogni screenshot + crop 2–4× delle zone critiche (top bar, hint, pannello modal, slider, sprite distributore, card menu portrait) + sonde pixel comparative `demo_1100` vs `modal_1100` per quantificare la trasparenza del pannello.

---

## 2. Tabella screenshot

Percorso base: `C:\Users\Luca Scrigna\AppData\Local\Temp\opencode\vt_audit\`

| File | Size richiesta | Size reale | Byte | Stato | Esito sintesi |
|------|----------------|------------|------|-------|---------------|
| `menu_1100.png` | 1100×720 | 1100×581* | 73 047 | OK | Menu leggibile; card agganciata a sinistra; mappa molto scurita dal overlay 0.88 |
| `menu_800.png` | 800×500 | 800×500 | 56 169 | OK | Come sopra, proporzioni OK |
| `menu_430.png` | 430×930 | 430×930 | 27 963 | OK | **Rotto:** UI a ~39% (testo illeggibile), card tagliata al bordo sinistro, mappa banda centrale con vuoti enormi |
| `demo_1100.png` | 1100×720 | 1100×581* | 81 412 | OK | Mappa e HUD leggibili; hint sovrapposto all'etichetta quartiere; bande scure laterali |
| `demo_800.png` | 800×500 | 800×500 | 59 194 | OK | Come sopra; mappa riempie esattamente il frame |
| `demo_430.png` | 430×930 | 430×930 | 26 111 | OK | **Rotto:** stessa patologia portrait di menu_430; log e HUD illeggibili |
| `modal_1100.png` | 1100×720 | 1100×581* | 124 933 | OK | Modal centrato (bottone center_x=550); pannello semitrasparente (mappa trapassa); typo "machchina" |
| `modal_430.png` | 430×930 | 430×930 | 45 498 | OK | **Rotto:** modal 195×191 px su schermo, testo ~6 px illeggibile |
| `modal_scaduta_1100.png` | 1100×720 | 1100×581* | 102 602 | OK | Modal rinnovo centrato (pannello ~365–740, centro 552); "Rinuncia/Chiudi" etichette nude |

\* Schermo 1264×600: il WM clampa la finestra a 581 px di altezza; il layout responsivo ha comunque gestito la size reale senza clipping (verificato visivamente).

Esito: **9/9 screenshot prodotti**, tutti > 0 byte, dimensioni reali verificate con System.Drawing.

---

## 3. Problemi prioritizzati

### P0 — bloccante / brutto

**P0-1. Portrait 430×930: interfaccia intera a ~39% di scala, testo illeggibile e ~70% della finestra vuota.**
- **Descrizione:** in finestra portrait l'HUD (denaro/giorno/reputazione), la riga hint, il log e i modal/renderano con testo di 5–8 px; la mappa (mondo 1024×640) occupa una banda centrale di ~400×250 px con grandi vuoti scuri sopra e sotto; il modal del bando diventa 195×191 px su schermo. Root cause: `project.godot` usa `window/stretch/mode="canvas_items"` + `aspect="expand"` con base 1100×720 → in portrait lo spazio canvas visibile diventa 1100×~2385 unità: la scala uniforme collassa a 430/1100 ≈ 0.39 e tutte le clamp responsiva (`responsive_panel_size`, `responsive_menu_width`, `is_portrait_vp` in `src/Main.gd:139-160`) valutano lo spazio canvas (1100 di larghezza) invece di quello fisico: il modal resta 500×490 unità non clampate, la card menu resta 280 unità (~109 px su schermo).
- **Schermata+size:** menu, gameplay demo, modal bando — 430×930.
- **Screenshot:** `menu_430.png`, `demo_430.png`, `modal_430.png` (crop: `crop_demo430_top.png`, `crop_menu430_panel.png`).
- **Fix suggerito:** per il portrait usare un base viewport/stretch dedicato (es. mode `viewport` + `aspect expand`, o base portrait 430×930 con scala 1) oppure valutare la portrait dal **size fisico** della finestra (`get_window().size`) invece del visible-rect canvas, e clamped le pannellature sul width fisico; in ogni caso il testo UI non deve mai scendere sotto ~12 px effettivi.

### P1 — importante

**P1-1. Card del menu agganciata al bordo sinistro (desktop) e tagliata dal bordo finestra (portrait).**
- **Descrizione:** su 1100×581 e 800×500 la card è incollata al margine sinistro (x≈5) invece che centrata, benché il codice (`_build_menu`, `src/Main.gd:369-388`) dokumenti "la card resta centrata": il `CenterContainer` non espande la propria larghezza dentro lo `ScrollContainer`, quindi non centra. In portrait la card (280 unità ≈ 109 px) risulta inoltre **clippata dal bordo sinistro della finestra**: il bordo del bottone "Nuova partita" e il padding interno sinistro sono fuori schermo.
- **Schermata+size:** menu — 1100×581, 800×500 (aggancio sinistro), 430×930 (clipping sinistro).
- **Screenshot:** `menu_1100.png`, `menu_800.png`, `menu_430.png` (crop: `crop_menu430_panel.png`).
- **Fix suggerito:** dare ad `menu_scroll`/`menu_center` anchor full-rect (o esplicitare la larghezza del `CenterContainer`) così il CenterContainer centra davvero; clampare la larghezza card al width fisico con ≥16 px di margine per lato anche in portrait.

**P1-2. La riga hint HUD coincide con la riga delle etichette quartiere (collisione in alto al centro).**
- **Descrizione:** la hint ("4/4 · Premi «Avanza giorno» per vedere le prime vendite.", "1/4 · Per iniziare, scegli il bando…") è disegnata sulla stessa riga visiva delle etichette dei quartieri in mappa: ad 1100×581 il testo passa **sopra** l'etichetta "Ufficio" (il centro dell'etichetta è coperto, crop `crop_demo_hint.png`) e la coda della hint del menu arriva sopra l'etichetta "Ospedale". Nessuna banda sfondo propria per la hint → contrasto irregolare sul colore dei quartieri.
- **Schermata+size:** menu e demo — 1100×581, 800×500 (e 430×930 nella banda mappa).
- **Screenshot:** `demo_1100.png`, `demo_800.png`, `menu_1100.png` (crop: `crop_demo_hint.png`, `crop_menu_topbar.png`).
- **Fix suggerito:** separare le righe (hint sotto la top bar con chip sfondo opaco proprio) oppure spostare le etichette quartiere più in basso dentro il lotto; in ogni caso dare alla hint un background opaco o una scrim locale.

**P1-3. Pannello del modal semitrasparente: la mappa trapassa dietro il testo.**
- **Descrizione:** il pannello modal non è opaco: etichette quartiere ("Scuola"), tratteggi stradali e colore dei lotti si vedono attraverso (sonda pixel: label `#F3D0A7` in demo → `#3B342D` nel modal, ~25% di trasmissione; crop `crop_modal_center.png` mostra tratteggi e label leggibili *dentro* il pannello). Il contenuto inferiore (riga "Vincendo paghi…", bottone CTA, "Stima di domanda", "Chiudi") poggia su sfondo mappa non uniforme → leggibilità disomogenea e containment debole; stesso effetto nel modal scadenza (tratteggio stradale verticale visibile dentro il pannello, `crop_scad_center.png`).
- **Schermata+size:** modal bando e modal scadenza — 1100×581 (e 430×930 peggiorato da P0-1).
- **Screenshot:** `modal_1100.png`, `modal_scaduta_1100.png`, `modal_430.png`.
- **Fix suggerito:** stylebox del `PanelContainer` opaco (es. `#17181C` full alpha) e backdrop attuale più scuro/omogeneo; verificare che l'altezza 490 contenga tutto il contenuto senza far fuoriuscire righe dal pannello.

**P1-4. Testo secondario a contrasto insufficiente (accessibilità).**
- **Descrizione:** su sfondo quasi nero: "Seme: predefinito" (grigio scuro), testo esplicativo del modal a 13 px grigio ("Vinci se la tua offerta…", "Vincendo paghi…", "Con Caffè/Con Snack…"), pulsanti top-right ("Reset", "Obiettivi", "Menu") grigi su nero, bottone disabilitato "Continua" quasi invisibile. In portrait (scala 0.39) questi testi svaniscono del tutto (crop `crop_demo430_top.png`: la label seme è invisibile). Contrasti sotto WCAG AA (~3:1) per il testo informativo.
- **Schermata+size:** tutte — 1100×581, 800×500, 430×930.
- **Screenshot:** `menu_1100.png` (crop `crop_menu_topbar.png`), `modal_1100.png` (crop `crop_modal_text.png`), `demo_430.png`.
- **Fix suggerito:** alzare il grigio secondario a ≥ `#9AA3AD` (contrast ≥ 4.5:1 su `#101014`), stato disabilitato con opacity ≥ 0.55 + testo leggibile, e in portrait escludere i testi non essentiali invece di rimpicciolirli.

**P1-5. Portrait: target touch e barra top non usabili.**
- **Descrizione:** in 430×930 i pulsanti top-right ("Avanza giorno ▶ Reset Obiettivi Menu") hanno testo ~6–7 px e target ben sotto i 44 px consigliati; la barra termina a ~5 px dal bordo destro; slider/checkbox del modal diventano target di pochi pixel. La barra non si sovrappone ma è stretta e non premibile col dito.
- **Schermata+size:** tutte — 430×930.
- **Screenshot:** `demo_430.png` (crop `crop_demo430_top.png`), `menu_430.png`, `modal_430.png`.
- **Fix suggerito:** in portrait ingrandire font e padding dei controlli (target ≥ 44 px), prevedere wrapping o overflow menu per la top bar; in coordinamento con P0-1 (scala canvas).

### P2 — rifinitura

**P2-1. Bande scure laterali attorno alla mappa in landscape 1100×581.**
- **Descrizione:** con stretch `expand` il canvas landscape si allarga a ~1363×720 unità: la mappa (826×516 px su schermo) lascia ~137 px di fondo scuro per lato, letti come empty band. Accettabile ma da rifinire (sfondo più ricco o policy di zoom).
- **Schermata+size:** demo/menu — 1100×581.
- **Screenshot:** `demo_1100.png`, `menu_1100.png`.
- **Fix suggerito:** background decorativo coerente (griglia/vignetta) nelle bande, oppure scale-to-fill con crop controllato della mappa.

**P2-2. Sprite distributore e icone prodotto illeggibili alla scala di gioco.**
- **Descrizione:** il distributore in mappa è ~14 px: la vetrina prodotti (crop `crop_demo800_machine.png` a 4×) diventa un grumo di 1–2 px; il prodotto acquistato non è distinguibile in mappa. La silhouette rossa funziona, ma l'identità prodotto no.
- **Schermata+size:** demo — 1100×581, 800×500.
- **Screenshot:** `demo_800.png` (crop `crop_demo800_machine.png`), `demo_1100.png`.
- **Fix suggerito:** colore/sagoma del corpo macchina codificati per prodotto (o icona prodotto fluttuante sopra la macchina), mantenendo lo stile 8-bit top-down.

**P2-3. Texture a puntini dei quartieri ad alta frequenza → rumore visivo.**
- **Descrizione:** i quadratini chiari su fondo colorato (crop `crop_demo800_machine.png`) scintillano alla scala di gioco e competono con le etichette; leggibilità strada/lotto OK ma il pattern è invadente.
- **Schermata+size:** demo — tutte le size.
- **Screenshot:** `demo_800.png`, `demo_1100.png`.
- **Fix suggerito:** abbassare l'alpha del pattern (~30–40%) o ingrandire il periodo; mantenere i bordi lotto come separatore principale.

**P2-4. Typo nel modal bando: "machchina" → "macchina".**
- **Descrizione:** riga "Stima di domanda (machchina nuova, al listino)" (crop `crop_modal_text.png` a 2×).
- **Schermata+size:** modal bando — 1100×581.
- **Screenshot:** `modal_1100.png`.
- **Fix suggerito:** correggere la stringa in `src/Main.gd` (coordinatore).

**P2-5. "Rinuncia" / "Chiudi" del modal scadenza sono etichette nude, inline col checkbox.**
- **Descrizione:** nel modal rinnovo le due azioni sono testo bianco senza affordance da bottone, affiancato al checkbox "Rinnova (€61.50)" sulla stessa riga: clicfacilità e gerarchia deboli (crop `crop_scad_center.png`).
- **Schermata+size:** modal scadenza — 1100×581.
- **Screenshot:** `modal_scaduta_1100.png`.
- **Fix suggerito:** bottoni reali (stylebox coerente col CTA giallo / outline per le secondarie) su riga propria.

**P2-6. Gerarchia top bar: "Avanza giorno" non-emphatized.**
- **Descrizione:** l'azione primaria ("Avanza giorno ▶") ha lo stesso grigio dei secondari (Reset/Obiettivi/Menu): l'occhio non trova subito il CTA del turno.
- **Schermata+size:** tutte — 1100×581, 800×500, 430×930.
- **Screenshot:** tutte le demo/menu.
- **Fix suggerito:** CTA accento (fondo giallo come il bottone modal o outline spesso), secondari in outline tenue.

---

## 4. Verifiche eseguite

- **File:** 9/9 PNG esistenti e > 0 byte (tabella §2); dimensioni reali lette con System.Drawing e corrispondenti a quelle richieste (portrait reali 430×930 via `VT_SMOKE_PORTRAIT`).
- **Centratura modal:** sonda pixel → bottone CTA bbox x 350–750, center_x = 550 = centro finestra 1100; pannello modal scadenza ~x 365–740, centro ≈ 552: entrambi centrati (nessun problema di centratura).
- **Trasparenza pannello:** confronto demo vs modal su punti con tratto mappa: `#F3D0A7→#3B342D`, `#423550→#1D1724`, `#3E3B38→#464027` → trasmissione ~25–45%: pannello non opaco (P1-3).
- **Slider offerta:** manopola a ~50% della corsa per €18.00 con range `[0.5, range_max*1.5]` (`src/Main.gd:1359-1361`): mappatura **coerente**, nessun problema rilevato (escluso dall'elenco).
- **Etichette quartieri:** "Ospedale" rese correttamente (la leggibilità "Ospitale" era artefatto del downscale, non bug).
- **Codice consultato (read-only):** `project.godot:19-22` (stretch), `src/Main.gd:139-160` (`is_portrait_vp`, clamp responsiva), `358-407` (menu), `474-513` (layout responsivo), `1092-1120` (modal), `1783-1809` (hook screenshot). Nessuna modifica.

## 5. Note e limiti

- L'altezza 720/930 non è raggiungibile via `--resolution` su questo schermo (1264×600): i desktop shot sono a 581 px; il layout responsivo ha gestito la size reale senza clipping, quindi l'audit resta valido per il desktop effettivo dell'utente.
- Il portrait reale è stato ottenuto solo con `VT_SMOKE_PORTRAIT=1` (hook già presente); senza, la finestra portrait viene clampata a 430×581.
- Errore WASAPI nei log: rumore ambientale (nessuna periferica), ignorato per consenso del coordinatore.
