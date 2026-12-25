# Referenzinterpreter `lyxref`

Stand: Entwurf und Stufe 1 (#3466, #3467, #3468). Fachprüfung offen.

## Zweck

`lyxref` führt ein Lyx-Programm aus, ohne Maschinencode zu erzeugen. Der
Differenztest nimmt das Ergebnis als Sollwert. So findet er auch Fehler, bei
denen x86-64, arm64 und riscv64 einig und falsch sind.

Bis zur Umbenennung von `compiler/` nach `src/` gab es einen "Reference
Interpreter" in Pascal (Commit `53b5055f3`). Er gehört nicht mehr zum Baum.
`lyxref` ist neu und übernimmt keinen Code von ihm.

## Entscheidungen

| Frage | Entscheidung | Grund |
|---|---|---|
| Ebene | abstrakter Syntaxbaum (AST) nach sema | Auf der Ebene der Zwischendarstellung (IR) teilte der Interpreter `ir_lower` mit arm64, riscv und lyxos und fände dort nichts. |
| Sprache | Lyx (`src/tools/lyxref.lyx`) | `docs/sprachen-und-toolchain.md`: Lyx und Shell sind Kernbestand. |
| Rechenwege | eigene | Keine Routine aus Codegen oder Konstantenfaltung. |
| Unbekannter Knoten | lauter Abbruch, rc 120 | Kein stiller Default. |

Gemeinsam mit dem Compiler bleiben Lexer, Parser und sema. Fehler dort findet
`lyxref` nicht.

**Restrisiko:** Ein Fehler im Compiler verfälscht den Interpreter selbst.
Deshalb baut ihn der Differenztest mit dem eingecheckten Seed
(`src/lyxc_bootstrap`), nicht mit dem geprüften Compiler.
Gegenmittel: `tests/lyxref_test.sh` baut ihn für x86-64 und für arm64. Beide
Fassungen müssen den Korpus gleich beantworten.

Die Konstanten in `lyxref.lyx` tragen das Präfix `LR_`. Der Grund: Auf arm64
und riscv64 ersetzt eine Konstante des Hauptprogramms die gleichnamige
`pub con` einer importierten Unit. x86-64 tut das nicht.

`lyxref` ersetzt keine Semantik der IR. Eine Übersetzungsprüfung (Translation
Validation, Fahrplan #3503) braucht eine eigene ausführbare IR-Semantik.

## Aufruf

```bash
./lyxc --std-path=. src/tools/lyxref.lyx -o lyxref
./lyxref [--runtime-checks] datei.lyx
```

| rc | Bedeutung |
|---|---|
| wie das Programm | Das Programm lief; stdout und stderr stammen vom Programm. |
| 2 | Parser oder sema lehnt ab. stderr nennt `lyxref: Frontend lehnt ab`. |
| 120 | Nicht unterstützt. stderr beginnt mit `lyxref: nicht unterstuetzt`. |

Ein Programm kann selbst mit 2 oder 120 enden. Erst die Zeile mit `lyxref:`
auf stderr entscheidet.

Der Abbruch geschieht, sobald die Ausführung den Knoten erreicht. Ein nicht
unterstützter Knoten in einem nie ausgeführten Zweig stört nicht. Bei
Deklarationen auf Modulebene (Klasse, Enum, `import`) bricht `lyxref` vor der
Ausführung ab.

## Stufe 1

Unterstützt:

- Ganzzahlen aller Breiten und Vorzeichen, `bool`, `char`
- Operatoren `+ - * / % & | ^ << >> ~ ! && ||`, Vergleiche, `as`
- `if`, `while`, `repeat`, `for` in allen Schreibweisen, `switch`, `break`, `continue`, `return`
- Funktionen mit Rekursion (bis 2000 Ebenen)
- Structs ohne Methoden (Wertsemantik), feste eindimensionale Felder
- `Print`, `PrintLn`, `Println`, `PrintInt`, `PrintStr`, `EPrint`, `EPrintLn`,
  `EPrintInt`, `EPrintStr`, `EPrintStrLn`, `exit`, `panic`, `assert`
- Zeichenkettenliterale als Ausgabe
- Verhalten nach `ebnf.md` §20.3 für Division, Index und Überlauf

Nicht unterstützt in Stufe 1 (rc 120), Beispiele: `import`, Klassen, Enums, Generics,
Tupel, `defer`, Ausnahmen, `f32`/`f64` (seit Stufe 2 Schritt 7 unterstützt), dynamische und mehrdimensionale Felder,
Felder in Structs, `PrintChar`, `PrintBool`, `EPrintBool`, `PrintFloat`, `Printf`,
Funktionswerte, `peek`/`poke`, `match`, benannte Argumente,
Annotationen.

Ebenfalls rc 120 bei undefiniertem Verhalten: Index außerhalb ohne Prüfung.

## Grenzen des Urteils

`lyxref` übernimmt keine Regel nur deshalb, weil der Compiler so rechnet. Wo
keine Quelle das Verhalten festlegt, endet er mit rc 120.

- `>>` rechnet vorzeichenlos nur bei einer Variable mit `uint`-Typ oder
  `as uintN` (`ebnf.md` §20.1).
- `/`, `%` und Ordnungsvergleiche rechnen auf einer solchen Variable oder
  `as uintN` vorzeichenlos (#1352, #2655).
- Kommt ein `uint64`-Wert mit gesetztem Bit 63 aus Feld, Element, Aufruf oder
  Rechnung, gibt es für diese Operatoren kein Urteil.
- Die Grenze einer `for`-Schleife darf keinen Aufruf enthalten und sich nicht
  ändern. `ebnf.md` sagt nicht, wann sie ausgewertet wird.
- Die Zuweisung eines Felds an ein Feld weist `lyxref` ab.

**Offener Verdacht:** x86-64, arm64 und riscv64 teilen und vergleichen ein
`uint64`-Feld vorzeichenbehaftet. Mit `s.d := 0 - 1` ergibt `s.d / 2` den
Wert 0.

Der Seed schützt das Orakel nur vor Fehlern, die neuer sind als er. Nach dem
nächsten Verankern erbt es sie.

## Im Differenztest

`tests/differenz_bestand_test.sh` und `tests/differenz_zufall_test.sh` bauen
`lyxref` und übergeben es als `DIFF_ORAKEL`. Hat der Interpreter ein Urteil,
ist es der Sollwert. Die Ausgabe nennt dann jede abweichende Zelle:

```text
weicht vom Interpreter ab (rc0, 0 von 6 stimmen): x86-O0=rc0+stdout ...
```

Ohne Urteil gilt die Mehrheit der sechs Zellen. Die Datei zählt dann unter
"ohne Urteil", nie als bestätigt. Die Zufallsprogramme müssen alle ein Urteil
haben oder gezählt werden; mindestens die Hälfte braucht ein Urteil.

## Ausbau

Stufe 2 (#3469) erweitert die Teilmenge in einzelnen Schritten:
Zeichenketten, Klassen mit virtueller Methodentabelle (VMT), `defer`, Ausnahmen, `f64`/`f32`, Generics,
Module. Das Maß ist die Zeile "Orakel" aus `differenz_bestand_test.sh`: die
Zahl der Dateien des Bestandskorpus mit Urteil. Ausgangswert nach Stufe 1:
68 von 163 verglichenen Dateien, 95 ohne Urteil.

### Stand Stufe 2

Die Angaben „nicht umgesetzt“ dieser Tabelle gelten bis Stufe 2. Was Stufe 3 ergänzt, steht darunter.

| Schritt | Inhalt | Orakel (mit Urteil von 163) |
|---|---|---|
| Ausgang | Stufe 1 | 68 |
| 1 Zeichenketten | `pchar`-Werte, `+` (Verkettung, Zeigerarithmetik), `s[i]` lesen und schreiben, `StrLen`, `StrCharAt`, `StrSetChar`, `StrConcat`, `peek8/16/32/64`, `poke8/16/32/64`, Umwandlung `pchar` <-> `int64`, `con`/`var` mit Zeichenkettenliteral auf Modulebene | 71 |
| 2 Klassen | `type K = class`, Felder (Basis zuerst), `extends`, `new K()`, Methoden mit `self`, `virtual`/`override`/`abstract` (VMT: dynamischer Typ im Fach 0 des Objekts), `super.M()`, `K?`, `null`, `x!`, Vergleich mit `null` | 72 |

Eine Methode ohne `virtual`/`override`/`abstract` bindet nach dem statischen
Typ. Nicht umgesetzt (rc 120): `implements`, Interfaces, `static`, Attribute an
Methoden, Operatormethoden (`Add`, `Eq` ...), generische Klassen, Klassenwert
ohne Startwert (x86-64 legt ein Objekt an, arm64 setzt null).
| 3 defer | `defer f(args);` am Blockende, LIFO, Argumente bei der Anmeldung ausgewertet, auch bei `return`, `break`, `continue` | 74 |

Nicht umgesetzt (rc 120): `defer` mit Block oder Methodenaufruf; `exit`,
Abbruch (`panic`, `assert`, Laufzeitprüfung) bei angemeldetem `defer`, weil
keine Quelle festlegt, ob sie dann laufen.
| 4 Ausnahmen | `throw` (Ganzzahl), `try`/`catch (e: int64)`/`finally`, Wurf durch beliebig viele Rahmen und Schleifen, unbehandelter Wurf endet mit rc 1 ohne Meldung | 74 (kein Bestandsprogramm ohne Import wirft) |

Ein Wurf ist ein Signal: jede Auswertung liefert danach nur 0 und führt nichts
mehr aus, bis ein `try` es löst; der Rest eines Ausdrucks läuft also nicht.
Nicht umgesetzt (rc 120): mehrere `catch`-Klauseln und typisierter Fang (Typfilter
§12), `return`/`break`/`continue` aus einem `try` mit `finally`, `throw` bei
angemeldetem `defer`.
| 5 Generics | `f<T>(...)` mit Typargumenten (Fenster der Typparameter je Aufruf, Verschachtelung `f<T>` → `g<T>`); generische Klassen `Box<T>` löst der Parser vor sema in Instanzen auf, der Interpreter sieht nur die Instanz | 74 (kein Bestandsprogramm ohne Import braucht sie) |

Nicht umgesetzt (rc 120): generische Methoden, Aufruf ohne Typargumente.

| 6 Module, Teil 1 | `import std.alloc;`: `alloc`/`free` als Vertrag, nicht als ausgeführter Unit-Text (die Unit hat Pool, Sperren, `mmap`); sema bekommt die Zielkonstanten für x86-64 Linux (`zielKonstanten`, dieselbe Liste wie `injectSystemConstants` in `lyxc.lyx`) und die Pfade der Quelle | 79 |

`alloc` liefert nullgefüllten Speicher; `free` gibt nichts zurück und prüft
nichts. Jede andere Unit bleibt rc 120.

| 7 f64/f32 | `f64` und `f32` als Typ, Literale (Dezimaltext mit großen Zahlen, korrekt gerundet), `+ - * /`, unäres `-`, alle Vergleiche mit NaN-Regel, ganze Zahlen in gemischten Ausdrücken und Zuweisungen, `as` zwischen Gleitkomma, `f32` und allen Ganzzahltypen (Sättigung, NaN gleich 0), `peekf64`, `pokef64`, `sqrt`, `fAbs`, `fFloor`, `fCeil`, `fToInt`, `PrintFloat`, `PrintF64`, `EPrintFloat`; Text von `Print`/`PrintLn` auf Gleitkomma nach `FloatToStr(x, 6)` (#3300) | 80 |

Der Rechenweg ist eigenständig: Gleitkommawerte sind 64-Bit-Muster, gerechnet wird auf
Ganzzahlen (Rundung zur nächsten, bei Gleichstand zur geraden Mantisse; subnormal,
unendlich, NaN, -0.0). Der Text kommt aus derselben Rechnung wie `FloatToStr`, Schritt für
Schritt mit diesen Rechenwegen. Quelle für `f32`: `as f32` (#3786) und jedes
Speichern in eine Stelle vom Typ `f32` (#4082) runden auf 24 Bit; Rechnungen laufen in `f64`
(`ebnf.md` §20, #1127). `f16` und `bf16` kennt der Interpreter nicht. Quelle für `f as T`:
Sättigung auf den Zieltyp, NaN gleich 0 (#3565). NaN-Bitmuster gibt der Interpreter nie
preis (jedes Ziel liefert andere). Gemessen mit `tests/lyxref_f64_test.sh`: Zufallsmuster,
Sonderwerte, Literale, Umwandlungen und Text gegen x86-64 (-O0, -O2), arm64 und riscv64.

Nicht umgesetzt (rc 120): `%` auf Gleitkomma, `uint64` mit gesetztem Bit 63 nach Gleitkomma (der
Compiler wandelt vorzeichenbehaftet um), `f32` als Feld eines Structs oder einer Klasse oder als
Element eines Felds (Speicherform nicht festgelegt), Dezimalliterale mit mehr als 19 gültigen
Stellen, Gleitkomma-Builtins der stdlib (`std.math`, `std.feq` ...: Schritt Module).
**Befund, nicht behoben:** auf riscv64 rechnen `fFloor` und `fCeil` über eine int64-Wandlung
(`fFloor(1.0e300)` ergibt 2^63, `fCeil(-0.5)` ergibt +0.0 statt -0.0); x86-64 und arm64
stimmen mit dem Interpreter überein. Darum läuft `tests/lyxref/f64_runden.lyx` nur dort.

| 8 Module, Teil 2 | Units: der Interpreter führt mehrere Syntaxbäume (ein Knoten ist `Unit << 32 | Index`, Unit 0 das Hauptprogramm; die Kanten tragen die Unit mit). Die Bäume holt er aus dem Parse-Cache, den sema beim Laden der Imports füllt (wie der Codegen); Funktionen, Typen und Modulvariablen heißen je Unit, ein Name wird zuerst in der Unit des Namens gesucht, dann in den anderen (flacher Namensraum). Verschachtelte und rautenförmige Importe. Berechnete `con` (Literale, Operatoren, `as`, Namen; auch vorwärts, per Fixpunkt) | 112 |

Nicht umgesetzt (rc 120): `import ... as alias`, `grant`, eine Unit ohne Quelltext im Parse-Cache
(`.lyu`), `var` mit berechnetem Startwert (Regel: `ebnf.md` 20.1, #4079), Modulaggregate (`[N]T`).
`std.alloc` bleibt ein Vertrag. Jede andere Unit der stdlib läuft als Quelltext; was sie braucht
und der Interpreter nicht kennt, endet beim Erreichen mit rc 120.

| 9 dynamische Felder | `T[]` mit `int64`, `uint64`, `f64`, `bool`, `pchar` als Element: nie angelegt oder `[]` (leer), Literal, `push`, `pop` (leer: Abbruch `pop from empty array`, rc 1, #3478), `len` (auch auf `T[N]`), Index lesen und schreiben, Übergabe an Funktionen (Zeiger; Wachstum verschiebt das Feld, ein Alias sieht es nicht) | 120 |

Nicht umgesetzt (rc 120): Elementtypen unter 64 Bit
(der Compiler kürzt beim Speichern nicht: `push` von 200 in ein `int8[]` bleibt 200), Elemente mit
Struct oder Klasse, Ansichten `a[lo..hi]`, der Typ `array`, `parallel Array`.

`==` auf `pchar` bleibt rc 120: keine Quelle legt fest, ob Zeiger oder Inhalt
verglichen werden.

### Stand Stufe 3 (#3886)

Orakel: 144 von 163 Dateien mit Urteil, keine unbekannte Abweichung
(`tests/differenz_bestand_test.sh` mit `lyxref`). Vor Stufe 3 waren es 120.

Neu unterstützt. Die Sollwerte sind gegen x86-64, arm64 und riscv64 gemessen
(`tests/lyxref/modul/modul_stufe3*.lyx`):

- Enums mit und ohne Nutzlast, auch aus Units (§10, #3840), und `==`, `!=`, `switch`.
- `match` als Anweisung und Ausdruck: Literal-, Bereichs-, Oder-, Bindungs- und
  Nutzlastmuster mit Guard.
- Interfaces, `static fn`, Operatormethoden (statisch gebunden), `Get` für `a[i]`.
- `defer` mit Block; `catch` mit den Typen `int64` und `pchar`.
- `f32` als Feld eines Structs oder einer Klasse. Die Zuweisung rundet auf 32 Bit.
  Seit #4082 runden auch Locals, Parameter, Rückgaben und Feldelemente
  (`ebnf.md` §20).
- Felder fester Länge in Structs, als Parameter und Ergebnis; Struct-Feld als
  Argument mit Kopie und Rückschreiben (#3810).
- `Map<K,V>` mit ganzzahligem Schlüssel: Literal, `m[k]`, `k in m`, `len`,
  Map-Feld mit Abbruch ohne Zuweisung (#3839).
- Klasse ohne Startwert: lokal ohne Methoden ein genulltes Objekt, sonst `null` (#3880).
- `array` ohne Elementtyp, Feldliteral als Startwert einer Modulvariablen, Typalias.
- `@addr` einer `int64`-Variable, `volatile`, `wraps`, `con`-Felder, Direktiven
  ohne Laufzeitwirkung, Attribute an Funktionen und auf Modulebene.
- `main(argc, argv)` mit `argc` = 1; `argv` bleibt ohne Urteil.
- Builtins `StrNew`, `StrFromInt`, `IntToStr`, `StrSub`, `StrEquals`, `rotl`, `rotr`,
  `memcpy`, `memset`, anonymes `mmap`, `munmap`, `write_raw` auf stdout/stderr,
  `buf_put_byte`, `buf_get_byte`.
- Die festen Konstanten `PROT_*`, `MAP_*`, `FD_NONE` und `O_*`.
- `Print` und `PrintLn` mit mehreren Argumenten.
- `pchar` an einen `int64`-Parameter einer Unit (Wert ist die Adresse).

### Rest (Stand Stufe 3)

Das jeweils erste Hindernis der 19 Dateien ohne Urteil:

| Rest | Dateien | Grund | Weg |
|---|---|---|---|
| Builtin `open` | 3 | Dateizugriff fehlt | Dateitabelle mit Sandbox |
| Builtins `cpu_id` | 2 | Ergebnis hängt an der Maschine | bleibt ohne Urteil |
| Builtins `StrAppend`, `malloc` | 2 | Speichermodell des Ergebnisses nicht nachgebaut | Semantik am Laufzeithelfer ablesen, dann nachbauen |
| Modulvariable mit berechnetem Startwert (`std.os`) | 2 | Regel in `ebnf.md` 20.1 (#4079) | Startreihenfolge im Interpreter nachbauen |
| Parameter mit Zusatz (`data.core`) | 2 | Zusatz am Parameter nicht ausgewertet | Zusatz je Art umsetzen |
| `parallel Array` | 2 | nicht umgesetzt | Vektorsemantik aus `ebnf.md` |
| `test_lexer` (`dispose`) | 1 | `dispose` fehlt | Freigabe als leere Anweisung prüfen |
| `@at`/`@packed` | 1 | Byte-Layout fehlt im Speichermodell | Speichermodell mit Versatz |
| `@overflow_check(true)` | 1 | Überlauffalle nicht umgesetzt | Falle in der Arithmetik |
| `@redundant` | 1 | dreifache Speicherung fehlt | Wähler nachbauen |
| `map_stats` (`Map` als `int64`) | 1 | Innenaufbau der Map ist nicht Teil der Sprache | bleibt ohne Urteil |

Ebenfalls ohne Urteil: `for k, v in m` über mehr als einen Eintrag, `delete m[k]`,
Tupel- und Strukturmuster, generische Methoden, `?.`, `as?`, `throw` bei
angemeldetem `defer`, `defer` mit Methodenaufruf, `import ... as`.

### Stand #4031

Orakel: 157 von 163 Dateien mit Urteil, keine unbekannte Abweichung
(`tests/differenz_bestand_test.sh` mit `lyxref`). Vor #4031 waren es 143.
Die Tabelle „Rest (Stand Stufe 3)“ gilt damit nicht mehr.

Neu unterstützt. Die Sollwerte sind gegen x86-64, arm64 und riscv64 gemessen
(`tests/lyxref/modul/modul_r1_*.lyx`):

- Funktionsnamen und Methoden als Wert (`obj.M`), Aufruf über Variable und Feld (#4027, #4038).
- Typen aus späteren Units an Modulvariablen.
- `open`, `close`, `read`, `lseek`, `write`. Erlaubt sind nur relative Pfade ohne `..`
  und Deskriptoren, die das Programm selbst geöffnet hat.
- `malloc`, `free_mem`, `StrFree`, `StrAppend`, `atomic_cas`, `dispose`.
- `ref`-Parameter mit einer lokalen Variable als Argument, `@redundant`, `@packed`.
- `@overflow_check(true)` in `main`. Ein Überlauf ergibt rc 120.
- Berechnete Startwerte von Modulvariablen ohne Aufruf.
- `parallel Array<f32>`: anlegen, Elemente, `+ - * /` und Vorzeichen auf Variablen, `.len`.
- Lambdas. Beim Anlegen erfasst `lyxref` die lokalen Variablen by value. Eine Zuweisung
  an eine erfasste Variable ergibt rc 120.
- `mmap` mit Deskriptor (`MAP_PRIVATE`, Versatz 0), `unlink`, `append` (nur ein Element;
  ein Feld derselben Elementart weist der Compiler ab, #4078).

Dazu kamen:

- `parallel for` (`std.rt.muster`): `lyxref` führt die Aufrufe aufsteigend aus. Ein Urteil
  gibt es nur, wenn jeder Ablauf dasselbe liefert. Zulässig im Rumpf: eigene Variablen,
  Steuerung, `atomic_fetch_add(@modulvariable, x)` als Anweisung und Schreiben auf
  Elemente von Feldern. Schreibt der Rumpf ein Element, muss jeder Elementzugriff `x[i]` mit
  der Laufvariable sein. Eine atomar beschriebene Variable darf der Rumpf nicht lesen.
  Alles andere ergibt rc 120, auch eine Ausgabe oder ein Aufruf.
- `cpu_id` in Units unter `std.cpu.` meldet „keine Erweiterung“. Das Programm nimmt dann den
  Software-Weg. `cpu_id` im Programm selbst bleibt ohne Urteil, ebenso ein Aufruf einer
  `std.cpu`-Funktion aus Code außerhalb von `std.`.
- `std.process.spawn_argv_raw` und damit `std.os.exec`: nur `/bin/echo`, `/bin/true` und
  `/bin/false`.
- `rotl32`, `rotr32`, die Zielkonstanten `TARGET_*` als Wert, und `feld as int64` für ein
  `con`-Feld aus Ganzzahlen.

Die Sollwerte sind gegen x86-64, arm64 und riscv64 gemessen
(`tests/lyxref/modul/modul_r2_rest.lyx`). Damit haben `examples/test_exec.lyx`,
`test_exec3.lyx`, `tests/lyx/test_hmac.lyx` und `test_sha256.lyx` ein Urteil. Einzeln
nachgemessen: 161 von 163. Den ganzen Bestandskorpus hat niemand erneut gemessen.

### Rest (Stand #4031)

| Dateien ohne Urteil | Grund |
|---|---|
| `test_meta_safe.lyx` | liest das eigene Binary (`/proc/self/exe`) |
| `test_map_stats.lyx` | liest eine `Map` als `int64`; der Innenaufbau ist nicht Teil der Sprache |
