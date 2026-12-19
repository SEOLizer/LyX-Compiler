# Regelkatalog W001–W030
# Regelkatalog W001–W020 (und W031–W040, #3400/#3401/#3403/#3404/#3408)

Stand: gemessen 2026-12-17, `lyxc 1.3.2F`, Revision a5a3a3f98, `linter.lyx`
unverändert seit #2991. **Vor Gebrauch neu messen** (`scripts/lintprobe.sh examples/*.lyx`);
dieser Katalog ist Beleg, keine Wahrheit. Gruppe: D = Defektkandidat (immer), S = Stil/Maß (nur `--warn-all`).
Position = Zeile; Spalten gibt es nicht.

| Code | Regel | Gr. | Positiv | Negativ | Kontexte gemessen | Ergebnis |
|---|---|---|---|---|---|---|
| W001 | ungelesene Variable | D | ja | ja | frei, Methode, while | funktioniert; Text nennt den Namen (`unused variable 'x'`, #3402); Rümpfe aller Konstrukte werden besucht (#3406); im toten Code nach `return` keine Meldung (#3407); Geltungstiefe ueber 63 Bloecke bleibt richtig (#3578) |
| W002 | ungelesener Parameter | D | ja | ja | frei, Methode | funktioniert; Text nennt den Namen (#3402); Parameter ohne Rumpf (Schnittstellenmethode) melden nicht (#3580) |
| W003 | Variablenname camelCase | S | ja | ja (ohne -Wall schweigt) | frei | funktioniert |
| W004 | Funktionsname PascalCase | S | ja | – | frei | funktioniert; Methoden nicht gemessen |
| W005 | Konstantenname | S | ja (lokal und Modulebene) | ja | lokal, Modulebene | funktioniert seit #3410/#3411 (Lint() führt LNK_CON_DECL; auch in einem gewählten `@if`-Zweig) |
| W006 | toter Code hinter return/break/continue/throw/exit/panic, hinter `if/else` mit beidseitigem Abschluss und hinter einem Block, der verlässt | D | ja | ja | frei, Methode, while | #3393: der Text nennt den Auslöser (`after break statement` …). Bewusst still: `exit(1); return 0;` (letztes `return` hinter exit/panic: Absicherung für Übersetzer ohne Kenntnis von exit, 40 Stellen im Bestand), `asm`-Block und gewählter `@if`-Zweig (Ziel-abhängig), `while (true)` ohne `break` (nicht enthalten). Probe `examples/ln2a_w006_abschluss.lyx` |
| W007 | leerer Block | D | ja | ja | if, while, Funktion | meldet nur Blöcke, die im Quelltext leer stehen: ein von sema entfernter `@if`-Zweig (#3414) und ein Block mit Kommentar (`/* .. */`, oder `//` ab der nächsten Zeile) schweigen (#3402) |
| W008 | Shadowing | D | ja | – | frei, Methode | funktioniert; ein Feldname im Struct-Muster `P { t: 3 }` ist keine Bindung (#3579) |
| W009 | var nie geändert | S | ja | ja | frei | funktioniert (Text nennt Namen) |
| W010 | kein Rückgabepfad | D | ja | ja | frei, Methode | erreicht nur, was sema nicht abweist (#3484): unklare Faelle bei generischem `T`, sowie `asm`/`match` ohne `case _` mit `return` bei festen Typen (docs/ebnf.md 20.0) |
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
| W023 | Schiebezähler-Literal außerhalb 0..63 | D | ja | ja | frei | #3395: `<<`/`>>`; #3437: auch `<<<`/`>>>` (Rotation). `-1` und `>= 64` melden, 0 und 63 schweigen. Bestand: 0 |
| W024 | doppelter case-Wert | D | ja | ja | frei | #3395: Ganzzahl-/Zeichenliteral (gleicher Wert, `97` = `'a'`) und gleicher Name. Bestand: 0 |
| W025 | Selbstzuweisung `x := x` | D | ja | ja | frei | #3396: `x += x`/`x++` schweigen. Bestand: 2 (`std/mathx.lyx`, `std/net/http.lyx`, echte Reste) |
| W026 | `x == x` / `x != x` mit Ganzzahl | D | ja | ja | frei | #3396: nur wenn die Variable sicher Ganzzahl ist (Gleitkomma = NaN-Test, unbekannter Typ schweigt). Bestand: 0 |
| W027 | Ausdrucksanweisung ohne Wirkung | D | ja | ja | frei | #3396: nur Literale, Namen, Feld/Index/Cast/Operatoren darüber; Aufruf, `\|>`, `\|~`, `new` machen wirksam. Bestand: 0 |
| W028 | Bedingung aus Literalen | S | ja | ja (ohne -Wall schweigt) | if, while | #3396: `if (1 == 1)`; `while` nur wenn konstant FALSCH (konstant wahr = Endlosschleife). Stil: 16 Treffer im Bestand, alle gewollt (sema-Block, Faltungstests) |
| W029 | Schreiben in ein String-Literal | D | ja | ja | frei | #3397: `poke8/16/32/64`, `memcpy/memset/memmove/MemCopy` (1. Argument, auch `(s as int64) + i`) und `s[i] := ..` auf eine Variable, die nur ihr Literal hat; Neubelegung löscht den Merker. `StrCopy` ist KEIN Schreibziel (kopiert). Bestand: 13 echte (`std/conv.lyx` IntToHex/IntToBin/IntToStrWithSeparator, `std/android/log.lyx:55`) |
| W030 | `0 - x` im Zweig von `if (x < 0)` | S | ja | ja (ohne -Wall schweigt) | if | #3398: nur then-Zweig, `x < 0` und `0 > x`. Stil: 105 Treffer in src/ und std/, überwiegend kleine Beträge (Displacements). #3437: der else-Zweig von `x >= 0` und `x > 0` ist gedeckt. Bestand (2026-12-17, --warn-all): 92 Treffer; davon 2 Fehlalarme (math.lyx:65, sat.lyx:198: MIN-Fall vorher abgefangen), übrige sind latenter Fehler am kleinsten int64, nicht behoben (Rest) |
| W031 | vorzeichenloser Wert gegen 0 (`u < 0`, `u >= 0`, `0 > u`, `0 <= u`) | D | ja | ja | Parameter, lokal, Cast, Methode | #3400, `tests/lint-golden-ln2b/w031_vorzeichenlos.lyx`. Nur Variable/Parameter mit DEKLARIERTEM Typ `uint8..uint64`/`u8..u64` oder ein Cast darauf; ein Alias oder ein Aufrufergebnis ist unbekannt = still. Im Linter, nicht in sema (damit `-A`/`@allow` greifen). Bestand (src, std, tests, examples: 2135 Dateien): 0 Treffer. `u <= 0`, `u > 0`, `i < 0` schweigen |
| W032 | totes Schreiben (`x := a; x := b;`, `var x := a; x := b;`) | D | ja | ja | frei, Methode, if/while-Block | #3401. Nur ZWEI benachbarte Anweisungen desselben Blocks, lokale Variable, zweite rechte Seite liest x nicht und enthaelt keinen Aufruf, erste rechte Seite ohne Aufruf; `@redundant`/`@volatile` und `_`-Namen schweigen. Meldet an der Zeile des toten Schreibens. Bestand: 9 Treffer, alle echte Doppelungen (u. a. `std/cloud/digitalocean/apps.lyx:103`: erstes Literal ohne `c`-Suffix) |
| W033 | verworfenes Ergebnis von alloc/StrNew/StrCopy/StrConcat/StrSub/StrTrim/IntToStr/FloatToStr/StrFromInt | D | ja | ja | frei | #3401. Feste benannte Liste, nur freie Aufrufform als Anweisung (keine der gelisteten Funktionen ist eine Methode). `discard` schweigt, auch vor `self.M()`, `super.M()`, `new K().M()` (#3484). Bestand: 0 Treffer |
| W034 | Code nach `while (true)` ohne break | D | ja | ja | frei, Methode | #3404. Jedes `break` im Rumpf (auch in einer inneren Schleife) schweigt: Treffer verloren, nie Fehlalarm. Bestand: 33 Treffer (nachgestelltes `return` nach Endlosschleife, z. B. `std/db/postgres.lyx`), alle wahr; kein Defekt, aber unerreichbar |
| W035 | if- und else-Zweig strukturell gleich | S | ja | ja | frei, Methode | #3404. Stil, weil 1 von 4 Bestandstreffern Absicht ist (`src/parser.lyx`: `else if ... { return 0; } else { return 0; }` mit Kommentar). Nicht fuer else-if-Ketten, nicht fuer zwei leere Zweige |
| W036 | Schachtelungstiefe > 5 | S | ja | ja | frei | #3404. if/while/for(alle Formen)/repeat/switch/try, `else if` zaehlt nicht; eine Meldung je Funktion an der Zeile, die Tiefe 6 erreicht (Grenze 5/6 gemessen). Bestand: 220 Treffer |
| W037 | `peek*`/`poke*` mit Literal 0 als Adresse | D | ja | ja | frei | #3408 Punkt 1. `a[0]` ist NICHT gemeint (gueltiger Zugriff). Bestand: 0 Treffer |
| W038 | doppeltes `free` auf dieselbe lokale Variable im selben Block | D | ja | ja | frei, Methode | #3408 Punkt 2. Auch `free(p as int64, ..)`. Schweigt bei Neubindung (Zuweisung, `var`, `@p`, auch verschachtelt) dazwischen, bei Feldern und bei return/break/throw dazwischen. #3484: auch nach Freigabe auf jedem Zweig eines `if`/`else` und ueber einen Alias `var q := p;` / `q := p;` im selben Block. #3581: Funktionsgrenzen innerhalb der Datei: eine freie Funktion, die ihren Parameter auf jedem Weg freigibt (Vorlauf, Bits je Parameter), und ein Aufruf `W(a)` gibt `a` frei. Nicht gedeckt: Funktionen anderer Units, Methoden, Aufruf mit Namen doppelt im Baum, Freigabe nach return/throw in der Funktion, Alias aus aeusserem Block oder ueber Feld/Element, Schleifen/switch/try. Text nennt die aufgerufene Funktion nicht (Rest). Bestand: 0 Treffer |
| W039 | peek/poke, Index, Feld, Methode auf eine lokale Variable nach `free` im selben Block | D | ja | ja | frei | #3408 Punkt 2, gleiche Ausnahmen wie W038. Bestand: 0 Treffer |
| W040 | zwei aufeinanderfolgende switch-Faelle mit gleichem Rumpf | S | ja | ja | switch | #3404. Bestand: 0 Treffer |
| (W021–W030) | gehoeren Paket LN2a (#3393..#3398) | | | | | W028 (Bedingung aus Literalen) deckt #3404 Punkt 3 (`if (false)`, `if (1 < 2)`) ab, ich habe dafuer keinen eigenen Code vergeben |

Entschieden (#3484): ein sicher fehlender Rueckgabepfad ist ein sema-Fehler (auch generisches `T`, Lambdas); was vor #3484 abgewiesen wurde, bleibt abgewiesen (docs/ebnf.md 20.0). `a[0]` ist ein gueltiger Elementzugriff und meldet nicht als Nullzugriff.

Offen/ungemessen: W004/W003 in Methoden,
Meldungstexte gegen `diagnostic-quality.md`, Generics, Importquellen, Unicode/Tabs.
Ältere Issues #3402, #3399: erst `gh issue view`, dann am Baum messen.
`#3399` ist ein **sema/Compiler**-Befund (Literal außerhalb Typbereich), keine Linterregel.

## Konfiguration und Unterdrückung (#3403)

- Schalter: `-W<c>` / `-A<c>` / `-D<c>` bzw. `--lint-warn=` / `--lint-allow=` / `--lint-deny=` mit Liste (Komma). `<c>` ist `W031`, `031` oder `31`, oder die Gruppe `defekt`/`stil`; `-Wall` = `--warn-all` (bis dahin war `-Wall` ein unbekannter Schalter, obwohl `--help` es nannte). Unbekannter Code: Exit 2 mit Meldung. Einzelcode schlägt Gruppe, unabhängig von der Reihenfolge; bei zweimal demselben Ziel gilt die spätere Angabe.
- `-A`: schweigt und zählt nicht (auch nicht für `--warnings-as-errors`). `-W`/`-D` schalten den Linter ein (kein `--lint` nötig), `-A` allein nicht. `-W<stilcode>` meldet auch ohne `--warn-all`. `-D`: Meldung UND Abbruch (Exit 1, kein Erzeugnis, Zeile „abgebrochen -- N Warnung(en) mit -D/--lint-deny“); ein deny-Code, der nicht vorkommt, bricht nicht ab.
- `@allow(W007, stil)` vor Deklaration oder Anweisung: der Parser nimmt das Attribut nach dem Lexen aus der Tokenfolge (`_stripAllow`), der Linter unterdrückt die Codes in den Zeilen der folgenden Stelle samt Rumpf. Das Erzeugnis ist bitgleich. Ein Tippfehler im Code (W999) ist ein Parse-Fehler. Nur die Zielstelle schweigt; ein anderer Code an derselben Stelle und die Nachbarfunktion melden weiter (`tests/linter_konfiguration_3403_test.sh`).
- `_`-Präfix an lokalen Variablen (gemessen): schweigt zu W001, W002, W003, W032. Meldet weiter: W008 (Beschattung) und W009 (nie geändert).
