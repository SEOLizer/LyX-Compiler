# Failure-Driven Compilation: Fähigkeiten je Ziel

Stand: Entwurf, Fachprüfung offen.

Diese Seite sagt, was `lyxc` je Ziel prüft oder umsetzt. Jede Zeile nennt ihren Beleg.
Ohne Beleg gilt eine Fähigkeit als offen.
Die Eingabesprache steht in `docs/fdc-testbeschreibung.md`. Der Belegbericht steht in `docs/edp-freigabe.md`.

## Fähigkeitsmatrix

„Matrix“ meint eine Zeile in `tests/fdc/matrix.tsv`. Der Läufer ist `tests/fdc_matrix_test.sh`.

| Funktion | x86-64 Linux | arm64, riscv64 | Andere Ziele | Beleg |
| --- | --- | --- | --- | --- |
| `@redundant`, Modulvariable und Lokale | wirksam | wirksam | siehe unten | Matrix `TM01`–`TM11riscv` |
| `--verify-tmr` | wirksam | abgewiesen | offen | Matrix `TM13`–`TM15riscv` |
| `@integrity(mode: software_lockstep)` | wirksam | Übersetzung bricht ab | Übersetzung bricht ab (lyxos) | Matrix `IN01`–`IN08lyxos` |
| Pflichten D1–D5 im Belegbericht | D1 und D2 belegbar, D3–D5 offen | offen | offen | `tests/fdc_redundant_3778_test.sh` |
| Lockstep-Pflichten, `monitor` | geprüft | nicht geprüft | nicht geprüft | `tests/fdc_lockstep_3779_test.sh` |
| `stack … local` | am Erzeugnis geprüft | offen | offen | `tests/fdc_zeitbericht_3781_test.sh` |
| `time … exec`, `time … reaction` | immer `UNPROVEN` | immer `UNPROVEN` | immer `UNPROVEN` | `tests/fdc_zeitbericht_3781_test.sh` |
| Störungsversuche | Modell unter Linux | nicht geprüft | Prüfstand: offen | `tests/fdc_stoerung_3780_test.sh` |

`@redundant` übersetzt auch für `lyxos`, `wasm32`, `arm-cm` und `xtensa`.
Für diese Ziele enthält die Matrix keine Zeile zu `@redundant`. Einzeltests sind `tests/tmr_frei32_4028_test.sh`
und `tests/speicherregionen_2908_test.sh`. Andere Ziele wie `win64` haben keinen Beleg in der Matrix.

## Grenzen von `@redundant`

- Modulvariable: drei Zellen im Abstand 4096 Byte.
- Lokale Variable: drei Plätze direkt hintereinander im Rahmen. Ein Defekt über zwei Plätze trifft zwei Kopien.
- Der Lesezugriff stimmt ab und schreibt die Mehrheit zurück. Ohne Mehrheit bricht das Programm ab.
- Zwei gleich beschädigte Kopien oder eine falsche Quelle setzen sich durch.
- Pflicht D5 (physische Trennung) bleibt `UNPROVEN`.

## Grenzen von `software_lockstep`

- Nur der Rückgabeausdruck wird zweimal gerechnet. Adaptive `num`-Funktionen rechnen laut `docs/ebnf.md` den ganzen Rumpf zweimal; der Bericht belegt das nicht.
- `integrity_return` ist nur belegt, wenn vor jedem `return`-Vergleich eine zweite, byte-gleiche Rechnung im Erzeugnis steht.
- Liest der Rückgabeausdruck eine Modulvariable, bleibt die Pflicht `UNPROVEN`.
- Zwischenwerte, Steuerfluss und Eingaben bleiben einfach. Der Bericht führt sie als eigene, offene Pflichten.
- Beide Rechnungen nutzen dieselben Eingaben, Formel, Zeitbasis, Speicher und Übersetzer.

## Diagnose

Jede offene oder verletzte Pflicht aus `--fdc-model` meldet `LYX-FDC-007`.
Die Meldung nennt Regel, Symbol, Quellzeile, Eingabedomäne, Ziel, direkte Aufrufer und einen Reparaturhinweis.
Die erste Zeile nennt die fehlende Prämisse oder die verletzte Bedingung.
Aufrufer aus anderen Units nennt die Meldung nicht.

Programm `d.lyx`:

```lyx
fn halb(n: u32): u32 { return n / 2; }
fn main(): int64 { return halb(8) as int64; }
```

Beschreibung `d.fdc`:

