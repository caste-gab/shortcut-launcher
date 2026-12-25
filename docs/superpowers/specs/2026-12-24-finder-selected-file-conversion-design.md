# Conversione del file selezionato in Finder — design

## Intento

Quando l’utente seleziona un file in Finder e attiva una shortcut **Converti file**, la shortcut deve usare direttamente quel file e mostrare subito il menu circolare dei formati, senza chiedere di sceglierlo di nuovo nel pannello di macOS.

## Comportamento

- Se Finder è l’app in primo piano e ha esattamente un file regolare e leggibile selezionato, la shortcut apre direttamente il menu circolare per quel file. `NSOpenPanel` non viene mostrato.
- In tutti gli altri casi resta il comportamento attuale con `NSOpenPanel`: Finder non in primo piano, nessuna selezione, più elementi selezionati, cartella o pacchetto, file non leggibile, errore AppleScript o permesso negato.
- Il file selezionato è la sorgente: conversioni, nome dell’output accanto all’originale, preservazione della sorgente, progresso, `Esc` e cancellazione non cambiano.
- La selezione viene letta con `NSAppleScript` solo quando Finder è in primo piano. Il bundle dichiara `NSAppleEventsUsageDescription`; al primo utilizzo macOS chiede il permesso di Automazione per Finder. Se l’utente nega o il permesso non è disponibile, si apre il pannello.

## Ambito

- Incluso: lettura della selezione Finder, instradamento nel coordinatore del menu, chiave Info.plist nel bundle, test standalone, documentazione README.
- Escluso: conversione di più file, nuove azioni, modifiche al menu circolare o al motore di conversione, integrazione tramite Servizi di Finder o menu contestuale, permessi di Accessibilità.

## Approcci

- **NSAppleScript (scelto):** API Apple nativa, legge la selezione della finestra Finder attiva e richiede solo il permesso Automazione per Finder. Costo: una query sincrona sul main actor quando Finder è in primo piano; la prima volta può attendere la risposta dell’utente al prompt di sistema.
- **Accessibilità (`AXUIElement`):** richiede il permesso Accessibilità, più ampio e invasivo, ed è fragile tra le diverse viste di Finder. Scartato.
- **Servizi di Finder / Quick Action:** sposterebbe l’attivazione fuori dalla shortcut globale dell’app. Scartato.

## Dettagli

- `FinderSelectedFileProvider` valida in Swift che il percorso restituito dallo script sia un file regolare leggibile e non altera spazi o caratteri del nome.
- Lo script restituisce stringa vuota se la selezione non contiene esattamente un elemento; eventuali errori vengono mappati a `nil`.
- `ConversionOverlayCoordinator` accetta un provider iniettabile: usa `show(sourceURL:)` se c’è una selezione valida, altrimenti esegue il flusso esistente del pannello.
