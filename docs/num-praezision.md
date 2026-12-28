# Numerische Präzision mit `num`

Diese Anleitung beschreibt, wie Sie in `lyxc` eine zulässige Abweichung vorgeben.
Der Compiler wählt dann das Rechenverfahren und weist es nach.
Grundlage ist Epic #3646. Die Grammatik steht in `docs/ebnf.md`.

## Voraussetzungen

- `lyxc` ab dem Stand mit #3660, #3661 und #3662.
- Ziel: Linux x86-64, arm64, riscv64 oder lyxos.

## Erstes Beispiel

`raw` ist ein Sensorwert. Die Funktion liefert `raw / 10` als `f64`.
Die Abweichung darf höchstens 0,000001 betragen.

<!-- beispiel: sensor.lyx -->
```lyx
import std.io;

type Raw = int64 range -1000..1000;

@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: fixed, width: 32, frac: 19)
fn degrees(raw: Raw): f64 {
    var x: num := raw as num;
    var divisor: num := 10;
    return (x / divisor) as f64;
}

fn main(): int64 {
    PrintFloat(degrees(999));
    PrintStrLn(""c);
    return 0;
}
```

```
lyxc sensor.lyx --std-path=<Pfad zum Repository> -o sensor && ./sensor
```

Ausgabe: `99.900000`. `PrintFloat` rundet auf 6 Nachkommastellen.
Der berechnete Wert ist 99,89999961853027, denn Festkomma speichert 99,9 nicht exakt.
Die Abweichung beträgt etwa 0,0000004 und liegt unter der Zusage.

## Der Vertrag

`y` ist der mathematisch exakte Wert des Ausdrucks. `r` ist die Rückgabe.
Jede erfolgreiche Rückgabe erfüllt `|r - y| <= abs + rel * |y|`.
Kann der Compiler das nicht nachweisen, bricht er ab.
Kann die Laufzeit es nicht nachweisen, endet das Programm mit `panic`.

## Profile

| Profil | Schreibweise | Verhalten |
| --- | --- | --- |
| precision | `@numeric(mode: precision, bits: 24)` oder `bits: 53` | Gleitkomma nach IEEE 754, Rundung zur nächsten |
| adaptive | `@numeric(mode: adaptive, bits: 24, max_bits: 53)` | 24 Bit, bei Bedarf 53 Bit, jede Rückgabe geprüft |
| fixed | `@numeric(mode: fixed, width: 32, frac: 0` bis `31)` | 32-Bit-Festkomma |

Ein Profil gilt für eine Funktion oder, mit Semikolon am Dateikopf, für die Unit.
Die Rangfolge ist: Funktion vor Unit vor Kommandozeile.

Für die Kommandozeile entfernen Sie zuerst die Zeile `@numeric` an der Funktion.
Sonst gilt das Profil der Funktion.

```
lyxc sensor.lyx --numeric-mode=precision --numeric-precision=53 --std-path=<Pfad zum Repository>
lyxc sensor.lyx --numeric-mode=adaptive --numeric-precision=24 --numeric-max-precision=53 --std-path=<Pfad zum Repository>
lyxc sensor.lyx --numeric-mode=fixed --numeric-fixed-width=32 --numeric-fraction-bits=19 --std-path=<Pfad zum Repository>
```

`--numeric-report` gibt je Funktion den Nachweis aus.
Weist der Compiler eine Funktion ab, steht am Ende `Ergebnis: abgewiesen NUMxxx`.
Ein abgewiesener Bericht nennt keine Schranke und keinen Messwert.

## Mehrere Units

Importierte Units dürfen `num` benutzen.
Eine Unit-Direktive gilt nur in ihrer Unit.
Die Kommandozeile gilt auch für Funktionen importierter Units ohne eigenes Profil.
`--compile-unit` übersetzt `num`-Units für x86-64, arm64, riscv64 und lyxos.
Für x86-64 darf die vorkompilierte Unit (`.lyu`) nicht mit `--without-objcode` gebaut sein.
Die `.lyu` vermerkt je Funktion Profil, Vertrag, Ziel und Compilerstand.
`--unit-info` zeigt diese Vermerke.
Das Einbinden bricht in drei Fällen mit NUM005 ab:

- Die `.lyu` stammt von einem anderen Compilerstand.
- Die `.lyu` wurde für ein anderes Ziel nachgewiesen.
- Ein Profil kam von der Kommandozeile, und Sie nennen jetzt ein anderes oder keines.

