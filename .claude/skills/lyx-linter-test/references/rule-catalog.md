# Regelkatalog W001–W020

Stand: gemessen 2026-12-17, `lyxc 1.3.2F`, Revision a5a3a3f98, `linter.lyx`
unverändert seit #2991. **Vor Gebrauch neu messen** (`scripts/lintprobe.sh examples/*.lyx`);
dieser Katalog ist Beleg, keine Wahrheit. Gruppe: D = Defektkandidat (immer), S = Stil/Maß (nur `--warn-all`).
Position = Zeile; Spalten gibt es nicht.

| Code | Regel | Gr. | Positiv | Negativ | Kontexte gemessen | Ergebnis |
|---|---|---|---|---|---|---|
| W001 | ungelesene Variable | D | ja | ja | frei, Methode, while | funktioniert; Text nennt Namen **nicht** (Befund #3402); im toten Code nach `return` keine Meldung |
| W002 | ungelesener Parameter | D | ja | ja | frei, Methode | funktioniert |
| W003 | Variablenname camelCase | S | ja | ja (ohne -Wall schweigt) | frei | funktioniert |
| W004 | Funktionsname PascalCase | S | ja | – | frei | funktioniert; Methoden nicht gemessen |
| W005 | Konstantenname | S | ja (lokales `con`) | – | lokal | **Modulebene: feuert nie (#3410)** (Lint() besucht kein CON_DECL; Ursache Vermutung, Messung gesichert) |
| W006 | Code nach return | D | ja | ja | frei, Methode | funktioniert |
| W007 | leerer Block | D | ja | – | if, while | funktioniert; Kommentar-Block wird gemeldet (#3402, nicht neu gemessen) |
| W008 | Shadowing | D | ja | – | frei, Methode | funktioniert |
| W009 | var nie geändert | S | ja | ja | frei | funktioniert (Text nennt Namen) |
| W010 | kein Rückgabepfad | D | ja | ja | frei, Methode | funktioniert; **meldet auch bei `return` (#3407) als 1. Anweisung + totem Code** (`examples/w010_fp_dead_code.lyx`) |
| W011 | Formatstring | – | – | – | – | nicht umgesetzt (0 Aufrufstellen) |
| W012 | implizite int/float-Konversion | D | ja (rot) | – | frei | **teilweise**: nur Literal×Literal (#3402) |
| W013 | float→int-Cast | D | ja (rot) | ja | frei | **feuert nie**: vergleicht `i64` statt `int64`; prüft Quelltyp nicht (#3402) |
| W014 | leeres else | D | ja | – | frei | funktioniert; doppelt mit W007 an derselben Stelle (#3402) |
| W015 | implizite bool-Konversion | – | – | – | – | nicht umgesetzt |
| W016 | unbenutzter Import | – | – | ja | – | per `LNT_W016_AKTIV` abgeschaltet (#1137), bleibt aus |
| W017 | Funktion > 60 Zeilen | S | ja (rot) | ja | frei | **feuert nie**: Start- statt Endzeile (#3402) |
| W018 | zyklomatische Komplexität > 15 | S | ja | ja | frei | funktioniert (Grenze 15/16 **nicht** gemessen) |
| W019 | Rekursion ohne Abbruch | – | – | – | – | nicht umgesetzt |
| W020 | unbenutztes Label | – | – | – | – | unerreichbar (Lyx hat keine Marken, #2958) |

Offen/ungemessen: Grenzwerte W017 (60/61) und W018 (15/16), W004/W003 in Methoden,
Meldungstexte gegen `diagnostic-quality.md`, Generics, Importquellen, Unicode/Tabs.
Ältere Issues #3402, #3399: erst `gh issue view`, dann am Baum messen.
`#3399` ist ein **sema/Compiler**-Befund (Literal außerhalb Typbereich), keine Linterregel.
