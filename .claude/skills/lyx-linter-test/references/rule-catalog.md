# Regelkatalog W001–W020

Stand: gemessen 2026-12-17, `lyxc 1.3.2F`, Revision a5a3a3f98, `linter.lyx`
unverändert seit #2991. **Vor Gebrauch neu messen** (`scripts/lintprobe.sh examples/*.lyx`);
dieser Katalog ist Beleg, keine Wahrheit. Gruppe: D = Defektkandidat (immer), S = Stil/Maß (nur `--warn-all`).
Position = Zeile; Spalten gibt es nicht.

| Code | Regel | Gr. | Positiv | Negativ | Kontexte gemessen | Ergebnis |
|---|---|---|---|---|---|---|
| W001 | ungelesene Variable | D | ja | ja | frei, Methode, while | funktioniert; Text nennt den Namen (`unused variable 'x'`, #3402); Rümpfe aller Konstrukte werden besucht (#3406); im toten Code nach `return` keine Meldung (#3407) |
| W002 | ungelesener Parameter | D | ja | ja | frei, Methode | funktioniert; Text nennt den Namen (#3402) |
| W003 | Variablenname camelCase | S | ja | ja (ohne -Wall schweigt) | frei | funktioniert |
| W004 | Funktionsname PascalCase | S | ja | – | frei | funktioniert; Methoden nicht gemessen |
| W005 | Konstantenname | S | ja (lokal und Modulebene) | ja | lokal, Modulebene | funktioniert seit #3410/#3411 (Lint() führt LNK_CON_DECL; auch in einem gewählten `@if`-Zweig) |
| W006 | Code nach return | D | ja | ja | frei, Methode | funktioniert |
| W007 | leerer Block | D | ja | ja | if, while, Funktion | meldet nur Blöcke, die im Quelltext leer stehen: ein von sema entfernter `@if`-Zweig (#3414) und ein Block mit Kommentar (`/* .. */`, oder `//` ab der nächsten Zeile) schweigen (#3402) |
| W008 | Shadowing | D | ja | – | frei, Methode | funktioniert |
| W009 | var nie geändert | S | ja | ja | frei | funktioniert (Text nennt Namen) |
| W010 | kein Rückgabepfad | D | ja | ja | frei, Methode | funktioniert; **meldet auch bei `return` (#3407) als 1. Anweisung + totem Code** (`examples/w010_fp_dead_code.lyx`) |
| W011 | Formatstring | – | – | – | – | nicht umgesetzt (0 Aufrufstellen) |
| W012 | implizite int/float-Konversion | D | ja | ja | frei | meldet, wo die Typklasse beider Seiten feststeht (Literal, Variable mit Ganzzahl-/f32/f64-Typ, Cast); Aufrufe/Felder unbekannt = still (#3402) |
| W013 | float→int-Cast | S | ja | ja | frei | Ziel int8..uint64/i8..u64 UND Quelle sicher Gleitkomma (#3402); Gruppe S, weil jeder Treffer im Bestand eine gewollte Rundung ist |
| W014 | leeres else | D | ja | – | frei | funktioniert; W007 meldet dieselbe Stelle nicht mehr zusätzlich (#3402) |
| W015 | implizite bool-Konversion | – | – | – | – | nicht umgesetzt |
| W016 | unbenutzter Import | – | – | ja | – | per `LNT_W016_AKTIV` abgeschaltet (#1137), bleibt aus |
| W017 | Funktion > 60 Zeilen | S | ja | ja | frei | Zeilen Kopf bis `}` einschließlich; Grenze 60 schweigt, 61 meldet (#3402) |
| W018 | zyklomatische Komplexität > 15 | S | ja | ja | frei | zählt if/while/for/switch/case, for..range, repeat, match-Arm, catch und `&&`/`||` (TK_AND/TK_OR, #3411), Rumpf der C-Schleife (c3); Grenze 15/16 gemessen |
| W019 | Rekursion ohne Abbruch | – | – | – | – | nicht umgesetzt |
| W020 | unbenutztes Label | – | – | – | – | unerreichbar (Lyx hat keine Marken, #2958) |

Offen/ungemessen: W004/W003 in Methoden,
Meldungstexte gegen `diagnostic-quality.md`, Generics, Importquellen, Unicode/Tabs.
Ältere Issues #3402, #3399: erst `gh issue view`, dann am Baum messen.
`#3399` ist ein **sema/Compiler**-Befund (Literal außerhalb Typbereich), keine Linterregel.
