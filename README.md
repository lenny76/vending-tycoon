# Vending Tycoon 🥤

Gioco tycoon/management su distributori automatici — prototipo in **Godot 4.8**: mappa top-down in stile 8-bit disegnata interamente via codice (nessun asset esterno), UI in italiano.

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
- Click su un quartiere bloccato → **bando** (luoghi pubblici: asta del canone giornaliero, requisiti di reputazione) o **accordo diretto** (luoghi privati: patto una tantum)
- Click su uno slot libero → compra un distributore (€250)
- Click su un distributore → pannello dettaglio (rifornimento, riparazione, prezzo)
- **Le concessioni scadono**: hai 7 giorni di grazia per rinnovarle, poi perdi locazione e distributore
- **Preferenze**: ogni luogo gradisce certi prodotti (+25% domanda) — scegli con cura
- "Avanza giorno" → incassi, canoni, variazione della cassa e motivi delle vendite mancate
- Trascina = sposta la mappa · rotellina = zoom

## 📁 Struttura

```
src/
  Main.gd / Main.tscn    orchestratore: HUD, log eventi, pannello dettaglio
  core/GameData.gd       dati statici (prodotti,locations,bilanciamento)
  core/GameState.gd      economia e stato di gioco (autoload "Game")
  map/MapData.gd         layout città, palette, quartieri, slot
  map/CityMap.gd         renderer mappa + input (pan/zoom/click, cittadini)
tools/fetch_engine.ps1   download e verifica del motore Godot 4.8
```

## 🗺️ Roadmap

- [x] Mappa top-down + placement distributori + economia base
- [x] Bandi e concessioni (asta del canone, patto privato, preferenze, scadenza e rinnovo)
- [ ] Mappa procedurale generata (seed diversa a ogni partita)
- [ ] Polish grafico 8-bit e audio
