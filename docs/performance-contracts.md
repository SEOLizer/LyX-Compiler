# Ressourcengrenzen mit `@performance`

Stand: Entwurf, Fachprüfung offen. Zielgruppe: Sie schreiben Lyx-Programme für x86-64 Linux.
Die Entwurfsentscheidungen stehen in `docs/pc-spezifikation.md`.

Mit `@performance` legen Sie Ressourcengrenzen für eine Funktion fest.
`lyxc` prüft die Grenzen am fertigen Maschinencode.
Ohne Beleg für eine Grenze entsteht kein Programm.

## Grenzen

| Schlüssel | Grenze für | Einheit |
|---|---|---|
| `max_stack` | Stapel ab dem Aufruf, mit Helfern und Rücksprungadressen | Byte |
| `max_heap` | Summe der angeforderten Bytes entlang eines Pfades | Byte |
| `max_code_size` | Maschinencode | Byte |
| `max_rodata` | Konstanten (`con`, `let`, Literale) | Byte |
| `max_static` | beschreibbare Daten (`var`, Laufzeitzellen) | Byte |

Mit `scope: "closure"` zählen auch alle gerufenen Funktionen. Das ist die Vorgabe.
Mit `scope: "local"` zählt bei Code und Daten nur die Funktion selbst.

## Voraussetzungen

