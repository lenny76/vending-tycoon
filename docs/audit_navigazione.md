# Audit navigazione UI — issue #65

Perimetro: `src/Main.gd` (presentazione e input), `src/map/CityMap.gd` (gesti della mappa) e `src/map/Minimap.gd` (ispezionato, non modificato). Nessun cambiamento a `GameState`, economia o formato dei salvataggi.

## Proprietà degli stati

- **Mappa/HUD** è il contesto di base. Mappa, minimappa, log, chip Dati, legenda e pannello di copertura conservano il loro stato durante una scheda/pannello. Il backdrop intercetta il puntatore e il focus dell'HUD è disabilitato ricorsivamente. Il menu nasconde inoltre la minimappa come prima. L'apertura annulla un gesto mappa/minimappa già in corso.
- **Una sola scheda o pannello di gioco**: `_route` contiene identificatore, tipo di superficie, funzione di rendering, politica del backdrop e bozza UI. `modal_loc_id`, `_network_open` e `_gazette_open` sono proiezioni di `_route`, non stati paralleli. `_route_history` conserva descrittori e snapshot di focus/scroll, non controlli, pannelli o backdrop nascosti. Una scorciatoia conserva il chiamante; una nuova apertura indipendente sostituisce la pagina. La riapertura dello stesso identificatore non ricostruisce nulla.
- **Menu**: `_show_menu` azzera la navigazione di gioco e sospende l'auto-avanzamento. La card mostra una sola fra pagina principale, Impostazioni e prompt checkpoint. Caricamento e nuova partita ripartono dalla mappa pulita, anche se il seme caricato è lo stesso. La semplice ripresa non azzera gli strati Dati.
- **Finestre di conferma**: al massimo una `ConfirmationDialog` transiente/esclusiva, sopra il proprio menu o pannello (un'eccezione intenzionale; non c'è un secondo backdrop in-app). La finestra nativa e il suo annullamento condividono la semantica di Indietro; lo slot, il prodotto e la quantità confermati devono essere ancora quelli mostrati. Le tendine `OptionButton` sono popup figli, non modali di gioco.
- **Bancarotta**: rimuove menu, conferme, navigazione e strato dati; blocca la mappa ed è inattaccabile da backdrop, ESC o Indietro. Le sole uscite sono «Nuova partita» e «Torna al menu». **Splash** è separato dalla partita: copre il menu fino a «Inizia» o a Indietro.
- **Anteprima copertura**: la mappa è interattiva; «Torna alla scheda» o Indietro ripristina la scheda (anche un preventivo) e lo strato precedente. Se si cambia chip, si sceglie un altro focus o cambia la composizione/livello delle sedi, si abbandona il ritorno dell'anteprima. Una scheda aperta sopra i Dati ordinari non modifica lo strato.

**Precedenza di ESC/Indietro** (`Main.gd:5009`, `:5044`, `:5782`): splash → blocco bancarotta → finestra di conferma → tendina → checkpoint/Impostazioni → menu pausa (riprendi) o menu principale (esci) → scheda/pannello (risali) → ritorno anteprima → azzera focus copertura → spegni Dati → apri pausa. Un singolo gesto compie un solo passo. I pulsanti usano «Chiudi» se tornano alla mappa, «Annulla» per modifiche/conferme, «Torna a…» per un contesto identificato. Nelle schede e nel menu TAB/Shift+TAB rimangono nella superficie attiva; le finestre native gestiscono il proprio ciclo di focus e partono da «Annulla».

## Inventario dei controlli

I riferimenti `Main.gd:riga` indicano `src/Main.gd` dopo il fix. Nella colonna **Chiusura**: **I** = ESC/Indietro; **B** = clic/tap valido sul backdrop (*press* + rilascio, non trascinamento); **—** = non apre una superficie. Tutti i ritorni ricostruiscono i dati correnti.

