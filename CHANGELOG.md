# Changelog

Le novità e le correzioni rilevanti per chi gioca vengono raccolte sotto **In sviluppo** fino al prossimo rilascio. Al rilascio, le voci passano in una sezione con numero di versione e data.

## In sviluppo

- **Commerciale aziendale:** in **Rete → Concessioni** puoi assumere un commerciale a **14 € al giorno** dopo aver raggiunto una sede operativa e tre distributori attivi distribuiti su almeno due concessioni. Lavora per tutta l'azienda, un incarico alla volta: scegli la sede di partenza e il giorno seguente ricevi un confronto tra la migliore stima di margine e, quando disponibile, un'alternativa meno costosa da avviare o più vicina. Il rapporto distingue margine operativo e cassa iniziale. Le indagini di mercato singole restano disponibili senza assunzione.

## 0.34 - 2026-12-27

- **Mappa v5, una città a isolati:** le nuove partite generano dal seme prima il terreno, poi la rete stradale, gli isolati e le parcelle. Le 72 locazioni e i 12 lotti sede si inseriscono nel tessuto urbano, tra centro commerciale, quartieri residenziali, zone industriali e parchi. La vista resta dall’alto. Consegne e copertura seguono la rete della partita; i salvataggi dei mondi v1–v4 conservano le proprie mappe.

## 0.33 - 2026-12-27

