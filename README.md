# Vending Tycoon 🥤

Gioco gestionale sui distributori automatici in **Godot 4.8**, con mappa top-down in stile 8-bit, sprite originali e interfaccia in italiano.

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
- La prima partita ti guida dalla concessione al primo giorno di vendite.
- Click su un quartiere bloccato → **bando** (luoghi pubblici: asta a offerta libera — stabilisci tu il canone giornaliero e lo paghi se vinci — con requisiti di reputazione) o **accordo diretto** (luoghi privati: patto una tantum)
- Click su uno slot libero → compra un distributore (€250)
- Click su un distributore → scegli il **Prodotto** e premi **Compra scorte** per acquistare e caricare le unità mancanti. Lo stesso pannello permette di riparare la macchina e modificare il prezzo di vendita.
- **Le concessioni scadono**: hai 7 giorni di grazia per rinnovarle, poi perdi locazione e distributore
- **Preferenze**: ogni luogo gradisce certi prodotti (+25% domanda) — scegli con cura
- "Avanza giorno" → incassi, canoni, variazione della cassa e motivi delle vendite mancate
- **Rete** → margini di cassa degli ultimi sette giorni e avvisi su scorte, guasti e rinnovi.
- **Obiettivi** → vinci mantenendo per tre giorni consecutivi almeno tre distributori operativi, €80 di margine negli ultimi sette giorni e reputazione 55. Dopo la vittoria puoi continuare in gestione libera.
- Trascina = sposta la mappa · rotellina = zoom · su mobile verticale la mappa va a schermo intero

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
tools/test_*.gd          test headless per interfaccia, concessioni, salvataggio, economia, carriera, layout e audio
```

## 🗺️ Roadmap

**Stato attuale: v0.7.0.** La città ha sei quartieri su una mappa 64×40 generata dal seme di partita: ogni nuova partita offre un'urbana diversa (strade e lotti variano, i luoghi restano gli stessi), con suoni e volumi regolabili. I bandi pubblici sono aste a offerta libera (offri tu il canone e lo paghi se vinci), i pannelli mostrano la stima di domanda dei prodotti preferiti e il seme si può scegliere dal menu. Su mobile verticale l'interfaccia è leggibile a dimensione reale, la top bar si dispone su due righe (nessuna azione fuori schermo) e la mappa va a schermo intero (zoom + pan). L'audit grafico della v0.7.0 ha centrato menu e pannelli, reso i modal opachi, alzato il contrasto dei testi secondari e dato ai distributori in mappa l'identità del prodotto. Si può partire dalla Stazione o dalla Palestra e giocare fino al finale, con progressi e risultati salvati automaticamente. I test precedono la pubblicazione web.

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
| **v0.9.0 → v1.0 · Beta e rilascio** | Playtest con persone nuove; rifinire bilanciamento, leggibilità e comportamento su finestre piccole; verificare upgrade dei salvataggi e build finali. | Nuovi giocatori completano una partita senza assistenza; le build Windows e web non hanno difetti noti che bloccano la partita o fanno perdere i progressi. |

**Aperture:** si parte con €600 e reputazione 50. La Stazione offre più passaggio ma richiede il canone giornaliero; la Palestra costa €210 una tantum, più macchina e scorte. La vista Rete distingue gli incassi dal margine dopo scorte, canoni e riparazioni.