Dann übersetzen Sie die Unit mit denselben Angaben neu.

Mit `--compile-unit` bricht NUM005 außerdem in zwei Fällen ab:
`@integrity(mode: scrubbed)` und `@stack_limit` an einer adaptiven Funktion.

## Attribute an `num`-Funktionen

| Attribut | Stand |
| --- | --- |
| `@wcet(N)` | zulässig; adaptive braucht `N >= 2 * (Operationen + 4 * Mul/Div)` |
| `@stack_limit(N)` | nur x86-64; der Stapel der Laufzeitprüfung zählt mit; in importierten Units nicht für adaptive |
| `@flight_crit` | nur x86-64; zulässig für precision und fixed, nicht für adaptive |
| `@dal(Stufe)` | zulässig für precision und fixed, nicht für adaptive |
| `@integrity(mode: software_lockstep)` | nur x86-64; der Rumpf rechnet zweimal, Abweichung bricht mit 133 ab |
| `@integrity(mode: scrubbed)` | nur x86-64; der Sweep prüft auch die Tabellen der adaptiven Stufen |
| `@redundant var x: num` | jeder Wert der Variablen liegt dreifach, jedes Lesen stimmt ab |
| `@redundant(register)`, `@energy`, `@critical` | NUM005 |

## Diagnosen

| Code | Bedeutung |
| --- | --- |
| NUM001 | Profil fehlt oder widerspricht sich |
| NUM002 | Eingabe passt nicht in das Format |
| NUM003 | Gegenbeispiel: der Vertrag wird verletzt |
| NUM004 | Die Analyse reicht nicht aus |
| NUM005 | Ziel oder Attribut unterstützt den Vertrag nicht |
| NUM006 | Seiteneffekt oder nicht erlaubte Operation |

## Ein Gegenbeispiel

Mit 24 signifikanten Bits ist die Zusage für diese Funktion nicht haltbar.
Der Compiler bricht mit NUM003 ab und nennt die Eingabe.

<!-- beispiel: fehler.lyx NUM003 -->
```lyx
type Raw = int64 range -1000..1000;

@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 24)
fn degrees(raw: Raw): f64 {
    var x: num := raw as num;
    var divisor: num := 10;
    return (x / divisor) as f64;
}

fn main(): int64 { return 0; }
```

## Exakte Entscheidungen an Schwellen

Der Vertrag oben bindet den Wert, nicht die Entscheidung.
`degrees(203)` darf mit `adaptive` `20,299999237060546875` liefern.
Die Zusage hält, `degrees(203) >= 20.3` ist trotzdem falsch.
Mit `@decision(exact)` vergleicht `lyxc` den mathematischen Wert mit dem Literal.

Die Zusage gilt nur für die markierte Bedingung und ihre `num`-Funktion.
Sie sagt nichts über Messunsicherheit, Hysterese oder Sensorausfall.

<!-- beispiel: entscheidung.lyx -->
```lyx
import std.io;

type Raw = int64 range -1000..1000;

@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: adaptive, bits: 24, max_bits: 53)
fn degrees(raw: Raw): f64 {
    var x: num := raw as num;
    return (x / 10) as f64;
}

fn main(): int64 {
    var raw: Raw := 203;
    @decision(exact) if (degrees(raw) >= 20.3) {
        PrintStrLn("an"c);
    }
    return 0;
}
```

Ausgabe: `an`. Ohne die Markierung bleibt die Ausgabe leer.
`lyxc` übersetzt die Bedingung in `raw >= 203` und ruft `degrees` dort nicht auf.

### Freigegeben

| Punkt | Freigabe |
| --- | --- |
| Ziele | ausführbares Programm für Linux x86-64, arm64, riscv64 und lyxos |
| Profile | precision 53, fixed 32/F, adaptive 24 nach 53 |
| Funktion | `num`-Funktion derselben oder einer importierten Unit, ein ganzzahliger Parameter |
| Bedingung | `f(x) OP Literal` mit `>=`, `>`, `<=`, `<`, `==`, `!=` |

Auch eine importierte Unit darf markierte Bedingungen enthalten.
Bei jeder Übersetzung berechnet `lyxc` die Grenze neu aus der Funktion.
Eine `.lyu` enthält dafür die Funktion samt Profil und Bereichstyp als Quelltext.
Liegt die Quelle neben der `.lyu`, gilt die Quelle.