| Controllo / collegamento | Apre o esegue | Chiusura | Contesto risultante |
|---|---|---|---|
| «Inizia» `Main.gd:692,760` | Termina lo splash | Pulsante / I; non B | Menu principale, focus su Continua o Nuova partita |
| HUD «Avanza giorno» / badge pendenti `Main.gd:838,5733` | Avanza un turno; badge informativo | — | Mappa o report bancarotta |
| HUD Auto/Pausa e progresso `Main.gd:838,5759,5795` | Accende/spegne il timer (non apre la pausa di gioco) | — | Mappa; il timer non avanza dietro una superficie |
| HUD «Rete», «Gazzetta» / badge, «Menu» `Main.gd:838` | Panoramica nuova, Gazzetta o menu pausa | Chiudi/B/I; per menu «Torna alla partita»/I | Mappa e focus al tasto d'ingresso |
| Chip «Dati» `Main.gd:1068,1095` | Nessuno, Domanda, Scorte, Canoni, Usura, Rete/raggio; legenda coerente | «Nessuno» o I dopo eventuale focus | Mappa; cambiare strato toglie il focus non applicabile |
| Rete/raggio, riga della sede o lotto posseduto sulla mappa `Main.gd:1212,1257,3267` | Isola la copertura; il secondo tocco sullo stesso lotto ripristina tutte le sedi | «Tutte le sedi»/I | Lista copertura, senza ricentrare |
| Dettaglio copertura «Inquadra», «Scheda sede», «Torna alla scheda» `Main.gd:1257,1329,1358` | Centra la sede / apre la gestione / riprende la scheda che ha aperto l'anteprima | Gestione: Chiudi/B/I; anteprima: Torna alla scheda/I | Overlay e focus conservati, oppure esatta scheda di origine |
| Minimappa, «+», «−», «Centra» `Main.gd:1401,1431`; `Minimap.gd:137,146` | Tap/trascina per centrare, zoom o inquadratura iniziale | — | Mappa |
| Minimappa «Sede» / «Sedi (n)» `Main.gd:1446,3477` | Centra una sede; picker se sono più di una | «Inquadra» conferma, «Annulla»/B/I | Mappa, focus al tasto Sedi se ancora disponibile |
| Stato, guida, log e badge dell'HUD `Main.gd:838,5465` | Lettura/tooltip; non sono collegamenti | — | Invariato |
| «Continua» / «Torna alla partita» `Main.gd:1471,1942,1966,1980` | Carica autosave, oppure riprende la partita sospesa senza ricaricarla | Pulsante; I riprende solo dalla pausa | Caricamento: mappa pulita o bancarotta; errore: menu con messaggio |
| «Nuova partita», seme, «Casuale» `Main.gd:1471,1994,2011` | Il seme prepara la futura partita; il pulsante avvia subito o apre `restart_confirm` se occorre sostituire | «Inizia nuova partita» oppure «Annulla»/X/I; non B | Nuova mappa o menu con focus su Nuova partita |
| «Salva copia manuale» / «Carica copia manuale» `Main.gd:1727,1751,1797` | Primo salvataggio diretto; altrimenti prompt esplicito di sovrascrittura/caricamento | CTA del prompt o «Annulla»/I; non B | Salvataggio/annullamento → menu e tasto d'origine; caricamento → mappa pulita o bancarotta |
| «Impostazioni», toggle musica/suoni, volumi, «Torna al menu» `Main.gd:1645,1714` | Pagina Impostazioni; modifiche audio immediate persistenti | «Torna al menu»/I; non B | Menu e focus su Impostazioni |
| «Codice su GitHub» `Main.gd:1465,1471` | Link esterno, solo sulla pagina principale del menu | — | Menu invariato |
| Gazzetta: cliente migliore/da migliorare, consiglio prezzo, pendente sul cliente `Main.gd:3092,3236,3253` | Distributore/slot specifico o rinnovo se scaduto | «Torna alla Gazzetta»/B/I | Gazzetta e voce di origine se ancora presente |
| Gazzetta: magazzino, altri pendenti e consiglio generale `Main.gd:3092,3253,3477` | Magazzino (picker se più sedi con scorte), Rete per le altre decisioni | Torna a Gazzetta/scelta, «Annulla», B/I | Gazzetta, o picker intermedio |
| Gazzetta: giorno, eventi, notizie e note `Main.gd:3092` | Testo; non apre superfici | — | Gazzetta |
| Rete: sei tab `Main.gd:3768,3815` | Panoramica, Concessioni, Sede, Distributori, Contabilità, Domanda, senza nuovo backdrop | «Chiudi»/B/I (non ripercorre i tab) | Mappa o Gazzetta; il ritorno da un dettaglio ripristina il tab |
| Rete: Panoramica e Concessioni, «Rinnova…» `Main.gd:4311,4344,4394` | Avvisi, dati economici e apertura del rinnovo | «Torna a Rete»/B/I o esegui rinnovo | Tab di origine aggiornato |
| Rete: Sede «Gestisci» `Main.gd:4454` | Scheda della sede, anche se è attivo lo strato di copertura | «Torna a Rete»/B/I | Tab Sede; focus su Gestisci se ancora disponibile |
| Rete: Distributori, «Ordine», righe cliente/slot/scaduta/magazzino `Main.gd:3858,4030` | Ordine cliente/urgenza, pannello slot, rinnovo o Sede | «Torna a Rete»/B/I | Tab, ordine, scroll e riga di origine |
| Rete: Contabilità (righe e totali) e Domanda (righe lotti) `Main.gd:4045,4180` | Contabilità solo lettura; Domanda apre bando/accordo, rinnovo o distributore | «Torna a Rete»/B/I; «Chiudi» sul tab | Tab Domanda al ritorno; nel tab Contabilità non ci sono sottoschede |
| Mappa: lotto locazione, lotto sede, distributore `CityMap.gd:1693`; `Main.gd:2970,3267` | Scheda bando/accordo/rinnovo, Sede o pannello distributore; lotto posseduto con strato Rete → isolamento | «Chiudi»/B/I nelle schede | Mappa; contenuto identico alle scorciatoie |
| Bando: slider, offerta, indagine; Accordo: firma e indagine `Main.gd:5090,5194,5369` | Bozza dell'offerta, esito/accordo, rivelazione stime nella stessa scheda | «Chiudi»/«Torna a…»/B/I; offerta/firma tornano alla sorgente | Mappa o tab di origine, indagine senza perdita di bozza |
| Rinnovo: «Rinnova», «Rinuncia…» `Main.gd:5241,5303` | Rinnovo o conferma di rinuncia con perdita di macchine/scorte | Rinnovo o Chiudi/Torna/B/I; conferma rinuncia con «Annulla»/I, non B | Annullare la rinuncia torna al rinnovo; completare torna al chiamante ancora valido |
| Sede: acquisto/free, «Vendi sede…», «Potenzia sede…» `Main.gd:3326` | Acquista il lotto o apre un preventivo di vendita/potenziamento | Scheda Chiudi/Torna/B/I; conferme esplicite o «Annulla»/I, non B | Lotto aggiornato e ritorno originale; vende l'ultima sede senza lasciare focus/copertura |
| Sede: «Mostra raggio sulla mappa» `Main.gd:1329,3326,3444` | Anteprima raggio attuale/futuro, anche su lotto libero | «Torna alla scheda»/I; modifica Dati per abbandonare | Sede/preventivo di origine o mappa, senza acquisto |
| Sede: «Trasferisci una sede qui…» / picker «Trasferisci» `Main.gd:3430,3444,3477` | Scelta origine se necessaria e preventivo permuta | Picker «Annulla»/B/I; preventivo «Annulla»/I, non B | Alla scelta precedente (se presente) o al lotto; conferma → sede di destinazione |
| Sede: «Sposta risorse…», «Scegli», −/+ e «Conferma spostamento» `Main.gd:3495,3503` | Scelta destinazione, bozza per risorsa; trasferimento gratuito | «Annulla»/B/I | Picker poi Sede; conferma → sede di destinazione |
| Sede: «Squadra e capacità consegne» `Main.gd:3575` | Furgoni, operatori e tecnici: acquista/vendi/assumi/congeda, riepilogo consegne | «Torna alla sede»/B/I | Sede aggiornata; le azioni non abbandonano Squadra |
| Sede/Gazzetta: «Magazzino distributori» `Main.gd:3704` | Compra/vendi una macchina in magazzino o scegli un lotto per installarla | «Torna alla sede/Gazzetta/scelta»/B/I | Chiamante; acquisto, vendita o installazione aggiornano lo stesso Magazzino |
| Pannello: slot e controlli locali `Main.gd:2148,2299,2565` | Salta allo slot, rifornisce/ripara, imposta prezzo o priorità di consegna; tendine per priorità/prodotto | «Chiudi»/«Torna a…»/B/I; I chiude prima la tendina | Mappa/Rete/Gazzetta; le azioni locali mantengono pannello e slot |
| Pannello: «Installa dal magazzino», rinnovo `Main.gd:2148,2390,2451` | Installazione diretta o picker «Usa»; rinnovo locazione | «Annulla», «Torna al distributore», B/I | Pannello, slot adeguato allo stato corrente |
| Pannello: prodotto con scorte residue / «Rimuovi distributore…» `Main.gd:2436,2813,4802` | `product_confirm` / `machine_remove_confirm` | Azione confermata o «Annulla»/X/I, non B | Pannello con focus e slot coerenti; nessun pendente dopo annullamento |
| Fine partita «Nuova partita» / «Torna al menu» `Main.gd:4953` | Nuovo mondo o menu principale | Solo i due pulsanti | HUD e input ripartono puliti; ricaricare un'impresa fallita ripresenta il report |

