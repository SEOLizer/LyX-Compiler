# Evidence-Driven Programming: Meilenstein 1 benutzen

Diese Anleitung zeigt, was `lyxc` im ersten Meilenstein von Evidence-Driven Programming (EDP) prüft.
Sie richtet sich an Entwickler, die Verträge in Lyx-Programme schreiben.

Status: Entwurf, Fachprüfung offen.

## Voraussetzungen

- `lyxc` für Linux x86-64
- `python3` für `tools/evidence_check.py`

## Demo ausführen

```bash
make bootstrap
tools/edp_demo.sh demo-aus
```

Das Skript übersetzt vier Fassungen von `examples/edp/demo/` unter dem Namen `app.lyx`.

| Build | Fassung | Erwartetes Ergebnis |
|---|---|---|
| 1 | `v1_gueltig.lyx` | Bericht entsteht, Freigabe `OK` |
| 2 | `v2_versteckt.lyx` | Bau scheitert mit `LYX-PERF-002`, der Pfad nennt den Helfer |
| 3 | `v3_geaendert.lyx` | Der Bericht aus Build 1 ist veraltet (`LYX-EVID-005`) |
| 4 | `v4_korrigiert.lyx` | Neuer Bericht, Freigabe `OK` |

Das Ausgabeverzeichnis enthält Quellen, Berichte und `protokoll.txt`.
Die Datei nennt Compilerversion, Commit, Zielprofil und jeden Befehl.
Das Zielprofil ist `linux-x86_64`. Die Richtlinie ist `examples/edp/demo/richtlinie.json`.

## Unterstützte Verträge

| Vertrag | Nachweis | Offen (nie `PASS`) bei |
|---|---|---|
| `@no_heap`, `@performance(max_heap: n)` | statisch, am erzeugten Code | `extern fn`, Funktionszeiger, virtuellem Aufruf, Inline-Assembler, Rekursion |
| `@no_network` | statisch, über den Aufrufgraphen | dieselben Fälle und Deskriptoren unbekannter Herkunft |
| `@performance(max_stack: n)` | obere Schranke am erzeugten Code, mit Laufzeithelfern | dieselben Fälle |
| `@performance(max_code_size: n)` | Bytes des erzeugten Codes | dieselben Fälle |
| `@stack_limit(n)` | keiner: immer `UNPROVEN` | immer |

Liegt die Schranke über der Grenze, meldet `lyxc` `UNPROVEN` und bricht den Bau ab.
Ein Überschreiten ist damit kein Gegenbeispiel.

## Zielprofile (`@portable`)

```lyx
@portable(["linux-x86_64-sysv-v1", "linux-arm64-aapcs64-v1", "linux-riscv64-lp64d-v1"])
fn f(a: int64): int64 { return a + 1; }
```

| Profil | ISA | ABI |
|---|---|---|
| `linux-x86_64-sysv-v1` | x86-64 mit SSE2 | SysV AMD64 |
| `linux-arm64-aapcs64-v1` | ARMv8.0-A | AAPCS64 |
| `linux-riscv64-lp64d-v1` | RV64GC | LP64D |

Alle drei nutzen LP64 little-endian und ein statisches ELF ohne libc, ohne Erweiterungen.
Ein eigenes Profil laden Sie mit `--target-profile=<Datei>`.

Der Bericht führt je Profil eine Verpflichtung. Das ist die Zielmatrix.
Ein Bau prüft nur sein eigenes Ziel. Die übrigen Zeilen bleiben `UNPROVEN`.
Ein unbekanntes Profil ist `UNSUPPORTED`.
Auch das gebaute Profil bleibt `UNPROVEN`: Übersetzen belegt kein gleiches Verhalten.

Ein Architekturname wie `arm64` ist ein Fehler (`LYX-EVID-011`).

## Verhalten vergleichen

```bash
tools/behaviour_compare.py app.lyx referenzen.json
tools/evidence_check.py bericht.json app --release richtlinie.json --behaviour referenzen.json -- ./lyxc app.lyx
```

Das Format der Referenzen und die Grenzfälle stehen in `docs/edp-preserve-behaviour.md`.
Mit `--behaviour` führt der Prüfer den Vergleich selbst aus.
Ohne ihn bleiben die Verpflichtungen `UNPROVEN`.

| Fall | Urteil |
|---|---|
| Abweichung | `FAIL` mit Eingabe |
| höchstens 65536 Eingaben, alle ausgeführt, keine Modulvariable, kein `import` | `PASS`, `EXHAUSTIVE` |
| Release-Schalter passen nicht zur Referenz | `UNPROVEN` mit Grund |
| sonst ohne Abweichung | `UNPROVEN`, `TESTED` |
| nicht vergleichbar | `UNPROVEN` mit Grund |