### Grad 2

Die `num`-Funktion darf den Parameter auch quadrieren, etwa `x * x / 10`.
Höhere Grade und veränderliche Divisoren bleiben `DEC003`.
Dann gibt es keine einzelne Grenze für `x`.
`lyxc` baut stattdessen eine Vorprüfung mit exaktem Abschluss:

1. Die Funktion rechnet den Näherungswert.
2. Liegt er außerhalb zweier fester Schwellen, ist die Antwort sicher.
3. Sonst entscheidet ein Ganzzahlpolynom `P(x)`, ohne Rundung.

Die Schwellen folgen aus `@accuracy(abs:, rel:)` und dem größten Wert im Bereich.
`P(x)` muss im ganzen Bereich in `int64` passen, sonst `DEC006`.
Die Vorprüfung ruft die Funktion zweimal auf.
Deshalb ist eine solche Stelle in einer Funktion mit `@wcet` `DEC007`.

Die Vorprüfung ist nicht schneller als das Polynom allein (Messwerte unten).

### Schutzattribute

| Attribut | Verhalten mit `@decision(exact)` |
| --- | --- |
| `@flight_crit`, `@dal`, `@integrity`, `@redundant` | nicht freigegeben, `DEC007` |
| `@wcet` | gilt; gezählt wird weiter der ersetzte Aufruf |
| `@stack_limit` | gilt; gemessen wird das erzeugte Programm ohne den Aufruf |
| `@energy(N);` | gilt; es gibt nur eine Fassung des Vergleichs |

Die Sperre gilt auch für `@integrity(mode: scrubbed)` vor `unit`.
`@energy(N)` als Attribut an einer `num`-Funktion meldet `NUM005`, auch ohne `@decision(exact)`.
An der umgebenden Funktion gilt es nur für diese Funktion.

Alles andere endet mit einer Diagnose `DEC001` bis `DEC008`.
Die Grammatik und die Bedeutung der Codes stehen in `docs/ebnf.md`.
Der Aufruf entfällt, also auch seine Abbrüche.
Kann die Funktion für eine Eingabe abbrechen, meldet `lyxc` `DEC004`.

`--numeric-report` gibt je Stelle eine JSON-Zeile mit dem Plan aus.

### Linterhinweis W041

Der Hinweis nennt unmarkierte Vergleiche, die nachweislich anders entscheiden.
Er ist aus, bis Sie ihn wählen:

```
lyxc sensor.lyx --std-path=<Pfad zum Repository> -o sensor --lint -W041
```

Der Hinweis nennt die erste abweichende Eingabe.
Er ändert nichts am Programm.
Er schweigt, wenn er keinen Fall belegen kann.
Das gilt auch für Eingabebereiche über 200000 Werte.

## Messwerte

Gemessen am 2026-12-26 mit `lyxc` 1.3.14B, Stand #3661, auf Linux x86-64.
CPU: Intel Core i5-8250U. Die Maschine war belastet: Last etwa 19 bei 8 Threads.
Die Zeiten streuen deshalb stark. Vergleichen Sie Größenordnungen, keine Nachkommastellen.

Methode: `tools/num_messung.sh -r 15` baut `degrees` je Profil.
Zuerst prüft es alle 2001 Eingaben gegen die Zusage.
Nur vertragstreue Profile werden gemessen: 53 Bit, fixed 32/19, fixed 32/21, adaptive.
24 Bit sowie fixed 32/16 und 32/18 verletzen die Zusage.
Die Läufe wechseln zwischen den Profilen ab und laufen mit `taskset` auf CPU 3.

| Messgröße | 53 Bit | fixed 32/19 | fixed 32/21 | adaptive |
| --- | --- | --- | --- | --- |
| Laufzeit je Aufruf, Median (ns) | 68 | 118 | 116 | 4724 |
| Quartile (ns) | 51 bis 93 | 74 bis 269 | 98 bis 155 | 3760 bis 6647 |
| Kleinster und größter Lauf (ns) | 29 bis 300 | 43 bis 593 | 70 bis 434 | 2641 bis 8682 |
| Langsamste Eingabe, Bestzeit (ns, Median aus 3) | 24 | 55 | 48 | 11707 |
| Befehle je Aufruf | 62 | 77 | 77 | 4622 |
| Programmgröße (Byte) | 126488 | 126520 | 126520 | 155568 |
| Stack der Aufrufkette (Byte) | 88 | 72 | 72 | 5848 |
| Übersetzungszeit, Median (ms) | 1021 | 542 | 599 | 799 |
| Wiederholungen (2. Stufe) | entfällt | entfällt | entfällt | 832 von 2001 (41,6 %) |