## Discrepanze, decisioni e stato

| Severità | Prima | Decisione / stato |
|---|---|---|
| Alta | Pannello, modal e relativi backdrop potevano rimanere attivi insieme (es. installazione da slot, rinnovo). Ingressi da Rete/Gazzetta cancellavano il chiamante. | **Corretta**: una superficie di gioco; i discendenti ricordano l'origine senza lasciare nodi attivi. |
| Alta | Il backdrop annullava indistintamente anche preventivi distruttivi; «Rinuncia» perdeva subito i distributori. ESC e Back avevano gerarchie diverse. | **Corretta**: politica dichiarata per rotta, conferma esplicita per la rinuncia, un solo dispatcher per tastiera/Android. |
| Alta | Sostituzione partita / cambio mondo / uscita da popup potevano lasciare flussi o metadati pendenti; la bancarotta ignorava il menu aperto. | **Corretta**: priorità del report, reset di sessione e invalidazione di conferme su slot mutati. |
| Media | Resize ricostruiva solo alcune schede e il pannello non cambiava struttura; `changed` aggiornava il pannello ma non tutti i dettagli o richiedeva ricostruzioni manuali. | **Corretta**: rigenera il descrittore attivo; Rete conserva tab/ordine, il pannello conserva slot/scroll, le bozze restano salvo clamp a limiti attuali. I `changed` di un'azione che naviga non ridisegnano il vecchio modal. |
| Media | Ingressi mappa/Rete/Gazzetta divergevano; in particolare il pendente magazzino della Gazzetta entrava con ID sede vuoto. La preview della copertura perdeva il preventivo. | **Corretta**: stessi builder per oggetto; picker se necessario; ritorno dalla preview senza cambiare l'economia. |
| Media | L'HUD poteva conservare il focus sotto uno strato; click o rilasci di gesti non erano esplicitamente coordinati fra mappa, backdrop e pagina ricostruita. | **Corretta**: isolamento input, consumo prima della transizione, doppio clic/tap riconosciuto una sola volta, distacco e `queue_free` dei controlli. |
| Bassa | Verbi di uscita, descrizioni delle icone e focus iniziale/di ritorno variavano. | **Corretta** per i percorsi inventariati. Se il controllo sorgente scompare (es. rinnovo concluso), si usa il primo controllo disponibile; non si ricrea un'azione non più valida. |

