# Regelkatalog W001–W030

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
| W006 | toter Code hinter return/break/continue/throw/exit/panic, hinter `if/else` mit beidseitigem Abschluss und hinter einem Block, der verlässt | D | ja | ja | frei, Methode, while | #3393: der Text nennt den Auslöser (`after break statement` …). Bewusst still: `exit(1); return 0;` (letztes `return` hinter exit/panic: Absicherung für Übersetzer ohne Kenntnis von exit, 40 Stellen im Bestand), `asm`-Block und gewählter `@if`-Zweig (Ziel-abhängig), `while (true)` ohne `break` (nicht enthalten). Probe `examples/ln2a_w006_abschluss.lyx` |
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
| W021 | Vergleich unter Vergleich (`a >= x & a <= y` parst als `a >= (x & a) <= y`) | D | ja | ja | frei | #3394: Ordnungsvergleich mit Vergleich als Operand; `==`/`!=` nur, wenn der rechte Operand des inneren Vergleichs `&`/`\|` ist. `&&`, `(a & 3) == 1`, `(a >= 1) == (b >= 1)` schweigen. Bestand: 0 Treffer |
| W022 | Division/Modulo durch Literal 0 | D | ja | ja | frei | #3395: nur Ganzzahl-Literal; `/ 0.0` schweigt, `f / 0` meldet W012. Bestand: 0 |
| W023 | Schiebezähler-Literal außerhalb 0..63 | D | ja | ja | frei | #3395: `<<`/`>>` (nicht rotl/rotr); `-1` und `>= 64` melden, 0 und 63 schweigen. Bestand: 0 |
| W024 | doppelter case-Wert | D | ja | ja | frei | #3395: Ganzzahl-/Zeichenliteral (gleicher Wert, `97` = `'a'`) und gleicher Name. Bestand: 0 |
| W025 | Selbstzuweisung `x := x` | D | ja | ja | frei | #3396: `x += x`/`x++` schweigen. Bestand: 2 (`std/mathx.lyx`, `std/net/http.lyx`, echte Reste) |
| W026 | `x == x` / `x != x` mit Ganzzahl | D | ja | ja | frei | #3396: nur wenn die Variable sicher Ganzzahl ist (Gleitkomma = NaN-Test, unbekannter Typ schweigt). Bestand: 0 |
| W027 | Ausdrucksanweisung ohne Wirkung | D | ja | ja | frei | #3396: nur Literale, Namen, Feld/Index/Cast/Operatoren darüber; Aufruf, `\|>`, `\|~`, `new` machen wirksam. Bestand: 0 |
| W028 | Bedingung aus Literalen | S | ja | ja (ohne -Wall schweigt) | if, while | #3396: `if (1 == 1)`; `while` nur wenn konstant FALSCH (konstant wahr = Endlosschleife). Stil: 16 Treffer im Bestand, alle gewollt (sema-Block, Faltungstests) |
| W029 | Schreiben in ein String-Literal | D | ja | ja | frei | #3397: `poke8/16/32/64`, `memcpy/memset/memmove/MemCopy` (1. Argument, auch `(s as int64) + i`) und `s[i] := ..` auf eine Variable, die nur ihr Literal hat; Neubelegung löscht den Merker. `StrCopy` ist KEIN Schreibziel (kopiert). Bestand: 13 echte (`std/conv.lyx` IntToHex/IntToBin/IntToStrWithSeparator, `std/android/log.lyx:55`) |
| W030 | `0 - x` im Zweig von `if (x < 0)` | S | ja | ja (ohne -Wall schweigt) | if | #3398: nur then-Zweig, `x < 0` und `0 > x`. Stil: 105 Treffer in src/ und std/, überwiegend kleine Beträge (Displacements); der else-Zweig von `x >= 0` fehlt |

Offen/ungemessen: W004/W003 in Methoden,
Meldungstexte gegen `diagnostic-quality.md`, Generics, Importquellen, Unicode/Tabs.
Ältere Issues #3402, #3399: erst `gh issue view`, dann am Baum messen.
`#3399` ist ein **sema/Compiler**-Befund (Literal außerhalb Typbereich), keine Linterregel.