Vergleichbar sind freie Funktionen mit Ganzzahl- oder `bool`-Parametern und -Rückgabe.
Für `@portable` vergleicht das Werkzeug den x86-64-Bau mit dem Bau unter `qemu`.
Die x86-64-Zeile ist belegt, wenn jedes andere genannte Profil belegt ist.
Ein Profil unter `qemu` belegt keine echte Hardware.

## Freigeben

Den Ablauf beschreibt `docs/edp-freigabe.md`.
Jede Annahme einer erfüllten Verpflichtung tragen Sie in `accepted_assumptions` ein.

## Nachweise wiederverwenden

`tools/evidence_graph.py <alt.json> <neu.json>` vergleicht zwei Berichte.
Je Verpflichtung nennt das Werkzeug `WIEDERVERWENDBAR`, `NEUBEWERTET` oder `NEUPRUEFEN` mit Grund.

Abhängigkeiten stehen im Feld `depends` jeder Verpflichtung mit vollständiger Aufrufhülle.
Es enthält je Funktion der Hülle den Hash des Rumpfs und den Hash `residue` für alles Übrige.
Kommentare, Leerraum und die Grenzen reiner Verträge zählen nicht.

| Änderung | Folge |
|---|---|
| Rumpf eines Helfers, auch bei gleicher Signatur | alle Aufrufer neu |
| Signatur, Konstante, Struktur, Modulvariable, anderes Attribut | alle neu |
| nur eine Grenze | alte Schranke gegen die neue Grenze |
| Compiler, Schalter, Zielprofil, `.lyu` | alle neu |
| anderes Erzeugnis | `max_stack`, `max_heap`, `max_code_size` neu |
| offene Hülle oder Verpflichtung ohne `depends` | immer neu |

`--limit <Kennung>=<N>` bewertet die alte Schranke ohne Bau.
Das Werkzeug ersetzt keine Prüfung. `lyxc` prüft bei jedem Bau, und `--release` baut weiter neu.

## Grenzen

- Nur Linux x86-64 und statische Programme.
- Signal-, Interrupt- und Kernelstapel zählen nicht zum Stapelwert.
- Die Vertrauensbasis steht in `docs/edp-vertrauensbasis.md`.
- Eine Abnahmesuite ohne Fehlfreigabe ist ein Testergebnis, kein Korrektheitsbeweis.
- Ein Vergleich mit anderen Werkzeugketten fehlt. Behaupten Sie keine Alleinstellung.

## Abnahme und Messung

```bash
tests/edp_abnahme_m1_3759_test.sh
tools/edp_messen.sh 10
```

## Abnahme Meilenstein 2

```bash
tests/edp_abnahme_m2_3764_test.sh
tools/edp_wiederverwendung.sh
```

Gemessen am 2026-12-27 an einem Programm mit acht Vertragsfunktionen und zwei Helfern:

| Änderung | wiederverwendet | neu geprüft |
|---|---|---|
| keine | 8 | 0 |
| Kommentar | 8 | 0 |
| ein Helfer mit vier Aufrufern | 4 | 4 |
| eine Vertragsfunktion | 7 | 1 |
| eine Konstante | 0 | 8 |

Die Kennzahl gilt für `@no_heap`. Werte aus dem Maschinencode gelten nur bei bytegleichem Erzeugnis weiter.
Informationsfluss und Variantensuche haben eigene Abnahmen.

## Messergebnis

Gemessen am 2026-12-27 mit `lyxc` 1.3.15B auf Linux x86-64. Andere Läufe belasteten die Maschine.

| Bauzeit der Demo (10 warme Läufe) | erster Lauf | Median warm |
|---|---|---|
| ohne `--evidence-report` | 12 ms | 12 ms |
| mit `--evidence-report` | 12 ms | 13 ms |

„Warm“ heißt Wiederholung. Der Seitencache wurde nicht geleert, ein echter Kaltstart ist nicht gemessen.

Korpus: jedes Programm unter `examples/`, das ohne Vertrag übersetzt (206 Programme, 1 ausgelassen).
Eine Kopie erhält je Funktion auf oberster Ebene `@no_heap @no_network`: 230 Funktionen, 460 Verpflichtungen.

| Urteil | Anzahl |
|---|---|
| verletzt (`LYX-PERF-002`) | 334 |
| nicht beweisbar (`LYX-PERF-003`) | 14 |

| Ursache für `UNPROVEN` | Anzahl |
|---|---|
| Rekursion | 4 |
| Deskriptor kann ein Socket sein | 4 |
| Befehl nicht bestimmbar oder dynamischer Rahmen | 4 |
| `extern`-Aufruf | 1 |
| Start eines fremden Programms | 1 |

Die Verletzungen sind nicht nach Vertrag getrennt und nicht einzeln nachgeprüft.
Sie sind keine Aussage über Fehlalarme.
