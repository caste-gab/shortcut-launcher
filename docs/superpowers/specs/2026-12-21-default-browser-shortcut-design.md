# Shortcut “Apri browser” — design

**Stato: approvata dall’utente**

## Intento

Aggiungere all’editor una shortcut **Apri browser** che avvia il browser predefinito da macOS senza fornire un URL.

## Comportamento

- L’azione avvia l’app configurata dal sistema per gli URL HTTPS; il browser decide se mostrare una nuova scheda, la pagina iniziale o la finestra già aperta secondo le proprie impostazioni.
- Non apre `about:blank`, non sceglie un browser specifico e non modifica il comportamento esistente di **Apri sito**.
- Nell’editor, l’azione non mostra un campo URL; nome e hotkey restano obbligatori.
- Nel ciclo **tipo di azione**, **Apri browser** viene raggruppato sotto **App**, perché avvia un’applicazione.
- Se macOS non trova o non riesce ad avviare un gestore HTTPS, l’azione segnala l’errore usando il percorso già esistente.

## Approcci considerati

1. **Azione dedicata senza payload (scelta):** rappresenta chiaramente l’intento e segue il browser predefinito corrente. Il runner riceve un callback dedicato, così `ShortcutCore` resta indipendente da AppKit.
2. **Aprire `about:blank` come sito:** riutilizza l’azione web, ma dipende dall’associazione del protocollo `about` e confonde “avvia il browser” con “apri un URL”; scartato.
3. **Selezionare il browser come app:** riutilizza l’azione app, ma richiede una scelta manuale e non segue i cambiamenti del browser predefinito; scartato.

## Dati e ambito

- Salvare un nuovo tipo di azione senza campo `value`; mantenere invariata la decodifica dei tipi esistenti.
- Aggiungere i check per encode/decode, runner e editor.
- Nessuna dipendenza aggiuntiva, preferenza o configurazione.
