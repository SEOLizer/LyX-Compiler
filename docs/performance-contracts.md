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
| `max_heap` | Speicheranforderungen; nur `0` ist erlaubt | Byte |
| `max_code_size` | Maschinencode | Byte |
| `max_rodata` | Konstanten (`con`, `let`, Literale) | Byte |
| `max_static` | beschreibbare Daten (`var`, Laufzeitzellen) | Byte |

Mit `scope: "closure"` zählen auch alle gerufenen Funktionen. Das ist die Vorgabe.
Mit `scope: "local"` zählt bei Code und Daten nur die Funktion selbst.

## Voraussetzungen

- Sie bauen ein statisches Programm für x86-64 Linux.
- Andere Ziele, `--compile-unit`, `--emit=obj` und `--shared` weist `lyxc` ab.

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

## Fehlermeldungen

| Code | Bedeutung | Was Sie tun |
|---|---|---|
| `LYX-PERF-001` | Vertrag ungültig oder Ziel nicht unterstützt | Schlüssel, Wert und Ziel prüfen |
| `LYX-PERF-002` | Grenze nicht eingehalten | Die Funktion ändern oder die Grenze anheben |
| `LYX-PERF-003` | Ressourcenbedarf unbekannt | Die genannte Aufrufkante entfernen |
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
- Rechenzeit. `max_cycles` und `target_cycles` weist `lyxc` ab.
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
