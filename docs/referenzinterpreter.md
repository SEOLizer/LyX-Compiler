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
- `Print`, `PrintLn`, `PrintInt`, `PrintStr`, `exit`, `panic`, `assert`
- Zeichenkettenliterale als Ausgabe
- Verhalten nach `ebnf.md` §20.3 für Division, Index und Überlauf

Nicht unterstützt (rc 120), Beispiele: `import`, Klassen, Enums, Generics,
Tupel, `defer`, Ausnahmen, `f32`/`f64`, dynamische und mehrdimensionale Felder,
Felder in Structs, Funktionswerte, `peek`/`poke`, `match`, benannte Argumente,
Annotationen.

Ebenfalls rc 120 bei undefiniertem Verhalten: Index außerhalb ohne Prüfung.

## Festlegungen, zu denen `ebnf.md` schweigt

Diese Regeln sind am Erzeugnis gemessen (x86-64, arm64, riscv64). Sie sind
keine Sprachentscheidung.

- Vorzeichenlos rechnen `>>`, `/`, `%` und Vergleiche nur bei einer Variable
  mit `uint`-Typ oder bei `as uintN`. Feld, Element und Aufrufergebnis rechnen
  mit Vorzeichen. `ebnf.md` §20.1 nennt das nur für `>>`.
- `for i := a to b` wertet `b` in jedem Durchlauf neu aus.
- Die Zuweisung eines Felds an ein Feld teilt den Speicher. `lyxref` weist sie
  deshalb ab, statt eine Semantik zu wählen.

## Im Differenztest

`tests/differenz_bestand_test.sh` und `tests/differenz_zufall_test.sh` bauen
`lyxref` und übergeben es als `DIFF_ORAKEL`. Hat der Interpreter ein Urteil,
ist es der Sollwert. Die Ausgabe nennt dann jede abweichende Zelle:

```text
weicht vom Interpreter ab (rc0, 0 von 6 stimmen): x86-O0=rc0+stdout ...
```

Ohne Urteil gilt die Mehrheit der sechs Zellen. Die Datei zählt dann unter
"ohne Urteil", nie als bestätigt. Die Zufallsprogramme müssen alle ein Urteil
haben.

## Ausbau

Stufe 2 (#3469) erweitert die Teilmenge in einzelnen Schritten:
Zeichenketten, Klassen mit virtueller Methodentabelle (VMT), `defer`, Ausnahmen, `f64`/`f32`, Generics,
Module. Das Maß ist die Zeile "Orakel" aus `differenz_bestand_test.sh`: die
Zahl der Dateien des Bestandskorpus mit Urteil. Ausgangswert nach Stufe 1:
68 von 163 verglichenen Dateien, 95 ohne Urteil.
