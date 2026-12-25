# Markdown → PDF — design

## Intento

Permettere alla shortcut **Converti file** di trasformare file Markdown (`.md` e `.markdown`) in PDF impaginati, scegliendo il PDF dal menu circolare esistente.

## Comportamento

- Per un file `.md` o `.markdown` leggibile, il menu offre una sola destinazione: **PDF**.
- Il Markdown viene interpretato con `AttributedString(markdown:)` di Foundation; titoli, grassetto, corsivo, codice in linea, blocchi di codice, elenchi, citazioni, link (stile blu sottolineato) e righe divisorie vengono resi in un PDF A4 multipagina.
- Il testo viene impaginato con Core Text e disegnato con Core Graphics, fuori dal thread principale; non si usano WebKit, processi esterni o dipendenze aggiuntive.
- Un errore di parsing non blocca la conversione: il contenuto viene reso come testo semplice. Un file vuoto produce un PDF valido di una pagina.
- L’output segue il motore esistente: `<nome>-converted.pdf` accanto alla sorgente, con suffisso numerico se il nome è occupato; la sorgente non viene modificata.
- L’avanzamento è riportato per pagina; la cancellazione (`Esc`) interrompe il rendering e la pulizia dello staging resta a carico di `FileConversionService`.

## Ambito

- Incluso: conversione da `.md`/`.markdown` a PDF; tabelle Markdown rese come righe di testo separate da `|`.
- Escluso: rendering di immagini remote, layout tabellare con bordi, export HTML/RTF, conversione verso Markdown, modifica del comportamento PDF→immagini.
- Le API usate (`AttributedString(markdown:)`, Core Text, Core Graphics, PDFKit nei controlli) sono disponibili su macOS 14.
