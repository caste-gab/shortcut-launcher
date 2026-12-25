# Shortcut “Converti file” — menu circolare

**Stato: implementata dopo il ripristino della base pre-conversioni**

## Intento

Aggiungere una shortcut che converte un file locale con pochi gesti: si attiva la shortcut, si sceglie il file con il mouse e si sceglie il formato di destinazione da un menu circolare flottante ispirato a CircleLauncher.

## Comportamento

- **Converti file** è un’azione distinta da **Apri file/cartella** e non salva alcun percorso: l’editor non mostra un selettore file e la shortcut viene creata senza file.
- All’attivazione (clic nell’elenco o hotkey globale) l’app apre `NSOpenPanel` per scegliere un singolo file. Se l’utente annulla, non succede altro. Dopo la scelta compare il menu circolare, posizionato sul cursore e confinato nell’area visibile dello schermo.
- Il menu è una finestra flottante senza cornice, trasparente e centrata sul cursore. Un disco `.ultraThinMaterial` con bordo e ombra contiene:
  - al centro, anteprima del file (thumbnail Quick Look o icona di sistema) e nome;
  - attorno, un anello di icone dei soli formati di destinazione supportati, con l’estensione scritta sotto.
- L’apertura usa un’animazione a molla: il disco compare con scala e le icone partono dal centro e si dispongono ad anello con un piccolo ritardo progressivo. Con “Riduci movimento” attivo non ci sono animazioni.
- L’hover su un’icona la ingrandisce leggermente, mostra un anello d’accento e il nome del formato in tinta d’accento. Solo l’icona sotto il puntatore è attiva.
- Sotto il disco, una capsula in materiale mostra lo stato: ricerca formati, scelta del formato, avanzamento con invito a `Esc`, esito con nome del file salvato oppure errore.
- Un clic su un formato avvia subito la conversione. Durante la conversione l’icona attiva mostra l’avanzamento (determinato o indeterminato) e le altre sono disabilitate. `Esc` annulla la conversione e rimuove l’output parziale; una volta annullata o conclusa, `Esc` chiude il menu.
- Un clic sullo sfondo trasparente o sul disco (fuori dalle icone) chiude il menu quando non è in corso una conversione. Anche la perdita del focus della finestra lo chiude, tranne durante una conversione.
- Se il file non ha conversioni disponibili o non è più leggibile, il centro e la capsula mostrano il motivo invece di un anello vuoto.
- Si usano esclusivamente API Apple disponibili su macOS 14 o successivo (ImageIO, PDFKit, AppKit, AVFoundation, Quick Look). Non si scaricano né si includono convertitori di terze parti.
- Il risultato viene creato accanto all’originale con un nome libero, preservando sorgente e file esistenti. ZIP, 7z, TAR e RAR non sono supportati.

## Correzioni visive rispetto a CircleLauncher

- Testo e bordi usano colori semantici (`.primary`, `.secondary`, `Color.accentColor`), leggibili sia in chiaro sia in scuro, invece di bianchi e ombre fissi.
- La finestra (460×500) contiene disco, ombra, etichette e capsula di stato: l’ombra non viene tagliata dal frame.
- Il menu viene confinato nel `visibleFrame` dello schermo sotto il cursore, quindi non esce dallo schermo vicino ai bordi.
- Il disco e il contenuto centrale non intercettano i clic: il clic sullo sfondo visibile del cerchio chiude il menu.
- L’area di hover è applicata alla singola icona prima del posizionamento ad anello, non all’intera finestra.

## Dati, compatibilità e ambito

- `ShortcutAction.convertFile` non ha valori associati; la decodifica accetta anche eventuali payload legacy con un percorso, ignorandolo.
- `ShortcutCore` resta senza dipendenze da AppKit; il motore di conversione vive nel target `ShortcutConversion` e il menu in `ShortcutApp`.
- La matrice dei formati è limitata a coppie verificate con le API Apple; la copertura dipende da formato, codec e versione di macOS.
- La selezione e l’esecuzione hanno feedback di errore accessibile. L’azione **Apri file/cartella** non cambia comportamento.

## Non-obiettivi

- Sovrascrivere l’originale o convertire cartelle.
- Salvare un file nella definizione della shortcut.
- Usare automazione di Finder o permessi di Accessibilità per leggere la selezione corrente.
- Scaricare, includere o dipendere da convertitori esterni.
- Convertire archivi comuni.
