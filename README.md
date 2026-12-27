# Vending Tycoon 🥤

Gioco gestionale sui distributori automatici in **Godot 4.8**, con mappa top-down in grafica flat premium, sprite originali e interfaccia in italiano.

[Changelog](CHANGELOG.md) · Novità e correzioni del gioco.

## ▶️ Giocare (Windows)

Il progetto è **autonomo**: il motore non sta su GitHub (>100MB), quindi al primo uso va scaricato.

1. Doppio click su `setup.bat` — scarica e verifica Godot 4.8 (SHA256), serve una sola volta
2. Doppio click su `play.bat` — avvia il gioco

Per aprire il progetto nell'editor: `edit.bat`.

## 🌐 Versione web

**https://lenny76.github.io/vending-tycoon/**

La build web è automatica: a ogni push su `main`, GitHub Actions esporta il gioco in HTML5/WebAssembly e lo pubblica su GitHub Pages (`.github/workflows/deploy-web.yml`).

## 🎮 Gameplay (prototipo)

- Dal menu scegli **Nuova partita** o **Continua**: il gioco salva automaticamente i progressi. Sul web, il salvataggio resta nel browser in cui hai giocato.
- **Menu → Salva partita** conserva una copia manuale separata. **Carica salvataggio** riprende quella copia dopo conferma; **Continua** usa l’autosalvataggio.
- **Impostazioni** raccoglie i volumi degli effetti. È accessibile anche durante la partita da **Menu → Impostazioni**.
- Le nuove partite si svolgono nella città **192×232** (world v3: 7 fasce orizzontali, **72 locazioni**, **12 lotti sede**, 3 ponti); i salvataggi precedenti restano sulla loro mappa. Le locazioni hanno ritmi settimanali diversi: il Mercato ha più passaggio nel fine settimana, Università e Fabbrica nei feriali.
- I **lotti edificabili** hanno un contorno tratteggiato. Clicca su uno per confrontare prezzo, mantenimento e posti per furgoni e operatori. Puoi acquistare una sede alla volta e rivenderla. Solo le coppie furgone–operatore riforniscono automaticamente i distributori.
- La prima partita ti guida dalla concessione al primo giorno di vendite.
- Click su un quartiere bloccato → **bando** (luoghi pubblici: asta a offerta libera — stabilisci tu il canone giornaliero e lo paghi se vinci — con requisiti di reputazione) o **accordo diretto** (luoghi privati: patto una tantum)
- **Magazzino distributori:** dalla tua **Sede** compri i distributori pronti (€250, posti limitati dal lotto sede), li vendi (+€175) o li installi sulle concessioni attive.
- Click su uno slot libero → installa un distributore dal magazzino (l'acquisto si fa nella Sede)
- **Più distributori per cliente:** ogni locazione accetta fino a un massimo (campo `max_machines`); il pannello mostra la domanda stimata per prodotto (con prodotti non coperti evidenziati), l'elenco delle macchine con slot, e permette di aggiungere (solo dal magazzino) e rimuovere (torna in magazzino, serve un posto libero nella sede; niente rimborso in cassa) distributori; consegne: una sosta per cliente con righe per macchina.
- Click su un distributore → scegli il **Prodotto** e premi **Compra scorte** per acquistare e caricare le unità mancanti. Lo stesso pannello permette di riparare la macchina e modificare il prezzo di vendita.
- **Le concessioni scadono**: hai 7 giorni di grazia per rinnovarle, poi perdi locazione e distributore. Per rinnovare tocca il **lotto rosso con ⚠** sulla mappa, oppure usa **Rinnova…** nella vista Rete o **Rinnova concessione…** nel pannello del distributore.
- **Preferenze**: ogni luogo gradisce certi prodotti (+25% domanda) — scegli con cura
- **Avanza giorno** → incassi, canoni, variazione della cassa e motivi delle vendite mancate. **Auto** fa scorrere una giornata ogni 20 secondi: l'orologio attraversa quattro fasce e sulla mappa cambiano il traffico visivo e le zone più frequentate. Le vendite e i canoni si contabilizzano alla fine del giorno. I pannelli sospendono l'orologio; **Pausa**, il menu o il cambio di finestra fermano l'avanzamento. La partita non avanza a gioco chiuso.
- **Rete** → margini di cassa degli ultimi sette giorni e avvisi su scorte, guasti e rinnovi.
- La partita è in **gestione libera**: non ci sono obiettivi né schermate di fine partita, si continua finché vuoi.
- Trascina = sposta la mappa · rotellina = zoom · il tasto **Sede** riporta la visuale sulla tua sede · su mobile verticale la mappa va a schermo intero

## Simulatore di consegne senza finestra

In PowerShell, dalla cartella del gioco:

```powershell
.\godot\Godot.exe --headless --path . --script tools/simula_consegne.gd -- --scenario tools/scenari/giro_con_supermercato.json --baseline demo --output rapporto.json
```

Senza `--scenario` si usa uno scenario dimostrativo. `--baseline demo` (o il percorso di un secondo scenario) confronta costi, tempo di rientro e vendite perse sui clienti comuni. `--output` scrive JSON puro; se omesso il rapporto è stampato dopo l'intestazione di Godot.

Lo scenario indica il nodo sede (`depot`), il carico iniziale del furgone, gli orari in minuti dalla mezzanotte, la rete bidirezionale (`[nodoA, nodoB, minuti, km]`) e i clienti: nodo, scorte iniziali, prezzo e domanda a ogni quarto d'ora, con un picco facoltativo. Tempi e chilometri sono separati: puoi provare un ponte più lento senza cambiare la distanza. Il giro privilegia le vendite recuperabili per minuto di viaggio e scarico, compatibilmente con carico e rientro. Il saldo è quello del singolo giro, senza canoni o stipendi. Lo strumento non altera i salvataggi.

## 📁 Struttura

```
src/
  Main.gd / Main.tscn    menu, guida, HUD, registro eventi e pannelli
  core/GameData.gd       prodotti, locazioni e parametri di bilanciamento
  core/GameState.gd      economia e stato di gioco (autoload "Game")
  core/SaveSystem.gd     salvataggio versionato e recupero da backup
  map/MapData.gd         layout città, palette, quartieri, slot
  map/CityMap.gd         renderer mappa + input (pan/zoom/click, cittadini)
assets/                  sprite di gioco e sorgenti ArtCraft modificabili
tools/fetch_engine.ps1   download e verifica del motore Godot 4.8
tools/test_*.gd          test headless (interfaccia, concessioni, salvataggio, economia, layout, audio, mappa, diagnostica)
```

Per eseguire tutti i test headless: `powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1` (oppure singolarmente con `godot --headless --path . --script tools/test_<nome>.gd`). La riga finale «=== Fine test: 0 fallimenti ===» e il codice di uscita 0 indicano successo.

## 🗺️ Roadmap

**Stato attuale: v0.33.** La città (192×232, **72 locazioni** e **12 lotti sede**) nel mondo v4 ha una **mappa procedurale per seme**: ogni nuova partita dispone le locazioni su fronti stradali orizzontali e verticali tra strade locali, vicoli, blocchi, fiume con posizione/spessore variabili e 2–3 ponti, senza più righe fisse; i salvataggi v1/v2/v3 restano sulle loro mappe (v3 a geometria fissa). La città usa la grafica **flat moderno con profondità** ed è più viva: arredo urbano (lampioni accesi di sera, strisce pedonali, frecce, semafori animati, pensiline, panchine, aiuole e alberi vari), auto e biciclette in transito, uccelli e farfalle, pioggia con pozzanghere, dettagli sui tetti e parchi con laghetto, insegne luminose serali, parcheggio della sede con tanti furgoni quanti quelli posseduti, dettagli dei distributori, icone HUD e menu con logo e sfondo urbano. I distributori tengono 80 unità con un tetto di 40 vendite al giorno e i furgoni portano 160 unità. La vista Rete è a schede: **Panoramica** con i numeri chiave, **Concessioni**, **Sede**, **Distributori** (elenco con stato, urgenza e salto diretto al lotto), **Contabilità** (entrate e uscite dall'inizio della partita, con il bilancio degli ultimi 7 giorni e grafico) e **Domanda** (potenziale coperto/scoperto per prodotto e luogo, con indagine di mercato a pagamento per svelare i lotti non ancora concessi); i pulsanti «Rinnova…» delle concessioni scadute sono sempre in cima. La **Gazzetta** (pulsante con badge delle decisioni pendenti, anch'esso su «Avanza giorno») riassume l'ultimo giorno con consiglio contestuale e cose da fare cliccabili. Accanto alla cassa c'è la previsione del giorno successivo, con il dettaglio e le formule nei tooltip. Ogni quartiere ha un **prestigio** che modula il traffico (±12%) e si vede su mappa e nel pannello; i chip «Dati» accendono gli overlay Domanda / Scorte / Canoni / Usura / Rete (raggio e copertura delle sedi). La città vive anche con **eventi e cicli economici** deterministici (ondata di calore, giorno di pioggia, concerto allo Stadio, esami all'Università, blackout serale con insegne spente, controllo igienico, sciopero dei furgoni; boom, crisi e inflazione a blocchi di 7 giorni), annunciati il giorno prima in Gazzetta e HUD, e con rari **imprevisti** fortunati o sfortunati (≈1% dei giorni, ≈1 ogni 100 e mai ravvicinati, con magnitudine Minore/Maggiore/Eccezionale legata alla rarità) mostrati in verde/rosso e contati in Contabilità. La grafica è stata rifinita in chiave **classe AAA**: design system e font Manrope, HUD e menu ridisegnati, mappa con ombre, riflessi e crepuscolo, pannelli e grafici coerenti; atlanti premium per edifici, sedi e prodotti, distributori distinti in **3 tipi** (caffè, snack, bibite), cittadini animati e veicoli premium, splash screen e icona app, menu principale con sfondo premium, pop-up/particelle animate, 8 archetipi di cittadini e veicoli estesi (scooter, taxi, bus, camion), ciclo giorno/notte cinematografico, effetti meteo/eventi e icone HUD premium, transizioni fluide; la colonna sonora è una playlist di **4 brani originali da 5 minuti** con volume «Musica» dedicato e interruttori per disattivare musica ed effetti. Le **sedi sono multiple** (12 lotti 10×6, acquisto senza limiti) e salgono di **livello 1–6** con upgrade a pagamento (più furgoni, operatori, tecnici, magazzino e raggio 25→50 tile); la **distanza stradale** conta con efficienza a fasce 100/85/70/55% e costo di trasporto per fermata (voce «Trasporti» in Contabilità, bilancio e previsione), risorse per sede, spostamento gratuito tra sedi e grafiche diverse per ogni livello. Alla bancarotta una schermata non chiudibile riassume l'impresa (incassi, spese, risultato, picco, valore residuo) e permette di ripartire con una nuova partita. Dalla sede si può trasferire il lotto pagando il conguaglio (prezzo nuovo − 70% del vecchio) senza vendere furgoni, operatori, tecnici e magazzino; il Capannone periferico ha 3 operatori come i furgoni e non si assume un operatore senza un furgone libero. Il resto: LED di stato, pop-up delle vendite, acqua animata, ciclo giorno/notte, folla a ritmo, nuvole e pioggia; ogni locazione può avere più distributori, installati solo dal magazzino della sede (acquisto €250, rimozione che torna in magazzino), con guasti legati all'usura e un tecnico che ripara automaticamente; dalla sede si compongono le squadre e si consulta il consuntivo delle consegne. La minimappa sposta l'inquadratura, con pulsanti +/−, rotellina o gesto a due dita per zoomare; il tasto Indietro Android torna indietro nell'interfaccia invece di uscire. In verticale le schede occupano quasi tutta l'altezza disponibile e i modali restano leggibili anche su mobile. I salvataggi della città 64×40 conservano il layout originale.

**Obiettivo v1.0:** una partita completa su Windows e web, in cui il giocatore parte con una sola macchina, costruisce una rete redditizia e raggiunge un traguardo chiaro. Durata di riferimento: 45–90 minuti, da confermare con i playtest.

| Tappa | Cosa sviluppare | Quando è pronta |
|---|---|---|
| **v0.2.1 · Stabilità** | Aggiungere un test del percorso reale da «Nuova partita» al clic sulla Stazione; eseguire i test di concessioni e salvataggio in CI prima dell’export; controllare la ripresa di una partita esistente. | I test bloccano un deploy difettoso. Su Windows e web si apre il bando dalla mappa e si riprende un salvataggio v0.2.0. |
| **v0.3.0 · Economia ed espansione** | Misurare i primi 30 giorni per quartiere, prezzo e prodotto; dare almeno due aperture credibili; aggiungere una vista rete con margini per macchina e avvisi per scorte, guasti e rinnovi. Definire come gestire una cassa che non consente più di operare. | Due strategie iniziali consentono di arrivare alla seconda macchina; il giocatore capisce dove guadagna e quanto gli costa espandersi o rinnovare. |
| **v0.4.0 · Partita con un finale** | Aggiungere obiettivi progressivi, una vittoria basata su rete attiva, redditività e reputazione, un esito chiaro quando l’impresa non è più recuperabile e un riepilogo finale. Permettere di continuare dopo la vittoria. | Si può concludere una partita sulla mappa attuale senza istruzioni esterne; obiettivi e finale restano coerenti dopo il caricamento. |
| **v0.4.1 · Acquisto scorte e leggibilità** | Rendere riconoscibili quantità, prezzi e motivi di blocco nel pannello del distributore; mostrare sulla mappa quali macchine richiedono attenzione. | Si capisce come scegliere un prodotto e comprare scorte senza aiuto esterno. |
| **v0.5.0 · Varietà e audio** | Aggiungere layout alternativi selezionati da un seed salvato, suoni di monete, erogazione e guasti e controlli di volume. Rifinire gli sprite dove lo stato non si legge a colpo d'occhio. | Lo stesso seed viene ripristinato dopo il caricamento, i layout offrono opportunità diverse e ogni layout ha almeno una partenza sostenibile. |
| **v0.6.0 · Loop vero** | Asta a offerta libera nei bandi con range indicativo e pagamento first-price; stima di domanda per i prodotti preferiti; seme selezionabile dal menu; mappa a schermo intero su mobile verticale; reputazione più raggiungibile. | Il giocatore sceglie l'offerta capendo il rischio e la stima domanda aiuta a scegliere la location; su smartphone in portrait la mappa riempie lo schermo. |
| **v0.7.0 · Leggibilità e mobile** | Audit grafico sistematico: interfaccia portrait a dimensione reale (scala 1:1), mappa verticale a schermo intero con pan, menu e modal centrati e opachi, testi secondari WCAG AA, target touch ≥44 px in verticale, identità prodotto sui distributori e texture dei quartieri calmata. | Su smartphone in portrait l'interfaccia è leggibile e la mappa riempie lo schermo; su desktop menu e pannelli sono centrati e opachi. |
| **v0.8 · Città espansa** | Mappa 128×80, 12 strutture, transito per giorno della settimana e avanzamento automatico opzionale. | La nuova mappa è navigabile e ogni struttura è servibile; i salvataggi della città 64×40 conservano il layout. |
| **v0.9 · Salvataggi e leggibilità** | Copia manuale separata, menu Impostazioni, correzione della scala Web e quartieri riconoscibili. | Si può riprendere una copia manuale senza che l’autosalvataggio la sovrascriva; i modali restano leggibili a densità 3×. |
| **v0.10 e successive · Crescita della sede** | Valutare trasferimento della sede e manutenzione della flotta senza reintrodurre la gestione degli itinerari. | Si può aumentare la capacità mantenendo la squadra e capire quanto costa un fermo. |
| **v1.0 · Flotta e rilascio** | Autisti, più mezzi, contabilità completa, finale e playtest su Windows e web. | Sono sostenibili sia una rete centrale compatta sia una rete con deposito periferico. |

**Aperture:** si parte con €1.200 e reputazione 50. Il budget copre Garage centrale (€180), furgone (€180), operatore (€25), patto della Palestra (€210) e un distributore al magazzino (€250): restano €355 prima delle vendite (€318 dopo scorte e costi del primo giorno, senza incassi). Puoi anche partire manualmente e investire nella sede più avanti.
