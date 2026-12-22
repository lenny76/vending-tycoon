# Changelog

Le novità e le correzioni rilevanti per chi gioca vengono raccolte sotto **In sviluppo** fino al prossimo rilascio. Al rilascio, le voci passano in una sezione con numero di versione e data.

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