- **Mappa v4: distribuzione casuale delle locazioni (issue #73):** le nuove partite usano il **mondo 4**, con geometria generata dal seme della partita. Le **72 locazioni** e i **12 lotti sede** non sono più disposti in righe orizzontali: lotti su fronti stradali sia orizzontali sia verticali, strade locali e vicoli, blocchi decorativi, fiume con posizione e spessore variabili e **2–3 ponti**; ogni seme produce una mappa diversa, deterministica e validata (nessuna sovrapposizione, pad e capacità garantiti per ogni locazione). Stessi id, nomi, colori ed economia del mondo v3. I salvataggi v1/v2/v3 restano sulle rispettive mappe (v3 a geometria fissa). Distanze stradali, copertura delle sedi e preventivi delle consegne sono calcolati sul layout del seme e dall'accesso reale delle sedi. Migliorata anche la resa: fiume/ponti/ringhiere dal layout, pad e clic corretti sui fronti verticali, minimappa e anteprime con il seme della partita. Aggiunti i test `test_mappa_v4*.gd` (geometria su 64 semi, core, UI); suite ora 27 test.

## 0.32 - 2026-12-27

- **Schermo intero (issue #74):** nuovo interruttore in **Impostazioni → Schermo**, accessibile anche in partita. Su desktop puoi usare **F11** e la scelta viene ricordata al riavvio. Sul web lo schermo intero si attiva dal pulsante e lo stato si aggiorna anche all’uscita con Esc.
- **Splash iniziale ripulito:** rimosse le vecchie chip numeriche «48 SEDI» e «6 FAMIGLIE URBANE» (dati del mondo v2) dalle immagini di apertura orizzontale, verticale e di boot; restano tagline, titolo e sottotitolo. Aggiornati sorgenti VectorCraft/SVG e guida di stile.

## 0.31 - 2026-12-27

- **Diagnostica condivisibile della partita (issue #69):** in **Impostazioni → Esporta diagnostica** compare un report della partita corrente (o di un salvataggio letto senza caricarlo) con stato, contabilità, sedi (risorse, squadre e copertura), concessioni/distributori, piano consegne, eventi e **avvisi automatici** (squadre a 0 con motivo, giro bloccato per cassa, concessioni sospese, guasti/scorte, sedi non collegate). Il report si può copiare o salvare/scaricare (file in `user://` su desktop/Android, download su web) e c'è un'opzione separata per includere il salvataggio JSON completo; nulla viene inviato automaticamente. Aggiunto il tool CLI `tools/diagnostica_partita.gd` per analizzare salvataggi o report JSON in stato isolato (exit 0/2/1) e il test `tools/test_diagnostica.gd` (suite ora 23 test).

## 0.30 - 2026-12-27

- **Diagnostica chiara per sedi con squadre a zero (fix v0.30):** una squadra richiede un furgone **e** un operatore nella stessa sede (`squadre = min(furgoni, operatori)`). Ora, se in una sede ci sono operatori ma nessun furgone (o furgoni senza operatori), la Sede, il modal «Squadra e capacità consegne» e l'elenco Rete → Sede spiegano il motivo («mancano furgoni» / «manca un operatore») e che le squadre attive sono 0; il giro automatico non parte e i clienti risultano scoperti con motivo «nessuna squadra operativa».

## 0.29 - 2026-12-27

- **Grafica premium fase 3 — rifiniture AAA (issue #68):** ciclo giorno/notte più cinematografico con alba e foschia mattutina, tramonto dorato, notte blu e accensione progressiva di finestre, lampioni e insegne (spente durante il blackout); pioggia con riflessi/pozzanghere, schizzi premium e ombrelli su una parte dei passanti; effetti visivi dedicati per l'ondata di calore (velo dorato e onde di calore) e per il concerto allo Stadio (fasci di luce colorati); nuove **icone HUD premium** (moneta/euro, agenda/giorno, stella reputazione, indicatore stato) al posto delle vecchie glyph; lieve parallasse continua dello sfondo del menu principale; i 24 lotti v3 usano sagome più varie e variazioni cromatiche deterministiche per ridurre le ripetizioni. Tutto con LOD e costi contenuti sul layer animato.

## 0.28 - 2026-12-27

- **Navigazione UI coerente (issue #65):** audit completo di tasti, menu, modali, pannelli, dialoghi e overlay (documento `docs/audit_navigazione.md`). Ora esiste una sola superficie di gioco per volta (modal/pannello/menu non si sovrappongono), ESC e tasto Indietro Android seguono la stessa gerarchia, backdrop e doppi clic non attivano l'HUD sottostante, i ritorni da sotto-modali e anteprime conservano scheda/slot/focus/scroll/bozza, `game.changed` non sovrascrive più il contesto aperto, etichette uniformate («Chiudi» / «Annulla» / «Torna a…»), focus tastiera gestito e comportamento coerente anche con resize/rotazione. Aggiunti test UI di navigazione per 430×930 e 1280×720.
- **Strumenti e loader web (issue #67):** nuovo `tools/run_tests.ps1` versionato che esegue i 22 test headless con riepilogo e codice d'uscita; la CI GitHub Pages ora esegue tutti i 22 test (prima 15) con timeout per test; il loader web dell'export usa il boot splash premium e barra di avanzamento/avviso riordinati (oro `#fadd60`, font Manrope).

## 0.27 - 2026-12-27

- **Schermata iniziale con «Inizia» e boot splash Godot personalizzato (fix v0.27):** lo splash all'avvio non sparisce più da solo dopo pochi secondi: resta visibile finché il giocatore non preme il pulsante **«Inizia»** (o Invio/Spazio, o Indietro su Android), poi sfuma sul menu. Anche il boot splash nativo di Godot usa ora l'immagine premium dello splash (sfondo `#0a0e16`, durata minima 600 ms) al posto di quello predefinito del motore.

## 0.26 - 2026-12-27

- **Grafica titolo AAA — fase 2 (issue #66):** il menu principale ha un nuovo sfondo illustrato premium (città all'imbrunire, 1920×1080) e un logo premium; i pop-up delle vendite usano un badge «+€» animato su 4 fotogrammi con importo e particelle di monete/scintille; la pioggia disegna schizzi d'acqua premium; i cittadini passano a **8 archetipi distinti** (studente, impiegato, casalinga, operaio, turista, sportivo, anziano, rider) con camminata su 4 fotogrammi; il traffico si arricchisce di **scooter, taxi, autobus urbano e camion** oltre ad auto, bici e furgoni, con fari e luci stop adattati alle nuove sagome.

## 0.25 - 2026-12-26

- **Overlay «Rete»: raggio d'azione e copertura delle sedi (issue #64):** il chip Dati «Distanza» diventa «Rete» e mostra il raggio stradale reale delle sedi (cerchi indicativi a R, 1,5R e 2R tile), con i lotti colorati per fascia di efficienza dalla sede (verde 100%, verde chiaro 85%, arancio 70%, rosso 55%). Toccando una sede sulla mappa o nell'elenco la si isola; il pannello HUD mostra nome, livello, raggio, squadre (con avviso «senza squadre» se non consegna), conteggi per fascia e i pulsanti «Tutte le sedi» e «Inquadra». Nei modal Sede c'è «Mostra raggio sulla mappa»: in potenziamento disegna anche il raggio del livello successivo tratteggiato con quante locazioni migliorano o entrano al 100%; in acquisto e trasferimento mostra l'anteprima del raggio sul lotto scelto (Liv. 1 o livello trasferito).

## 0.24 - 2026-12-26

- **Splash mobile non più troncato (fix v0.24):** su schermi verticali lo splash usa ora un'illustrazione dedicata 1080×1920 (distributore, moneta, prodotti, skyline e wordmark con area sicura per il taglio «cover» dei telefoni), mentre in orizzontale resta l'arte 1280×720; in mancanza dell'arte verticale il 16:9 viene mostrato in «contain» centrato, mai tagliato ai lati. Lo splash si adatta anche a rotazione/resize dello schermo.

## 0.23 - 2026-12-26

- **Mappa ancora più grande — world v3 (issue #62):** la città passa a **192×232 tile** (circa 2,3× l'area precedente) con **7 fasce orizzontali** di lotti (le 4 esistenti più 3 nuove fasce a sud), **3 ponti** sul fiume allargato, **72 locazioni** (24 nuove: aeroporto, liceo, studio dentistico, mediateca, negozio elettronica, libreria, centro civico, clinica veterinaria, acquario, museo della scienza, mercato coperto, bowling, sala giochi, live club, skate park, ostello, parco aziendale, centro logistico, data center, parco solare, tipografia, asilo, parco acquatico, marina) e **12 lotti sede** (4 nuovi: Lotto nord, Lotto lungofiume, Lotto sud D e Lotto sud E). Le nuove partite usano il world v3; i salvataggi v1/v2 esistenti restano caricabili e giocabili sulla loro mappa, con validazione separata per mondo. Mappa adattata con blocchi urbani a vocazione, 150 passanti, etichette quartiere con LOD/anti-collisione, minimappa aggiornata con 12 sedi, picker e liste Rete scrollabili con 72 locazioni. Economia verificata con sonda dedicata (864 collegamenti stradali, nessun ritocco alle costanti).

## 0.22 - 2026-12-26

- **Salto grafico premium (issue #61):** nuovi atlanti illustrati per edifici cittadini, edifici di quartiere e i 6 livelli della sede (stessi indici/forme, stile flat premium con luce da nord-ovest e ombre morbide); distributori premium a 32 px in mappa con LED cotto e aloni animati; cittadini con 4 archetipi e camminata animata su 4 fotogrammi; auto, bici e furgoni premium (compreso il furgone delle consegne) con fari notturni; alberi premium (inclusi quelli fioriti dei parchi); splash screen animato all'avvio e nuova icona dell'app; pannello del distributore con scheda illustrata, icona prodotto ad alta qualità e stato in evidenza; ingresso dei pannelli con dissolvenza e leggero zoom, flash al cambio giorno e impulso della cassa quando cambia. Su desktop e mobile il layer animato della mappa usa il filtro lineare per gli asset vettoriali.
- **Tre tipi di distributore (issue #63):** in mappa e nel pannello i distributori ora si distinguono in base al prodotto venduto: **caffè** (macchina calda con tazzina), **snack** (vetrina con bustine e panini) e **bibite** (vetrina con bottiglie e lattine), ciascuno con i propri stati attivo/scorte basse/guasto e la propria illustrazione grande nel pannello. La nuova icona prodotto per la **Soda** completa l'atlante premium a 6 prodotti.

## 0.21 - 2026-12-26

- **Quattro correzioni minori del riepilogo giornaliero e della reputazione (issue #60):** il consuntivo del giorno ora include anche le riparazioni automatiche dei tecnici (voce «riparazioni €40,00» quando ci sono) e la variazione è netta di quel costo: prima il valore riportato non coincideva con la cassa reale (es. saldo −84,50 ma variazione −44,50). Quando i fondi non bastano per canoni e sede, i debiti sospesi non compaiono più nel riepilogo come se fossero stati pagati e la variazione non diventa negativa per debiti non addebitati (canoni €0,00, variazione +0,00). Nelle locazioni con più distributori il bonus sold-out spetta solo alla macchina svuotata dalle vendite del giorno: una macchina già vuota prima non regala più reputazione. Infine il log «nessuna vendita» cita il motivo reale — «distributori guasti», «domanda insufficiente» o «scorte esaurite» — al posto del segnaposto «motivo», come nel percorso a distributore singolo.

## 0.20 - 2026-12-26

- **Giri di consegna più convenienti e previsione sulle scorte consegnate (issue #58):** il giro automatico non apre più soste «split» costose per pochissime unità: se una locazione è già servita da una sosta e il residuo da consegnare è al massimo 10 unità, la sosta aggiuntiva viene rinviata quando il trasporto costa più di €5,00 e la prima sosta copre già la domanda giornaliera prevista della locazione a scaffali pieni (il residuo compare tra i clienti scoperti col motivo «rifornimento minimo rinviato: la sosta aggiuntiva costerebbe troppo»; split giustificati, ad esempio quando la prima sosta non copre la domanda del giorno, restano invariati). La previsione del giorno stimava gli incassi sulle sole scorte correnti, anche se il giro del mattino — che la precede — consegnava nuovo stock: ora calcola prima il piano di rifornimento e stima gli incassi sulle scorte post-consegna del piano effettivo (quello che la cassa permette davvero; con cassa insufficiente il giro è annullato e gli incassi restano sulle scorte correnti). Il rifornimento manuale resta l'alternativa senza trasporto: una ricompensa per il gioco attivo, scelta deliberata.
- **Scorrimento touch sulle liste di pulsanti (issue #59):** su mobile gli elenchi fatti di soli pulsanti (es. Rete → Distributori) ora si scorrono trascinando anche partendo da un pulsante: i pulsanti nelle liste scorrevoli lasciano passare il trascinamento, un deadzone di 12 px distingue tap e scroll e, durante lo scorrimento, i pulsanti vengono sospesi per evitare click accidentali al rilascio del dito.

## 0.19 - 2026-12-25

- **Sedi multiple con lotti uguali, livelli 1–6, raggio d'azione e costi di trasporto (issue #56):** tutti i lotti sede sono 10×6 (3 storici + 5 nuovi, 3 a sud e 2 esterni), si acquistano senza limiti; ogni sede sale di livello (1–6) con upgrade a pagamento, più furgoni/operatori/tecnici/magazzino, utenza e raggio maggiori (fino a 50 tile). La distanza stradale conta: efficienza a fasce (100/85/70/55%), costo di trasporto per fermata (voce «Trasporti» in Contabilità/bilancio/previsione) e capacità consumata in proporzione; con più sedi le consegne si ripartiscono per efficienza. Risorse per sede, spostamento gratuito tra sedi, vendita/trasferimento per singola sede, salvataggi schema 2 con migrazione automatica; nuove grafiche della sede per ogni livello.
- **Interruttori Musica ed Effetti sonori (issue #57):** nelle Impostazioni si possono disattivare separatamente la musica di sottofondo e tutti gli effetti sonori, senza perdere i volumi regolati (riattivandoli tornano ai valori memorizzati); le scelte sono salvate nel file impostazioni e retrocompatibili.

## 0.18 - 2026-12-25

- **Mappa più alta con 24 nuove locazioni (issue #55):** la città passa da 128×104 a **128×152** tile con due nuove fasce di quartieri a sud e **24 nuove concessioni** (Teatro, Pizzeria, Metro, Farmacia, Municipio, Galleria d'arte, Centro ricerche, Planetario, Accademia, Discoteca, Tribunale, Fioraio, Porto, Pescheria, Lido, Negozio bici, Centro congressi, Orto botanico, Birrificio, Osservatorio, Pattinaggio, Polo tecnologico, Deposito tram, Terme), nuovi viali, strade locali e blocchi urbani; camera, minimappa e salvataggi esistenti restano compatibili (i nuovi lotti partono bloccati).
- **Imprevisti molto più rari e legati alla magnitudine (issue #53, #54):** gli eventi imprevisti fortunati/sfortunati passano a circa **1% dei giorni (≈1 ogni 100)**, con **distanza minima garantita di 46 giorni** e al massimo uno per blocco di 60 giorni. La magnitudine cresce con la rarità: **Minore** (60% degli imprevisti) effetti base, **Maggiore** (30%) ×1,6, **Eccezionale** (10%) ×2,4 — rimborsi/furti, scorte, reputazione e traffico scalati, fino a 3 distributori danneggiati nell'Atto vandalico eccezionale, con nome e descrizione aggiornati.

## 0.17 - 2026-12-25

- **Restyling grafico classe AAA (issue #51):** design system condiviso con font **Manrope** (OFL), HUD e menu ridisegnati (card per cassa/previsione, giorno e reputazione, HUD a due righe in verticale, minimappa incorniciata, chip Dati), mappa con ombre a sud-est, cordoli e ponti rifiniti, riflessi sull'acqua, alba e crepuscolo, luci sensibili al blackout, pioggia con schizzi e meno dettagli a zoom ampio; pannelli e modali coerenti, grafico settimanale con asse zero e barre sfumate, Gazzetta a sezioni, fine partita più leggibile; marchio e fondale aggiornati, vignettatura e transizioni brevi, contrasto e target touch da 44 px; guida di stile aggiornata.
- **Musica di sottofondo (issue #52):** playlist di **4 brani originali da 5 minuti** (city pop, notte in città, ora di punta, domenica in piazza) che ruota a fine brano, volume **«Musica»** dedicato nel menu (default 50%) persistito nelle impostazioni, pausa quando l'app perde il focus e stop pulito all'uscita.
- **Percentuale di stato nella lista Distributori:** nella vista Rete → Distributori ogni macchina mostra ora un chip con la percentuale di **Stato** (verde ≥60%, arancio 30–59%, rosso <30%) e la spiegazione del rischio guasto nel tooltip.

## 0.16 - 2026-12-25

- **Eventi imprevisti fortunati e sfortunati (issue #49):** circa il 4% dei giorni (≈1 ogni 25) capita un imprevisto non annunciato: fortunato (post virale, omaggio del fornitore, rimborso comunale, articolo positivo) o sfortunato (atto vandalico, scorte deteriorate, furto in cassa, recensione negativa, lavori stradali). Deterministici da seme e giorno, non anticipati dalle previsioni; l'HUD e la Gazzetta «Oggi in città» li colorano in verde/rosso e in Contabilità compare la voce «Imprevisti».
- **Eventi della città e cicli economici (issue #31):** calendario deterministico (stesso seme e giorno → stessi eventi) con eventi giornalieri — ondata di calore, giorno di pioggia, concerto allo Stadio, esami all'Università, blackout serale, controllo igienico con multa, sciopero dei furgoni — e cicli di 7 giorni (boom, crisi, inflazione). Gli eventi sono annunciati il giorno prima nella Gazzetta e mostrati in HUD; durante il blackout le insegne restano spente, l'inflazione aumenta il costo delle scorte e i prezzi mostrati nel pannello seguono il costo effettivo.

## 0.15 - 2026-12-25

- **Gazzetta del giorno, advisor e pendenti (issue #30):** nuovo pulsante «Gazzetta» con badge delle decisioni pendenti; il riepilogo dell'ultimo giorno mostra incassi, spese, margine, cliente migliore e da migliorare, note e un consiglio contestuale (es. prezzo troppo alto), con l'elenco cliccabile delle cose da fare prima del turno (scadenze, guasti, scorte, magazzino) e le ultime notizie. Badge delle decisioni pendenti anche su «Avanza giorno».
- **Bacheca «Domanda della città» e indagine di mercato (issue #34):** nuova scheda Domanda nella vista Rete (barre per prodotto coperto/scoperto e dettaglio per luogo), chip «Dati» sulla mappa (Domanda / Scorte / Canoni / Usura) e indagine di mercato a pagamento (€40, valida 7 giorni) per svelare le stime dei lotti non ancora concessi (visibili gratis con reputazione alta).
- **Prestigio dei quartieri e bilancio settimanale (issue #35):** ogni quartiere ha un prestigio 0–100 (servizio, guasti, sold-out, prezzo) che modula il traffico fino a ±12%, visibile su mappa e nel pannello; la scheda Contabilità mostra il bilancio degli ultimi 7 giorni (fissi vs variabili) con un grafico a barre disegnato via codice.

## 0.14 - 2026-12-25

- **Nessun operatore senza furgone (issue #48):** il Capannone periferico ha ora 3 operatori (come i 3 furgoni); non si può assumere un operatore se non c'è un furgone libero e il modal della squadra spiega il motivo («Per assumere un altro operatore serve prima un furgone.»).
- **«Rinnova…» sempre visibile (issue #47):** nella vista Rete le concessioni scadute mostrano il pulsante «Rinnova…» in cima alla scheda (Panoramica, Concessioni e Distributori), fuori dagli elenchi con scroll e con sfondo d'accento ben visibile (prima sembrava nero), e compaiono per prime nell'elenco Concessioni; prima con molte locazioni il pulsante finiva sotto lo scroll.
- **Fine partita per bancarotta (issue #39):** quando la cassa resta a zero a fine giornata compare la schermata non chiudibile «Bancarotta — fine dell'impresa» con i dati dell'impresa (giorni, cassa, reputazione, concessioni, distributori, sede; incassi e spese totali con dettaglio per categoria, risultato, picco di cassa e valore residuo). Da lì si riparte con «Nuova partita» o si torna al menu; la partita fallita non prosegue. La bancarotta viene salvata e ricaricata correttamente.
- **Scheda «Contabilità» (issue #40):** nella vista Rete una nuova scheda riassume entrate e uscite dall'inizio della partita, con dettaglio per categoria (scorte, canoni, riparazioni, sede e stipendi, investimenti), risultato, cassa, picco e media giornaliera.
- **Lista «Distributori» (issue #36):** nella vista Rete una scheda elenca tutti i distributori con prodotto, scorte, stato a colpo d'occhio (attivo, scorte basse, guasto, vuoto, scadenza, in magazzino), margine e domanda; ordinamento per urgenza o per cliente e click diretto per aprire il distributore o il rinnovo.
- **Previsione del giorno e tooltip formule (issue #37):** accanto alla cassa compare il delta previsto per il giorno successivo (incassi stimati meno sede, canoni, consegne e riparazioni) con il dettaglio nel tooltip; domanda, potenziale e prezzo spiegano la formula nel tooltip.

## 0.13 - 2026-12-25

- **Trasferimento sede (issue #44):** da un lotto libero si può trasferire la sede in un'unica operazione pagando il conguaglio (prezzo della nuova sede − 70% di quella attuale; se il 70% supera il prezzo la differenza entra in cassa) e conservando furgoni, operatori, tecnici, magazzino e priorità di consegna; il vecchio lotto torna libero. Verso una sede più piccola il trasferimento è bloccato finché non si riduce l'eccedenza (il modal dice cosa vendere/congedare).
- **Altri elementi grafici per la città (issue #46):** arredo urbano (lampioni accesi di sera, strisce pedonali, frecce di corsia, pensiline con panchine e cestini, semafori animati, fioriere, cartelli senza testo e 3 tipi di alberi), vita in città (auto in transito in 5 colori e due sensi, biciclette, uccelli e farfalle, pozzanghere e schizzi nella pioggia), dettagli su tetti e parchi con laghetto, insegne luminose serali, parcheggio della sede con furgoni pari ai furgoni posseduti, dettagli dei distributori (scatole, indicatore di rifornimento, LED più evidente), icone HUD (€, giorno, reputazione), badge di stato e logo/sfondo del menu.
- **Vista Rete a schede (issue #43):** il riepilogo della rete si divide in schede (Panoramica con i numeri chiave colorati, Concessioni con il dettaglio per luogo e «Rinnova…», Sede con i costi fissi), con etichette più chiare e voci a zero omesse.
- **Tasto Indietro Android (issue #42):** il tasto Indietro/gesture non esce più dall'app a ogni pressione: annulla i popup di conferma, chiude il pannello o il modale aperto, dalle impostazioni torna al menu e in partita senza sovrapposizioni apre il menu di gioco; esce dall'app solo dal menu principale.
- **Passanti senza lampeggio (issue #41):** ogni passante mantiene la sua variante del foglio 4×2 (8 look distinti) invece di alternare due celle ogni frame (prima sembrava lampeggiare tra due colori d'abito).
- **Distributori più capienti (issue #38):** la scorta di ogni distributore passa da 40 a **80 unità** (una macchina piena dura ~4 giorni invece di ~2), con un tetto separato di **40 vendite al giorno** per macchina: vendite e incassi dei singoli giorni restano gli stessi. Il furgone delle consegne porta 160 unità (due macchine piene) e la prova strada usa gli stessi limiti. I salvataggi esistenti restano validi.

## 0.12 - 2026-12-25

- **Grafica flat moderno completata:** la città usa gli atlas moderni per edifici dei quartieri, lotti sede e tessuto urbano (`edifici_citta_moderno.png`, `edifici_quartiere_moderno.png`, `tessuto_quartieri_moderno.png`), i tasselli di superficie (`tiles_moderno.png`: erba, asfalto, marciapiede, acqua), la palette evoluta (terreno, strade, fiume, 24 quartieri, sedi), strade con marciapiedi e corsia, ombre morbide blu-notte e facciate sud più scure; il layer animato (LED, pop-up, acqua, folla, meteo) resta sopra. Gli SVG 8-bit precedenti restano nel repo come legacy.

## 0.11 - 2026-12-25

- **Nuovi asset città viva (creati e integrati):** LED di stato sui distributori (`assets/prototipi/led_stato.png`: attivo/scariche basse/guasto), popup fluttuante «+€» (`assets/ui/popup_plus_euro.png`) e acqua animata con riflessi in movimento (`assets/mappa/acqua_moderno.png`, 4 frame).
- **Città viva (issue #18):** LED di stato sui distributori (verde pulsante, giallo scorte basse, rosso lampeggiante con alone), pop-up fluttuanti «+€» sulle vendite del giorno, acqua animata a 4 frame con riflessi, ciclo giorno/notte con tinta serale e insegne illuminate, densità dei passanti legata al ritmo città (più gente nelle zone al picco), ombre di nuvole in movimento, pioggia deterministica in alcuni giorni e furgone decorativo alla fermata delle consegne (solo cosmetico).
- **Bancarotta (issue #20):** la cassa non può andare in negativo. Tutte le operazioni che riducono la cassa (acquisto distribore, rifornimento scorte, riparazione, canone di bando/accordo/rinnovo, sede, magazzino, furgoni/operatori) sono bloccate quando i fondi sono insufficienti; il giorno non applica i debiti (canoni/sede) se la cassa non bastano; se la cassa resta a zero la partita viene dichiarata bancarotta (is_bankrupt()).
- **Selettore distributore a pulsanti (issue #12, UX):** nel pannello del lotto, con più distributori installati, una fila di pulsanti (uno per macchina: prodotto e scorte, «GUASTO» in rosso se rotta, bordo d'accento su quello selezionato) sostituisce il dropdown: un clic seleziona lo slot, senza popup largo che usciva dal pannello a destra. Con più di 2 macchine i pulsanti si spezzano in file da 2; i testi di preferiti e scorte vanno a capo da soli, niente più sbordamenti laterali.
- **Installazione dal magazzino (issue #21/#22):** i distributori si installano sui lotti SOLO dal magazzino della sede — l'acquisto in cassa (€250) passa da Sede → «Magazzino distributori» e l'installazione non addebita nulla; il click sulla mappa apre il pannello del distributore invece di comprare in diretta. A magazzino vuoto il pannello lo spiega e rimanda alla sede. La rimozione dal lotto («Rimuovi distributore») riporta il distributore in magazzino — serve un posto libero nella sede — senza rimborso in cassa: la rivendita per cassa resta nel magazzino.
- **Bilanciamento apertura (issue #21):** il Garage centrale costa €180 e €9/giorno (prima €330 e €11/giorno): con la Stazione sola la cassa al giorno 30 torna sopra il capitale iniziale (€1.256 > €1.200) anche pagando sede e distributore al magazzino.
- **Modali più piccoli e leggibili (issue #23):** titoli, testi e pulsanti dei modali più compatti (titoli 16 px, corpo 13 px, dettagli 12 px, CTA 15 px), regola dell'asta e avviso di rinnovo accorciati su una riga, niente testo ridondante: ogni modale resta entro 500×490 senza testo che esce dai bordi.
- **Modali mobile leggibili (issue #27):** in verticale i modali non forzano più tutti i testi a 15 px: restano le dimensioni del desktop (titolo 16 px, corpo 13, dettagli 12, CTA 15; minimo pulsanti 14) con aree touch da 44 px e separazioni più strette nella scheda mobile.
- **Guasti legati all'usura (issue #24):** il rischio di guasto cresce con il consumo del distributore: nullo sopra il 50% di condizione, poi sale linearmente fino al 30% a condizione 0 (15% al 25%, come prima sotto soglia). Il sorteggio resta deterministico per giorno e locazione (salvataggi e simulazioni riproducibili); nel pannello l'avviso «Usura elevata: rischio guasto» compare sotto il 50%.
- **Tecnico per le riparazioni (issue #25):** i guasti restano da riparare a mano dal pannello (€40); dalla Sede → Squadra si assume un tecnico (€40 + €18/giorno; posti: 1 Garage, 2 Deposito, 3 Capannone) che a fine giornata ripara automaticamente una macchina guasta al giorno (€40 a riparazione, solo con fondi sufficienti). Assunzione e licenziamento dalla Sede; lo stato è nel salvataggio; il distributore riparato torna operativo dal giorno dopo.
- **Mappa più alta (issue #26):** la città espansa cresce in verticale da 128×80 a **128×104** tile (2048×1664 px, +30%): le fasce urbane di bordo passano da 18 a 30 tile (più respiro a nord e sud), fiume e viali si spostano di conseguenza; i 24 quartieri e i 3 lotti sede restano gli stessi per id (stesse colonne e larghezze: pad e slot invariati) e i salvataggi esistenti restano caricabili.

## 0.10 - 2026-12-24

- **Rinnovo più chiaro:** dalla vista Rete e dal pannello del distributore c'è un pulsante per aprire il rinnovo di una concessione scaduta, con il costo indicato; resta possibile anche toccare il lotto rosso sulla mappa.
- **Avvisi del distributore al posto giusto:** «Scorte basse», «Vuoto» e «Guasto» compaiono sul bordo del lotto del distributore, senza finire sopra il lotto vicino.
- **Modali più compatti:** meno testo e niente riquadri scorrevoli annidati; i pannelli restano leggibili in una schermata.
- **Gestione libera:** rimossa per ora la modalità carriera (pulsante Obiettivi, schermata finale e blocchi dell'avanzamento giorno); la partita continua sempre e i vecchi salvataggi restano caricabili.
- **Icone della barra in alto:** cassa, giorno e reputazione hanno icone disegnate (moneta, calendario, stella) visibili anche senza font emoji; la reputazione mostra un suggerimento al passaggio del mouse.
- **Niente più simboli mancanti nei testi:** sostituite le emoji e i simboli assenti dal font di Godot (dado seme → «Casuale», «Avanza giorno ▶» → «Avanza giorno »», chiusura «✕» → «×», titoli modali senza 🏛/🤝/⚠, «🔄 Rinnova» → «Rinnova»): su web e sistemi senza font emoji non restano più spazi vuoti. Lo stesso vale per i prefissi emoji dei registri eventi (log di consegna, rinnovo, scadenze).
- **Slot multipli sulla mappa:** i lotti che possono ospitare più distributori mostrano anche gli slot vuoti («piazza qui») accanto alle macchine installate; l'avviso del lotto — guasto, vuoto o scorte basse — è unico e aggregato per cliente, con priorità al problema più grave.
- **Tasto «Sede»:** accanto ai controlli della minimappa, riporta la visuale sulla tua sede acquistata; appare solo quando possiedi una sede.
- **Link «Codice su GitHub»:** nel menu principale, in basso a sinistra, apre la pagina della repo del progetto.
- **Distributori multipli per cliente (core):** ogni locazione accetta fino a `max_machines` (espliciti in GameData); acquisto (€250) o rimozione con rimborso; consegne una sosta per cliente con righe per macchina; domanda per prodotto con bacino condiviso quando più macchine dello stesso prodotto; snapshot con `machines` (alias legacy compatibile).
- **UI pannello multi-distributore:** il pannello del lotto mostra il potenziale, k/max, la selezione macchina (prodotto, scorte, stato), le stime domanda per prodotto (coperti/non coperti), installazione (€250 o dal magazzino) e rimozione con rimborso; bando/accordo con max distribori; magazzino e Rete aggiornati.

## 0.9 - 2026-12-24

- **Salvataggio manuale:** salva una copia separata dall’autosalvataggio e ricaricala dal menu con conferma. La copia manuale resta disponibile anche se inizi una nuova partita.
- **Quartieri riconoscibili dall’alto:** case e giardini a ovest, negozi con vetrine e marciapiedi al centro, capannoni con baie di carico nel sud-est. Le piazze verdi separano le zone.
- **Testi web leggibili su mobile:** l’interfaccia usa la dimensione logica dello schermo anche sui display 2×/3×. I modali mantengono caratteri e pulsanti della dimensione prevista.
- **Menu più semplice:** rimossa la prova del giro di consegne. Le consegne della partita si gestiscono dalla sede; il simulatore stradale resta uno strumento interno.
- **Impostazioni audio:** i volumi sono in una schermata dedicata, disponibile anche dal menu durante la partita.

## 0.8.5 - 2026-12-23

- **Navigazione e UI mobile:** pizzica o usa +/− per ingrandire; la minimappa mostra la vista e permette di spostarla. Testi più grandi, schede scorrevoli a quasi tutta altezza e pulsanti mappa adatti al tocco.

## 0.8.4 - 2026-12-23

- **Grafica della città:** edifici compatti visti dall’alto, sulla griglia, con tetti riconoscibili, piazze alberate e insegne più leggibili.
- **Più concessioni nella stessa città:** gli isolati sono suddivisi in lotti più piccoli e cliccabili; sulla mappa 128×80 ci sono 24 strutture servibili invece di 12.
- **Priorità di consegna:** assegna una priorità ai distributori e verifica in sede cosa è stato consegnato e perché alcune macchine sono rimaste senza rifornimento.
- **Magazzino della sede:** compra distributori in anticipo e installali nei contratti attivi senza pagare due volte.
- **Budget iniziale di €1.200:** puoi avviare subito una squadra e servire il primo distributore, con un margine per gli imprevisti.

## 0.8.3 - 2026-12-23

- **Squadre di consegna:** compra i furgoni e assumi gli operatori nel limite dei posti in sede. Controlla copertura, scorte previste e spese giornaliere senza pianificare itinerari.

## 0.8.2 - 2026-12-23

- **Edifici più piccoli sulla mappa:** i tetti occupano meno di un terzo del terreno; sedi e strutture lasciano visibile il cortile, senza ridurre l'area cliccabile.

- **Consegne automatiche collegate alla mappa:** con una sede acquistata, ogni mattina un giro parte dal tuo deposito, percorre le strade reali della città e rifornisce i distributori attivi nei limiti della capienza dei veicoli. Scorte e carburante entrano nel bilancio della giornata.

## 0.8.1 - 2026-12-23

- **Isolati e lotti più piccoli:** le strutture occupano lotti compatti, separati da edifici decorativi e aree non edificate.
- **Prima sede acquistabile:** tre lotti con prezzi, mantenimento e spazi diversi. In questa versione i rifornimenti erano ancora manuali.

## 0.8.0 - 2026-12-23

- **Città 128×80:** 12 strutture servibili, quartieri riconoscibili, un fiume e due ponti. Edifici e strade sono separati dai livelli animati.
- **Giornata in modalità Auto:** quattro fasce orarie, traffico visivo e zone di maggiore passaggio; puoi mettere in pausa e riprendere dalla stessa ora. Le vendite e i canoni si contabilizzano ancora a fine giornata.
- **Nuove opportunità commerciali:** Supermercato, Stadio, Università, Fabbrica, Centro commerciale e Autostazione offrono profili di domanda feriali e festivi diversi.
- **Laboratorio consegne:** un furgone sceglie in automatico il giro, con priorità facoltativa, anteprima, movimento a schermo e riepilogo. È separato dalla carriera; non modifica il salvataggio.
- **Simulatore headless:** puoi eseguire e confrontare scenari da JSON senza aprire una finestra.

## 0.7.0 - 2026-12-23

### Correzioni

- **Smartphone verticale: interfaccia interamente leggibile.** La vista portrait non riduce più l'intera UI a ~39% (testi di 5–8 px): a schermo verticale l'interfaccia si renderizza a dimensione reale, con HUD compatto e pannelli leggibili.
- **Mappa a schermo intero in verticale**: la mappa riempie lo schermo (zoom «cover» con trascinamento/pan), eliminando la banda centrale con grandi vuoti sopra e sotto.
- **Card del menu centrata**: era agganciata al bordo sinistro e, su smartphone verticale, tagliata dal margine.
- **La hint del primo giorno non collide più con le etichette dei quartieri**: sta su una banda scura propria, subito sotto la barra superiore, leggibile su qualsiasi fondale.
- **I pannelli dei bandi e dei rinnovi sono opachi**: la mappa non trapassa più dietro il testo; il fondale è più scuro e omogeneo.
- **Testi secondari leggibili (criteri WCAG AA)**: «Seme: …», le descrizioni dei pannelli e i pulsanti disabilitati passano da grigi quasi invisibili a un grigio con contrasto sufficiente, mantenendo la gerarchia visiva.

### Modifiche

- **Target touch ≥44 px in verticale**: i pulsanti della card del menu e le azioni dei pannelli/modali si premono comodamente col dito.
- **Top bar su smartphone verticale su due righe**: status in alto, azioni («Avanza giorno», Rete, Obiettivi, Menu) sotto — nessuna azione tagliata o fuori schermo, come non accadeva prima su desktop.
- **«Avanza giorno» in evidenza come azione principale del turno**, con accento cromatico; le azioni secondarie (Rete, Obiettivi, Menu) hanno un contorno più tenue.
- **I distributori in mappa mostrano l'identità del prodotto**: un chip colorato per prodotto permette di distinguere le macchine a colpo d'occhio.
- **Texture dei quartieri più calma**: il pattern delle finestre non scintilla più e non compete con le etichette; i bordi dei lotti restano i separatori principali.
- **Modal di rinnovo: «Rinuncia» e «Chiudi» diventano pulsanti reali** su riga propria, con stile coerente al tema.

## 0.6.0 — 2026-12-23

### Aggiunte

- **Asta a offerta libera nei bandi pubblici**: non più offerta automatica pari a quella del concorrente. Un range indicativo mostra l'andata del rivale; trascini lo slider per stabilire la tua offerta giornaliera. Vinci se la tua offerta è almeno quella del concorrente e **paghi la tua offerta** (primo prezzo): offrire meno rischia di perdere il bando.
- **Stima di domanda** nei pannelli di bando e accordo: per ogni prodotto preferito del luogo, vendite giornaliere e incassi lordi previsti con una macchina nuova al prezzo di listino, per scegliere la location con consapevolezza.
- **Seme di partita selezionabile dal menu**: campo opzionale (con il dado 🎲 per un seme a caso) per una nuova partita con città riproducibile; campo vuoto o non numerico = seme casuale.
- **Mappa a schermo intero su mobile verticale**: su smartphone in portrait la mappa riempie la larghezza dello schermo, l'HUD si compacta e pannelli e menu si adattano alla dimensione reale del display (anche al resize della finestra desktop).
- **Tasto ESC** chiude il pannello di dettaglio o la finestra del luogo (il riepilogo finale di carriera no, per scegliere con calma «Continua» o «Torna al menu»).

### Modifiche

- **Reputazione più raggiungibile**: una macchina che va a sold-out vale +0,6 (prima +0,3) e una giornata senza vendite costa −0,25 (prima −0,5). Raggiungere la reputazione 55 degli obiettivi non è più un muro per chi gestisce bene le scorte.
- Le preferenze dei volumi si salvano una sola volta al rilascio dello slider, invece di riscrivere il file a ogni tick del trascinamento.
- Corretto: un rilascio del mouse arrivato da solo sulla mappa (per esempio subito dopo «Compra scorte») poteva aprire la finestra indesiderata del quartiere sotto il cursore.

## 0.5.0 — 2026-12-22

### Aggiunte

- Ogni nuova partita ha un **seme** proprio, mostrato in alto nell'HUD: da esso dipende la forma della città — strade e lotti dei quartieri cambiano da partita in partita, i sei luoghi restano gli stessi.
- Il seme viene salvato con la partita e ripristinato al caricamento: si ritrova sempre la stessa città. Le partite salvate con una versione precedente si caricano con la mappa predefinita.
- **Suoni di gioco**: gli incassi del giorno hanno il tintinnio delle monete, il rifornimento della macchina ha il suo suono e i guasti vengono segnalati con un allarme. Tre slider nel menu (Monete, Erogazione, Guasti) ne regolano il volume e le preferenze restano salvate tra una partita e l'altra.

### Modifiche

- I distributori sulla mappa mostrano lo stato già dal colore del corpo: rosso quando funzionano, ocra quando sono vuoti, grigio spento con la X quando sono guasti. Gli stati si leggono a colpo d'occhio anche da lontano, oltre al badge di testo.

## 0.4.1 — 2026-12-22

### Aggiunte

- Pannello del distributore ridisegnato in sezioni (prodotto, scorte, prezzo, stato): **Compra scorte** mostra unità mancanti e costo totale e spiega quando l'acquisto non è possibile (scorte piene, macchina rotta, fondi insufficienti).
- Cambiare prodotto con scorte a bordo chiede conferma («Cambia e svuota» / «Mantieni prodotto»), così le unità residue non si perdono per un clic accidentale.

### Modifiche

- Sulla mappa si distinguono meglio gli slot liberi e i distributori, con badge di avviso per macchinari vuoti, con scorte basse o guasti.
- Lucchetti e avvisi di concessione sulla mappa non dipendono più dal font delle emoji: i glifi sono disegnati nel codice.

## 0.4.0 — 2026-12-22

### Aggiunte

- Obiettivi d’impresa: tre distributori operativi, almeno €80 di margine nei sette giorni precedenti e reputazione 55, mantenuti per tre giorni consecutivi.
- Riepilogo di vittoria o sconfitta, con possibilità di continuare in gestione libera dopo la vittoria.
- Il progresso della carriera e l’esito vengono salvati automaticamente, con compatibilità per le partite precedenti.

## 0.3.0 — 2026-12-22

### Aggiunte

- Il selettore del distributore mostra un’icona diversa per ogni prodotto.
- Vista **Rete** con margini di cassa, costi operativi e avvisi per scorte, guasti e rinnovi.

### Modifiche

- La Palestra offre un accordo iniziale da €210: ora è un’alternativa alla Stazione anche per il primo distributore.

## 0.2.1 — 2026-12-22

### Correzioni

- I clic sulla Stazione e sugli altri quartieri raggiungono di nuovo la mappa attraverso le parti non interattive dell’interfaccia.
- I test di interfaccia, concessioni e salvataggio vengono eseguiti prima di pubblicare la build web.

## 0.2.0 — 2026-12-22

### Aggiunte

- Menu **Nuova partita / Continua** e salvataggio automatico di concessioni, distributori e progressi.
- Guida alla prima partita: dalla concessione al primo giorno di vendite.
- Riepilogo giornaliero con incassi, canoni, variazione della cassa e motivi delle vendite mancate.
- Versione del gioco con data e ora della build in basso a destra, aggiornata automaticamente per ogni export pubblicato sul web.
- Mappa cittadina più grande e passanti che camminano soltanto sulle strade.
- Distributori con tre stati visivi, insegne per i quartieri e passanti animati sulla mappa.

## 0.1.0 — 2026-12-22

### Aggiunte

- Mappa cittadina 8-bit con quartieri e slot per distributori, esplorabile con trascinamento e zoom.
- Acquisto e gestione dei distributori: scelta del prodotto, prezzo, rifornimento e riparazione.
- Simulazione giornaliera di vendite, incassi, canoni e usura, con registro degli eventi.
- Bandi pubblici con offerte sul canone e requisiti di reputazione, e accordi diretti per i luoghi privati.
- Preferenze di prodotto per ogni luogo, con un bonus alla domanda per i prodotti preferiti.
- Scadenza delle concessioni e 7 giorni di grazia per rinnovarle prima di perdere il luogo e il distributore.
- Versione web giocabile su GitHub Pages.

### Correzioni

- Incassi e canoni restano attivi per tutto il giorno di scadenza. Dal giorno successivo sono sospesi e l’interfaccia indica l’ultimo giorno utile per il rinnovo.