Die Befehlszahl hängt nicht von der Last ab. Sie enthält die Messschleife.
Langsamste Eingabe: je Eingabe zählt die kleinste Zeit aus 5 Paketen.
Die Zeile zeigt davon den größten Wert.
Bestzeiten liegen unter dem Median der Laufzeit. Vergleichen Sie beide Zeilen nicht.
Unter Last wechselt die langsamste Eingabe von Lauf zu Lauf.

## Messwerte der exakten Entscheidung

Gemessen am 2026-12-26 auf Linux x86-64, Intel Core i5-8250U.
Die Maschine war belastet: Last 12 bis 35 bei 8 Threads.
Die Zeiten streuen stark. Die Befehlszahl hängt nicht von der Last ab.

Methode: `bash tools/dec_leistung.sh`, 9 Läufe je Variante, abwechselnd, auf CPU 2.
Je Lauf 2 000 000 Entscheidungen. Befehle je Entscheidung zählen die Messschleife mit.
Zeiten sind der Median mit kleinstem und größtem Lauf in Nanosekunden.

Durchsatz, gleichverteilte Eingaben:

| Variante | Befehle | ns: Median (min bis max) |
| --- | --- | --- |
| von Hand `raw >= 203` | 34,1 | 28,8 (18,0 bis 52,9) |
| markiert | 34,1 | 23,3 (18,0 bis 179,8) |
| markiert, mit Anzeigewert | 89,9 | 36,9 (29,2 bis 144,8) |
| von Hand, mit Anzeigewert | 89,9 | 35,7 (28,2 bis 216,6) |
| Wert berechnen und vergleichen | 89,4 | 45,7 (34,9 bis 235,8) |
| adaptive unmarkiert (fachlich abweichend) | 4702 | 1625 (1328 bis 1948) |
| adaptive markiert | 33,1 | 21,3 (17,2 bis 65,2) |

Ergebnis: markiert und von Hand führen gleich viele Befehle aus.
Unter x86-64 sind beide Programme byteweise gleich (`tests/dec_lauf_test.sh`).
Die Zeitunterschiede zwischen ihnen sind deshalb Rauschen.
Das gilt auch für schwellennahe Eingaben und nur Gleichheit.
Dort weichen die Befehlszahlen ebenfalls nicht ab.
Die Latenzmessung mit abhängiger Eingabekette zeigt dasselbe.

| Messgröße | markiert und von Hand | Wert und Vergleich |
| --- | --- | --- |
| Programmgröße (Byte) | 122632 | 122632 |
| Rahmen der Messschleife (Byte) | 200 | 200 |
| Übersetzungszeit, Median (ms) | 399 und 378 | 458 |
| Ersatzrechnung zur Laufzeit | keine | keine |

Die Programmgröße ist durch Seitenausrichtung gleich.
Die Übersetzungszeit schwankt mit der Last stärker als zwischen den Varianten.

Grad 2 (`x * x / 10 >= 4.9`), gleiche Methode, 7 Läufe, Last 4 bis 7:

| Variante, gleichverteilte Eingaben | Befehle | ns: Median (min bis max) |
| --- | --- | --- |
| nur `P(x)` von Hand | 39,5 | 8,3 (7,8 bis 11,5) |
| markiert (Vorprüfung) | 101,8 | 25,2 (24,2 bis 26,7) |
| Wert berechnen und vergleichen | 97,0 | 24,9 (23,9 bis 25,9) |

Der ungünstigste Pfad liegt bei `x = 7`, also bei Gleichheit.
Dort laufen beide Aufrufe und `P(x)`: 180,5 Befehle, 43,5 ns.
Das Polynom allein braucht dort 33,5 Befehle.


Mit `adaptive` (24 bis 53 Bit) rechnet die Vorprüfung deutlich länger.
Bei `x = 7` sind es 10552 Befehle je Entscheidung.
Median: 1567 ns (1471 bis 1785), 5 Läufe mit je 200 000 Entscheidungen.
