# Conversione multipla nella ruota — design

**Stato: approvata**

## Intento

Permettere di scegliere più file per la shortcut **Converti file** e convertirli tutti, in sequenza, nello stesso formato scelto dalla ruota.

## Approcci

- **Formato comune a tutti (scelta proposta):** la ruota mostra l’intersezione delle destinazioni supportate da ogni file; la scelta converte l’intero lotto.
- **Unione dei formati disponibili:** mostra anche destinazioni supportate solo da alcuni file e salta gli altri; non garantisce di convertire tutti i file nel formato scelto.
- **Scelta separata per ogni file:** conserva formati individuali ma annulla il vantaggio di un’unica selezione nella ruota.

La prima opzione è la sola che rispetta direttamente la richiesta “tutti nel formato selezionato”.

## Comportamento proposto

- Se Finder è in primo piano e ha selezionati uno o più file regolari e leggibili, usa l’intera selezione. Se la selezione non è valida, resta il fallback al pannello.
- Il pannello macOS permette di selezionare più file, ma non cartelle.
- La ruota mostra solo formati supportati da tutti i file. Se non esistono formati comuni, mostra un messaggio e non avvia conversioni.
- Converte un file alla volta, preservando gli originali e riusando il servizio e la generazione dei nomi già esistenti.
- Se un file fallisce, registra l’errore e continua con gli altri. Al termine mostra quanti file sono riusciti e quali sono falliti.
- L’impostazione esistente per chiudere il menu viene applicata alla fine del lotto: si chiude dopo il completamento se almeno una conversione è riuscita; se falliscono tutte, il riepilogo resta visibile.
- La selezione singola mantiene il comportamento attuale.

## Vincoli e non-obiettivi

- Solo API Apple e dipendenze già presenti.
- Nessuna conversione parallela, scelta di formati diversi per file o conversione di cartelle.
- Progressione sequenziale e risultati parziali senza perdita degli output già completati.