- Sie bauen ein statisches Programm für x86-64 Linux.
- Auf AArch64 und RISC-V Linux prüft `lyxc` nur `max_stack` und `max_code_size`, siehe [Zielmatrix](#zielmatrix).
- Andere Ziele, `--emit=obj` und `--shared` weist `lyxc` ab. Zu `--compile-unit` siehe [Zielmatrix](#zielmatrix).

## Grenze festlegen und prüfen

1. Schreiben Sie die Grenze vor die Funktion.

```lyx
@performance(max_stack: 256, max_heap: 0)
fn pfad(n: int64): int64 { return n + 1; }

fn main(): int64 { return pfad(1) - 2; }
```

2. Übersetzen Sie das Programm mit `--explain-performance`.

```bash
lyxc programm.lyx -o programm --explain-performance
```

Sie sehen je Grenze den Wert, die Grenze, den Status und die Nachweisklasse.

## Variante je Funktion wählen

Mit dem Schlüssel `variant` legen Sie fest, wie `lyxc` die Schleifen einer Funktion übersetzt.
Er gilt für freie Funktionen und Methoden auf x86-64 Linux.

```
@performance(variant: "unroll2")
fn summe(p: int64, n: int64): int64 { ... }
```

| Wert | Wirkung |
|---|---|
| `"scalar"` | eine Kopie je Schleife, keine Vektorfassung |
| `"unroll2"`, `"unroll4"` | zwei oder vier Kopien je Schleife, keine Vektorfassung |
| `"vector"` | Vektorfassung, wo die Vorbedingungen der Schleife gelten |

Entrollt werden `while`, `for ... to` und `for (...; ...; ...)`.
Ganze-Feld-Operationen auf Vektortypen ändert der Schalter nicht.

`lyxc` bricht in diesen Fällen ab:

- Keine Schleife der Funktion lässt `"unroll2"`, `"unroll4"` oder `"vector"` zu (`LYX-PERF-005`).
- Dieselbe Funktion trägt `@energy` oder `@flight_crit` (`LYX-PERF-001`).

`@energy(N);` mit Semikolon ist eine Vorgabe für den Bereich. Dann gilt `variant`.

Eine Schleife mit Überlaufprüfung, `limit(N)` oder schmalerem Sammler bleibt skalar.
Schleifen, die sich nicht vektorisieren lassen, bleiben bei `"vector"` skalar.
Das Protokoll nennt je Schleife die Gründe.

Zeigen Sie das Protokoll mit diesem Befehl an:

```bash
lyxc programm.lyx -o programm --explain-performance
```

`--perf-report` schreibt dieselben Zeilen in den Bericht.

## Heapgrenze größer 0

`max_heap: N` zählt die angeforderten Nutzbytes je Aufruf, entlang des teuersten Pfades.
Freigeben verringert die Summe nicht. Bei `realloc_mem` zählt die ganze neue Größe.
`lyxc` zählt Allokatoraufrufe aus `std.alloc`, `mmap` und lokale Felder auf dem Heap.
`MemPoolCreate` zählt; `MemPoolAlloc` liegt darin.

`lyxc` meldet `LYX-PERF-003` (unbekannt) bei:
nicht konstanter Größe, Schleife ohne Schranke, Rekursion, Methodenaufruf,
Funktionszeiger und jeder Anforderung, die `lyxc` selbst erzeugt, etwa bei Zeichenketten.
Spitzenbelegung und Verwaltungsaufwand zählen nicht.

Test: `tests/pc_heap_3749_test.sh`.

## Variante suchen lassen

Mit `--perf-search=bounded` baut `lyxc` mehrere Fassungen und wählt eine aus.
Gesucht wird nur für Funktionen mit `@performance`, mit Schleife und ohne eigenes `variant`.
Die Vorgabe ist `off`. Die Grenzen werden auch dann geprüft.

1. Übersetzen Sie das Programm.

```bash
lyxc programm.lyx -o programm --perf-search=bounded --explain-performance
```

Sie sehen je Kandidat Größe, Stapel und Schätzung. Die letzte Zeile nennt die Wahl.

`lyxc` wählt so:

1. Nur Kandidaten, die alle Grenzen einhalten.
2. Bei `target_cycles` zuerst die Treffer, dann die kleinste Überschreitung.
3. Danach die Reihenfolge aus `prefer`. Vorgabe: `cycles`, `code_size`, `stack`.
4. Bei Gleichstand die erste Fassung der Reihenfolge `normal`, `scalar`, `vector`, `unroll2`, `unroll4`.

Eine Gruppe verbindet Funktionen über gemeinsame Aufrufe.
Hat eine Gruppe höchstens 25 Kombinationen, prüft `lyxc` alle.
Größere Gruppen erhalten vier Images, zuerst die einheitlichen. `link_limit` im Zielprofil ersetzt beide Regeln.
Ein gemeinsamer Helfer zählt in der Größe eines Vertrags einmal.
Sind mehrere Kombinationen gültig, entscheidet die Rangfolge der Verträge in der Reihenfolge ihrer Namen.
Weitere Kombinationen stehen als `NOT_EXPLORED` im Protokoll, mit `search_complete: false`.
Ohne Treffer meldet `lyxc` `LYX-PERF-005`. Das beweist nicht, dass keine Fassung passt.

Ein Helfer ohne eigenes `@performance` bekommt keine Variante.
Geben Sie ihm zum Beispiel `@performance(prefer: ["code_size"])`.

## Zeitziel schätzen

`target_cycles` ist ein weiches Ziel. Mit `evidence: "estimate"` braucht es ein Zielprofil. Zu `"measured"` siehe „Messen“.

```lyx
@performance(target_cycles: 1500, evidence: "estimate")
```

Das Zielprofil ist eine Textdatei mit Zeilen `schlüssel = wert`.
Pflicht sind `id`, `version`, `arch = x86_64` und die Kosten
`cost.default`, `cost.mem`, `cost.mul`, `cost.div`, `cost.branch`, `cost.call`, `cost.simd`.
Ein Beispiel liegt in `examples/performance/demo.profile`.

```bash
lyxc programm.lyx -o programm --target-profile=demo.profile
```

Die Schätzung summiert die Befehlskosten am erzeugten Code mal Schleifendurchläufe.
Beide Zweige eines `if` zählen mit. Sie ist kein Zeitnachweis.

| Ergebnis | Bedeutung |
|---|---|
| `TARGET_MET` | Schätzung bis zum Ziel |
| `TARGET_MISSED` | Schätzung über dem Ziel |
| `TARGET_UNKNOWN` | kein Profil, keine feste Schleifenzahl, Laufzeithelfer oder indirekter Aufruf |

Bei `TARGET_MISSED` und `TARGET_UNKNOWN` meldet `lyxc` die Warnung `LYX-PERF-007`.
Mit `block_missed = true` im Profil bricht der Build ab.
`max_cycles` weist `lyxc` immer mit `LYX-PERF-004` ab. Ein Modell ersetzt keine Schranke.

## Demo: XOR über 32 Wörter

Die Dateien liegen in `examples/performance/`.
Gemessen mit lyxc 1.3.15B, Linux x86-64, Intel i5-8250U, Profil `demo.profile`.

| Datei | Grenze | Ergebnis |
|---|---|---|
| `xor_groesse.lyx` | `max_code_size: 160` | `scalar`, 154 B. `normal` (322 B) und `unroll2` (210 B) passen nicht |
| `xor_zeit.lyx` | `target_cycles: 1500` | `scalar`, geschätzt 1353 Zyklen, 154 B |
| `xor_hart.lyx` | `max_cycles: 500` | Abbruch mit `LYX-PERF-004` |

`lyxc` prüfte alle fünf Kombinationen.
Vor der vollständigen Prüfung dauerte die Suche mit vier Images im Mittel aus sieben Läufen 15 ms, ohne Suche 9 bis 10 ms (Rechner nicht im Leerlauf).
Die Fassung `vector` erzeugt denselben Code wie `scalar`, weil `lyxc` diese Schleife nicht vektorisiert.
Abweichung zum besten getesteten Kandidaten nach Modell: 0 %.
Gemessene Zeiten der Demo stehen unter „Messen“.

## Suche zwischenspeichern

```bash
lyxc prog.lyx -o prog --perf-search=bounded --perf-cache=prog.pcc
```

Die Datei speichert die Messwerte je Kandidat, nie ein Urteil.
`lyxc` prüft das ausgelieferte Image bei jedem Bau neu.

| Änderung seit dem letzten Bau | Wirkung (`--explain-performance`) |
|---|---|
| keine | `cache: Treffer`, keine Kandidaten werden gebaut |
| nur Grenzwerte | `cache: Grenzen neu bewertet`; passt nichts, sucht `lyxc` neu |
| Quelle, Abhängigkeit, Schalter, Zielprofil, Messung oder `lyxc` | `cache: verfehlt`, neue Suche |

`--perf-fast` baut bei `verfehlt` zuerst nur den letzten Gewinner.
Passt er, meldet `lyxc` `search_complete: false`. Nehmen Sie den Schalter nicht für Freigaben.
Sinkt die Reserve zu einer Grenze, steht eine Zeile `hinweis: performance: Reserve … schrumpft` in der Ausgabe.
`lyxc` erkennt seine eigene Änderung an Version und Dateigröße, nicht am Inhalt.

Gemessen an `xor_groesse.lyx`, Mittel aus sieben Läufen, Rechner unter Last (etwa 4,9):
ohne Suche 21 ms, Suche mit leerem Cache 31 ms, Suche mit Treffer 17 ms.

Test: `tests/pc_cache_3744_test.sh`.

## Zielmatrix

`lyxc` prüft alle Verträge nur für statische Programme auf Linux x86-64.
Auf AArch64 und RISC-V Linux prüft es `max_stack` und `max_code_size`, jede andere Angabe bricht mit `LYX-PERF-001` ab.
Ein Ruf in Laufzeit- oder Fremdcode, ein Sprung über ein Register und Rekursion lassen den Vertrag scheitern (`LYX-PERF-003`).
Jedes weitere Ziel, `--format=pe` und `--format=macho` brechen mit `LYX-PERF-001` ab.
Die angenommenen Programme laufen im Test unter `qemu`, eine Messung auf echter Hardware gibt es nicht.
`tools/perf_matrix.sh` baut mehrere Ziele, je mit eigenem Image und Bericht.
Ein abgewiesenes Ziel sperrt die Matrix.

```bash
tools/perf_matrix.sh ./lyxc prog.lyx aus x86_64 arm64
```

Funktionen importierter Units zählen im Image des Verbrauchers mit.
`--compile-unit` schreibt Verträge an öffentlichen freien, nicht generischen Funktionen in die `.lyu`.
Verträge an anderen Funktionen brechen mit `LYX-PERF-001` ab.
Einen Nachweis aus der `.lyu` gibt es nicht: Wer eine solche `.lyu` ohne Quelle importiert, erhält `LYX-PERF-003` (Status unbekannt).
Bauen Sie den Verbraucher gegen die `.lyx`. Dann prüft `lyxc` den Vertrag im fertigen Programm.

Tests: `tests/pc_matrix_3745_test.sh`, `tests/pc_fremd_3745_test.sh`.

## Messen

`evidence: "measured"` wertet eine Messung aus. `lyxc` führt kein Programm aus.
Ihr Programm misst selbst, wenn es mit dem Argument `messen` startet.
Vorlage ist `examples/performance/xor_mess.lyx`. Es braucht den Kerntaktzähler (`perf_event_open`).

1. Bauen Sie die Kandidaten und den Messauftrag.

```bash
mkdir -p kand
lyxc xor_mess.lyx -o xm --perf-search=bounded --perf-kandidaten=kand --perf-auftrag=auftrag
```

2. Messen Sie auf einem festen Kern.

```bash
tools/perf_messen.sh auftrag ergebnis kand 2
```

Die Rohwerte liegen neben der Datei `ergebnis`.

**Zurückgehaltene Eingaben prüfen.** Messen Sie denselben Kandidaten mit Eingaben, die nicht in die Auswahl eingehen, und wenden Sie die Regel an.

```bash
tools/perf_messen.sh auftrag abnahme kand 2 abnahme
tools/perf_messen.sh --abnahme auftrag ergebnis abnahme
```

Die Regel steht vor der Messung fest: Das größte p99 der zurückgehaltenen Eingaben ist höchstens 105 % des größten p99 der Auswahlmessung, und beide halten das Ziel ein.
Die Entscheidung mit den Prüfsummen der Messdateien steht in `abnahme.entscheid`.
`lyxc --perf-messung` überliest Zeilen aus dem zurückgehaltenen Korpus.

**Stapel messen.** `tools/perf_stapel.sh` führt den ersten Aufruf der Funktion unter `gdb` aus und hängt `stack=N` an die Ergebnisdatei.
Es braucht x86-64 und die Karte `<programm>.map` aus `--map-file`.
Der Wert ist eine Beobachtung. Er kann eine zu kleine statische Schranke aufdecken (`LYX-PERF-008`), aber keine Schranke belegen.

```bash
lyxc prog.lyx -o prog --map-file --perf-auftrag=auftrag
tools/perf_stapel.sh auftrag ergebnis prog
```

**Cross-Build.** Auf AArch64 und RISC-V schreibt `--perf-auftrag` den Auftrag für `target_cycles` mit `evidence: "measured"`.
Messen Sie das erzeugte Programm mit `tools/perf_messen.sh` auf dem Zielgerät.
Bauen Sie dann mit `--perf-messung`. Ohne Auftrag und ohne Messung bricht der Bau mit `LYX-PERF-001` ab.
Eine Messung auf echter AArch64- oder RISC-V-Hardware gab es nicht.

3. Bauen Sie mit dem Ergebnis.

```bash
lyxc xor_mess.lyx -o xm --perf-search=bounded --perf-messung=ergebnis --explain-performance
```

Je Eingabeklasse zählt das p99 am Rang `ceil(0,99 × n)`; das Ziel prüft die größte Klasse.
Gemessene Werte innerhalb von 5 % gelten beim Ranking als gleich.
Die Messung gilt nur für denselben Code-Hash. Sonst bleibt `TARGET_UNKNOWN`.
`TARGET_UNKNOWN` gilt auch ohne Kerntaktzähler, bei zu großem Messrahmen und unter 1000 Werten.
Der Messrahmen (Zählerlesen) steckt in den Werten und steht als `rahmen` im Ergebnis.
Jeder Kandidat liefert auch den Durchsatz (`durchsatz=`, Takte je Aufruf am Stück).
`lyxc` wertet ihn nicht aus. Die Kandidaten laufen nacheinander, nicht verschränkt.
`lyxc` meldet `LYX-PERF-008` in zwei Fällen:

- Ein Stapelwert (`stack=N`) liegt über der statischen Schranke.
- Bei `max_heap: 0` nennt die Datei eine Speicheranforderung (`heap_anforderungen=N`, größer als 0).

Größere Heapgrenzen vergleicht `lyxc` nicht: Die Grenze zählt angeforderte Bytes, eine Beobachtung sieht auch die Verwaltung des Allokators.
Das Gegenbeispiel steht danach neben der Ergebnisdatei:
`<ergebnis>.gegenbeispiel` mit Artefakt-Hash, Werten, Compilerversion und den Messzeilen (Zähler, Eingabe), und `<ergebnis>.<hash>.code` mit dem geprüften Code.
`tools/perf_messen.sh` erzeugt diesen Wert noch nicht; tragen Sie ihn selbst ein.
Eine Zyklenschranke gibt es nicht; `max_cycles` erfüllt eine Messung nie.

Gemessener Lauf (Intel i5-8250U, Kern 2, Governor `powersave`, Last etwa 3,5, 30000 Werte je Klasse, Messrahmen etwa 100 Takte):

| Kandidat | größtes p99 | Median |
|---|---|---|
| `normal` (`unroll4`) | 544 | 349 bis 353 |
| `scalar` und `vector` | 531 | 352 bis 356 |
| `unroll2` | 532 | 349 bis 350 |

`lyxc` wählt `scalar`. Die p99-Werte liegen innerhalb des Rauschens; ein Tempovorteil ist nicht belegt.
An denselben Daten ist das Verhältnis zum schnellsten p99 zwangsläufig 1,00.
Die Zahl aus einer unabhängigen Wiederholungsmessung steht in `docs/pc-abnahme.md`.
Einen zurückgehaltenen Eingabekorpus gibt es noch nicht (offen in #3742).

### Modell kalibrieren

`tools/perf_kalibrieren.sh ./lyxc demo.profile 2` passt einen Faktor an zwei Funktionen an.
Es prüft ihn an zwei Kontrollfunktionen. Ergebnis auf demselben Rechner:

| Funktion | Rolle | Modell | gemessen (Median ohne Rahmen) | Abweichung nach Faktor 0,176 |
|---|---|---|---|---|
| `xor` | anpassen | 1443 | 261 | -3 % |
| `summe_mul` | anpassen | 1551 | 265 | +3 % |
| `und_oder` | Kontrolle | 1515 | 270 | -1 % |
| `zweimal` | Kontrolle | 2667 | 290 | +62 % |

Das Modell rechnet Befehle nacheinander. Ein Prozessor führt unabhängige Zugriffe gleichzeitig aus.
Nehmen Sie die Schätzung darum nur zum Vergleich ähnlicher Fassungen.

## Fehlermeldungen

| Code | Bedeutung | Was Sie tun |
|---|---|---|
| `LYX-PERF-001` | Vertrag ungültig oder Ziel nicht unterstützt | Schlüssel, Wert und Ziel prüfen |
| `LYX-PERF-002` | Grenze nicht eingehalten | Die Funktion ändern oder die Grenze anheben |
| `LYX-PERF-003` | Ressourcenbedarf unbekannt | Die genannte Aufrufkante entfernen |
| `LYX-PERF-004` | Keine Zyklenschranke | `target_cycles` statt `max_cycles` verwenden |
| `LYX-PERF-005` | Keine Variante passt | Budget oder Funktion ändern; Protokoll lesen |
| `LYX-PERF-007` | Zeitziel verfehlt oder unbekannt | Schleife begrenzen oder Ziel anpassen |
| `LYX-PERF-006` | Geschriebene Datei weicht in Code oder Daten ab | Erneut bauen und den Fehler melden |

Methodentabellen und in den Code eingebettete Meldetexte zählen als `max_rodata`.

Unbekannt bleibt der Bedarf unter anderem bei: `extern fn`, Funktionszeigern,
virtuellen Aufrufen, `asm`, Rekursion, geschachtelten Funktionen und `throw` über `try`.

Meldet `lyxc` „UNPROVEN“, dann liegt die obere Schranke über der Grenze.
Die Schranke belegt nicht, dass das Programm die Grenze verletzt.

## Freigabe prüfen

Ein Bericht ohne Verpflichtung wird gesperrt.

1. Schreiben Sie den Bericht beim Bauen.

```bash
lyxc programm.lyx -o programm --perf-report bericht.json
```

2. Prüfen Sie Bericht und Programm mit der Version Ihres Compilers.

```bash
python3 tools/evidence_check.py bericht.json programm --freigabe 1.3.15B
```

Die Ausgabe beginnt mit `OK`, `STALE`, `GESPERRT` oder `ERROR`.
Nur `OK` gibt das Programm frei.

## Was die Zahlen nicht enthalten

- Stapel von Signalbehandlern, anderen Threads und des Kernels.
- Stapelargumente, die der Aufrufer ablegt. Der Bericht nennt sie getrennt.
- Gesicherte Rechenzeit. `max_cycles` weist `lyxc` ab; `target_cycles` ist nur eine Schätzung.
- Verträge aus Units, die nur als `.lyu` vorliegen.

`max_rodata` und `max_static` sind obere Schranken.
Bei Datenobjekten unbekannter Art zählt `lyxc` die Bytes in beiden Grenzen.

## Abnahmematrix der Stufe 1

| Erwartung | Test |
|---|---|
| Grenze genau erreicht besteht, ein Byte darunter nicht (Stack, Heap 0, Code) | `tests/pc_bilanz_3732_test.sh` |
| Dasselbe für Konstanten und statische Daten | `tests/pc_daten_3735_test.sh` |
| Allokation mit 0 Byte nur im Fehlerpfad scheitert | `tests/pc_bilanz_3732_test.sh` |
| Zwei Helfer nacheinander: Maximum, Beispiel mit 216 Byte | `tests/pc_bilanz_3732_test.sh` |
| 100 Byte Code und 8192 Byte Konstanten: nur die Datengrenze lehnt ab | `tests/pc_daten_3735_test.sh` |
| Zwei Verträge mit gemeinsamem Helfer: je Vertrag einmal | `tests/pc_bilanz_3732_test.sh` |
| Verändertes Abbild und geänderte Bibliothek ungültig | `tests/pc_bericht_3736_test.sh` |
| Offene Aufrufkante ist nie `PASS` | `tests/aufrufgraph_3731_test.sh` |
| Restlängen ohne zusätzliche Zugriffe | offen |
| Protokoll je Variantenregel | offen |
| Gemessener Stapel (gdb) bleibt unter der Bilanz | `tests/pc_schritt_3731_test.sh` |

## Aufwand beim Übersetzen

Gemessen mit lyxc 1.3.15B, Linux x86-64, Median aus 15 Läufen, Rechner nicht im Leerlauf.

| Programm | ohne Vertrag | mit Vertrag |
|---|---|---|
| ohne Importe | 3,9 ms | 4,6 ms |
| mit `import std.io` | 85 ms | 106 ms |
