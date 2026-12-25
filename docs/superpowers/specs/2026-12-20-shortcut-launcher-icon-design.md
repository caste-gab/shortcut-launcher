# Shortcut Launcher: icona app e barra menu

**Stato: approvata dall’utente**

## Obiettivo

Aggiungere un’icona per l’app e rendere più nitida e centrata l’icona dell’elemento nella barra menu. La direzione scelta è la proposta **B — Tasti pronti** mostrata nella tavola comparativa.

## Direzione visiva

- **Icona app:** fondo blu ardesia; quattro tasti chiari in griglia 2×2; il tasto in alto a sinistra ha un segno “+” per indicare una combinazione, mentre quello in basso a destra ha una freccia color teal per indicare l’avvio. Gli altri due tasti restano semplici punti. Il simbolo non rappresenta una scorciatoia specifica.
- **Barra menu:** versione monocromatica e semplificata del concetto: contorno di tastiera, pochi tasti e freccia d’avvio. Va disegnata o resa come immagine template vettoriale alla dimensione nativa della barra menu, centrata nel pulsante e senza usare l’icona grande ridotta.
- L’icona dell’app e quella della barra menu condividono il concetto, non necessariamente ogni dettaglio.

## Ambito e compatibilità

- Includere l’icona app nel bundle costruito da `scripts/build-app.sh`, così è disponibile in Finder e Dock.
- Mantenere macOS 14+, le voci e le azioni attuali del menu, tooltip e descrizione accessibile.
- Non cambiare la toolbar della finestra, le shortcut, le impostazioni, i dati salvati o altri aspetti dell’interfaccia.
- Non aggiungere dipendenze.

## Criteri di accettazione

1. Il bundle di release contiene un’icona app valida.
2. L’icona della barra menu è centrata e rimane nitida alla dimensione nativa; il menu continua a comportarsi come prima.
3. La build dell’app e i controlli esistenti continuano a passare.
4. Se l’ambiente lo permette, controllare visivamente Finder/Dock e la barra menu su macOS.
