# Ordinamento ciclico delle shortcut

**Stato: approvata dall’utente**

## Intento

Aggiungere accanto alla ricerca un pulsante che cicla l’ordine con cui sono mostrate le shortcut.

## Comportamento proposto

- Alla prima apertura della lista si mantiene l’ordine attuale, cioè quello salvato.
- Ogni clic passa al modo successivo: **A–Z → Z–A → tipo di azione → ordine attuale → A–Z**.
- Per tipo di azione, i gruppi sono **App → Sito → File/Cartella**; dentro ogni gruppo si conserva l’ordine salvato.
- La ricerca continua a filtrare le stesse shortcut e il riordino è solo di visualizzazione: non modifica o riscrive i dati.
- Il pulsante indica in modo accessibile l’ordinamento attivo. Non si aggiungono menu, impostazioni o preferenze persistenti.

## Approcci considerati

1. **Menu di scelta:** rende visibili tutti i modi, ma aggiunge un passaggio e non cicla al clic.
2. **Riordinamento dei dati salvati:** cambia l’ordine originale anche dopo l’uso del pulsante; scartato perché “ordine attuale” deve restare recuperabile.
3. **Pulsante ciclico con ordine di presentazione derivato:** scelto perché segue la richiesta e lascia intatto l’ordine salvato.

## Vincoli e ambito

- Usare il controllo e le convenzioni native SwiftUI/macOS già presenti accanto alla ricerca.
- Non cambiare i dati, il comportamento delle scorciatoie o il contenuto mostrato nella lista.
- Nessuna dipendenza aggiuntiva.