```fdc
model diagnose version 1
symbol d.halb
input n: u32 [0 .. 9]
time lauf exec 50 us
```

`lyxc d.lyx -o d --fdc-model d.fdc` meldet die Zeitpflicht als offen und nennt `main` als Aufrufer.

## Pilot

Profil `pilot-x64-v1`: x86-64 Linux, SysV, statisches ELF. `lyxc` hat dafür keinen eigenen Schalter.
Quellen und Pflichtliste stehen in `tests/fdc/pilot/`. Der Test ist `tests/fdc_pilot_3775_test.sh`.

| Messwert (ein Entwicklungsrechner, 2026-12-27, `lyxc` 1.3.15B, SHA-256 `2e15f4e99069136b…`) | Wert |
| --- | --- |
| Testvektoren Kapazität / Timeout | 2176 / 288, alle richtig |
| Übersetzen mit Prüfung (Kapazität / Zeit) | etwa 110 ms / 125 ms, Spitzenspeicher 31208 kB / 34404 kB |
| Erzeugnis Kapazität / Zeit | 126760 B / 130696 B |
| Lokaler Stack (`kap` / `passt` / Zeitschritt) | 72 / 64 / 72 B |
| Laufzeit 2176 / 288 Vektoren | etwa 45 ms / 10 ms |
| Offene Nachweise, je Ursache | 0, keine Ursache |
| Fehlalarme an den korrigierten Varianten | 0 |
| Monitorgröße | nicht getrennt messbar: die Prüfung ist Teil des Programms (Erzeugnis Zeit 130696 B) |

Die Zahlen sind Messungen, keine Zusagen.

## Zielbindung

```bash
tools/fdc_zielvergleich.py beleg  kap.lyx kap.jsonl --ziel arm64 --out kap.arm64.json
tools/fdc_zielvergleich.py pruefe kap.arm64.json kap.lyx kap.jsonl --ziel arm64
```

Referenz ist der x86-64-Bau, Kandidat der Bau für das Ziel. Beide lesen dieselben Eingabezeilen.
Beobachtet werden die Ausgabe mit ihrer Reihenfolge und der Exit-Code.
Fristen, Hardwareeffekte und Wirkungen außerhalb der Ausgabe bleiben **offen**.

Der Beleg nennt Ziel, Laufzeit, Compiler-Build, Schalter, Quellen, Eingaben und beide Artefakthashes.
`pruefe` baut und läuft erneut. Jede Änderung eines dieser Werte macht den Beleg ungültig.
Vor jeder Aussage zu arm64 oder riscv64 läuft die Probe zu #3638. Schlägt sie fehl, ist der Pfad gesperrt.

| Ergebnis | Bedeutung |
| --- | --- |
| `EXAKT` | Referenz und Kandidat sind bytegleich |
| `STICHPROBE` | die gegebenen Eingaben verhalten sich gleich |
| `abweichend` | der Lauf meldet den kleinsten gefundenen Ablauf |
| `OFFEN` | kein Vergleich möglich |

Einen vollständigen endlichen Vergleich einzelner Funktionen liefert `tools/behaviour_compare.py` mit `@portable`.

Zielmatrix des Piloten, gemessen am 2026-12-27:

| Vertrag | Backend, ABI | Laufzeit | Ergebnis |
| --- | --- | --- | --- |
| Kapazität, Timeout | x86-64, SysV | Linux | Pflichten nach `tests/fdc/pilot/pflichten.tsv` |
| Kapazität (2176 Ereignisse), Timeout (288) | arm64, AAPCS64 | `qemu-aarch64` | `STICHPROBE`, gleich |
| Kapazität (2176 Ereignisse), Timeout (288) | riscv64, LP64D | `qemu-riscv64` | `STICHPROBE`, gleich |

Die Pflichten des x86-64-Piloten gelten nicht für arm64 oder riscv64. Läufe auf echter Hardware sind offen.

## Störungsversuche

`bash tools/fdc_stoerung.sh <vertrag.fdc> <programm>` erzeugt Versuche aus Vertragsgrenzen.
Ein Beispiel steht in `tests/fdc/stoerung/`.
Jeder Versuch erhält eine Klasse: `toleriert`, `erkannt_behandelt`, `erkannt_falsch`,
`unerkannt_falsch`, `abbruch` oder `nicht_auswertbar`.
Eine nicht erreichte Störstelle oder eine nie gelaufene Prüfung zählt nicht.
Versuche an einem physischen Prüfstand sind offen.