## Verifiche e limiti

- Godot 4.8 headless: `tools/run_tests.ps1` da un'altra directory e tramite un percorso con spazi. **22/22 TUTTI VERDI**: ogni test exit `0`, `0 FAIL`, `0 SCRIPT ERROR`. In CI il glob Bash ordinato corrisponde esattamente ai 22 file tracciati; sintassi Bash verificata localmente.
- `tools/test_interfaccia.gd:1892` (`_test_navigazione`, `_test_navigazione_dialoghi`): input mouse, ESC, notifica Back e pulsanti di chiusura, focus e TAB, backdrop sotto HUD, doppio clic/azione, più ingressi, cambio mondo, conferme e copia manuale, cambio dati e passaggio portrait 430×930 ↔ desktop 1280×720. I test già presenti coprono anche conferma e ripartenza da bancarotta.
- Smoke OpenGL non-headless con `VT_SHOT=1 VT_DEMO=1`: screenshot desktop e screenshot portrait del bando, senza `SCRIPT ERROR`. Smoke aggiuntivo con l'input del motore: focus su «Inizia», ESC dallo splash al menu, ESC nella conferma nativa senza chiudere il menu. Il warning Ogg/risorse in uso in uscita è riproducibile anche su `HEAD` prima del fix; WASAPI non disponibile nella sessione Windows, driver Dummy per gli altri smoke.
- Android Back è verificato tramite la notifica Godot, non su un device fisico. L'export/deploy GitHub Pages non è stato eseguito.
