# Evidence-Driven Programming: Bestand vor dem ersten Paket (#3751)

Diese Referenz trennt, was lyxc heute hat, von dem, was die fünf Konzepte planen.
Gemessen mit lyxc 1.3.9A, Quellstand 15cfb32e3, Linux x86-64.
Status: Entwurf, Fachprüfung offen.

Die Tabellen erzeugt `tools/edp_inventur.py` (`attribute`, `wirkung`, `schalter`).

## Vorhandene Teilinventuren

| Thema | Dokument |
|---|---|
| Rechte, Seccomp, Landlock je Capability (#3665) | `docs/cdc-registry.md` |
| Effektquellen je Builtin, Startcode, `std.fs` (#3666) | `docs/cdc-effektquellen.md` |
| Typidentität, Senken, Quellen (#3705) | `docs/ifc-bestand.md` |
| Stack, Heap, Abbild, Varianten (#3728) | `docs/pc-bestand.md` |

## Prämisse aus Konzept Abschnitt 3

Die Prämisse stimmt. Die Quelle liegt nicht im Repository.
Die Wiki-Seite `lyx_-_programmiersprache:sprache:attributes-pragmas` sagt wörtlich:

> Attribute verändern nie die Semantik des Programms für korrekte Eingaben — sie sind Zusatzinformationen für den Compiler, nicht für den Laufzeit-Interpreter.

In `docs/ebnf.md` und `docs/` ergab die Suche keinen solchen Satz.
Die Regel gilt heute nicht ausnahmslos.
`@packed` ändert für ein gültiges Programm den Wert von `sizeof` (6 gegen 5 laut Wiki, hier nicht nachgemessen).
`1.0 / 0.0` endet ohne Attribut mit 0, unter `@flight_crit` mit 134 (gemessen).
Ein neues Attribut wie `@decision(exact)`, das Ergebnisse ändert, widerspräche der Regel.
Dieselbe Seite führt weitere veraltete Angaben: `@stack_limit` ohne Arrays im Rahmen und `@integrity` „ohne Wirkung“.

## Befunde

Jeder Befund ist ein Kandidat für ein eigenes Issue.

- Die meisten Attribute werden an `struct`, Typalias (#3706) und globaler Variable kommentarlos angenommen.
- `@stack_limit` an einer Methode und vor einem `struct` wird seit #3706 abgewiesen. Vorher wurde es angenommen und nicht geprüft.
- `@wcet` vor globaler Variable oder Alias prüft nichts.
- Vor einer Anweisung melden viele Attribute `undefined function` oder `undefined symbol` statt des Ortsfehlers.
- `@jni` an `fn` meldet „kennt nur class und method“, ein Feld meldet nur `expected IDENT, got @`.
- `@redundant` an einer lokalen Variablen wird angenommen. Die Wiki-Seite sagt, der Compiler lehne das ab.
- `--check-binary` prüft die Lizenzsektion, keine Programmeigenschaft, und endet hier mit 0 trotz Fehlermeldung.

## Attribute je Position

`ja` heißt angenommen, nicht wirksam. `ja, W` heißt angenommen mit Warnung.
`@allow` ist eine Linterangabe. `@preserve_behaviour`, `@no_heap` und `@tippfehler` sind Gegenproben.

| Attribut | fn | Methode | struct | Alias | Feld | global var | lokal var | Anweisung |
|---|---|---|---|---|---|---|---|---|
| `@export` | ja | ja | ja | ja | F1 | ja | F2 | F3 |
| `@packed` | ja | ja | ja | ja | F1 | ja | F4 | F5 |
| `@redundant` | ja | ja | ja | ja | F1 | ja | ja | F6 |
| `@volatile` | F7 | ja | F7 | F7 | F1 | ja | ja | F8 |
| `@align(8)` | ja | ja | ja | ja | F1 | ja | ja | F9 |
| `@energy(3)` | ja | ja | ja | ja | F1 | ja | ja | ja |
| `@cpu(avx2)` | ja | ja | ja | ja | F1 | ja | ja | ja |
| `@fastpath` | ja | ja | ja | ja | F1 | ja | F10 | F11 |
| `@big_endian` | ja | ja | ja | ja | ja | ja | F12 | F13 |
| `@capabilities([system.exit])` | ja | ja | ja | ja | F1 | ja | F14 | F15 |
| `@jni("x")` | F16 | ja | F16 | F16 | F1 | F16 | F17 | F18 |
| `@lifecycle("x")` | ja | ja | ja | ja | F1 | ja | F19 | F20 |
| `@critical` | ja, W | ja, W | ja, W | ja, W | F1 | ja, W | F21 | F22 |
| `@flight_crit` | ja | ja | ja | ja | F1 | ja | F23 | F24 |
| `@wcet(5)` | ja | ja | ja | ja | F1 | ja | F25 | F26 |
| `@stack_limit(4096)` | ja | ja | ja | ja | F1 | ja | F27 | F28 |
| `@dal("C")` | F29 | F29 | F29 | F29 | F1 | F29 | F30 | F31 |
| `@integrity(mode: software_lockstep)` | ja | ja | ja | ja | F1 | ja | F32 | F33 |
| `@description("x")` | ja | ja | ja | ja | F1 | ja | F34 | F35 |
| `@operation(id: "a.b", version: "1.0.0", risk: low)` | F36 | ja | F36 | F36 | F1 | F36 | F37 | F38 |
| `@io_check(on)` | F39 | F40 | F39 | F39 | F1 | F39 | F39 | F41 |
| `@overflow_check(on)` | F39 | F40 | F39 | F39 | F1 | F39 | F39 | F41 |
| `@bounds_check(on)` | F39 | F40 | F39 | F39 | F1 | F39 | F39 | F41 |
| `@allow(W001)` | ja | ja | ja | ja | ja | ja | ja | ja |
| `@preserve_behaviour("v1")` | unbekannt | unbekannt | unbekannt | unbekannt | F1 | unbekannt | F42 | F43 |
| `@no_heap` | unbekannt | unbekannt | unbekannt | unbekannt | F1 | unbekannt | F44 | F45 |
| `@tippfehler` | unbekannt | unbekannt | unbekannt | unbekannt | F1 | unbekannt | F46 | F47 |

Fehlerschluessel:

- F1: `Parse error at line 1: expected IDENT, got @ '@'`
- F2: `sema error (line 1): undefined symbol 'export'`
- F3: `sema error (line 2): undefined symbol 'export'`
- F4: `sema error (line 1): undefined symbol 'packed'`
- F5: `sema error (line 2): undefined symbol 'packed'`
- F6: `Parse error at line 3: @redundant: expected var declaration`
- F7: `Parse error at line 3: @volatile gilt nur fuer Variablen`
- F8: `Parse error at line 3: @volatile: expected var, let, or co declaration`
- F9: `Parse error at line 3: @align: expected var declaration`
- F10: `sema error (line 1): undefined symbol 'fastpath'`
- F11: `sema error (line 2): undefined symbol 'fastpath'`
- F12: `sema error (line 1): undefined symbol 'big_endian'`
- F13: `sema error (line 2): undefined symbol 'big_endian'`
- F14: `sema error (line 1): undefined function 'capabilities'`
- F15: `sema error (line 2): undefined function 'capabilities'`
- F16: `Parse error at line 1: @jni kennt nur class und method (#3116)`
- F17: `sema error (line 1): undefined function 'jni'`
- F18: `sema error (line 2): undefined function 'jni'`
- F19: `sema error (line 1): undefined function 'lifecycle'`
- F20: `sema error (line 2): undefined function 'lifecycle'`
- F21: `sema error (line 1): undefined symbol 'critical'`
- F22: `sema error (line 2): undefined symbol 'critical'`
- F23: `sema error (line 1): undefined symbol 'flight_crit'`
- F24: `sema error (line 2): undefined symbol 'flight_crit'`
- F25: `sema error (line 1): undefined function 'wcet'`
- F26: `sema error (line 2): undefined function 'wcet'`
- F27: `sema error (line 1): undefined function 'stack_limit'`
- F28: `sema error (line 2): undefined function 'stack_limit'`
- F29: `Parse error at line 1: @dal: Stufe muss A, B, C, D oder E sein`
- F30: `sema error (line 1): undefined function 'dal'`
- F31: `sema error (line 2): undefined function 'dal'`
- F32: `sema error (line 1): undefined function 'integrity'`
- F33: `sema error (line 2): undefined function 'integrity'`
- F34: `sema error (line 1): undefined function 'description'`
- F35: `sema error (line 2): undefined function 'description'`
- F36: `Parse error at line 1: @operation risk kennt nur read_only, mutating,`
- F37: `sema error (line 1): undefined function 'operation'`
- F38: `sema error (line 2): undefined function 'operation'`
- F39: `Parse error at line 1: @io_check/@overflow_check: expected true or fal`
- F40: `Parse error at line 1: Attribut verlangt eine Ganzzahl als Argument`
- F41: `Parse error at line 2: @io_check/@overflow_check: expected true or fal`
- F42: `sema error (line 1): undefined function 'preserve_behaviour'`
- F43: `sema error (line 2): undefined function 'preserve_behaviour'`
- F44: `sema error (line 1): undefined symbol 'no_heap'`
- F45: `sema error (line 2): undefined symbol 'no_heap'`
- F46: `sema error (line 1): undefined symbol 'tippfehler'`
- F47: `sema error (line 2): undefined symbol 'tippfehler'`

## Wirkung je Position

| Sonde (Rumpf verletzt die Schranke) | Ergebnis |
|---|---|
| @stack_limit(64) an fn | abgewiesen (Zusage greift oder Ort ist gesperrt): error: f: @stack_limit(64) verletzt -- der Rahmen belegt 304 Byte |
| @stack_limit(64) an Methode | abgewiesen (Zusage greift oder Ort ist gesperrt): Parse error at line 1: @stack_limit gilt nur fuer Funktionen geschacht |
| @stack_limit(64) als Anweisung | abgewiesen (Zusage greift oder Ort ist gesperrt): sema error (line 1): Adresse-von `@` verlangt einen Namen, ein Feld od |
| @stack_limit(64) vor struct | abgewiesen (Zusage greift oder Ort ist gesperrt): Parse error at line 1: @stack_limit gilt nur fuer Funktionen geschacht |
| @wcet(1) an fn | abgewiesen (Zusage greift oder Ort ist gesperrt): error: f: @wcet(1) verletzt -- der Rumpf laeuft bis zu 10 Iterationen |
| @wcet(1) an Methode | abgewiesen (Zusage greift oder Ort ist gesperrt): error: f: @wcet(1) verletzt -- der Rumpf laeuft bis zu 10 Iterationen |
| @wcet(1) vor globaler Variable | abgewiesen (Zusage greift oder Ort ist gesperrt): Parse error at line 1: @wcet gilt nur fuer Funktionen Methoden geschac |
| @wcet(1) vor Alias | abgewiesen (Zusage greift oder Ort ist gesperrt): Parse error at line 1: @wcet gilt nur fuer Funktionen Methoden geschac |

## Verarbeitung im Quelltext

| Schritt | Ort |
|---|---|
| Namen und Argumentform erkennen | `_annoArgForm` in `src/parser.lyx` |
| Unbekannte Namen abweisen | `_checkAnno` in `src/parser.lyx` |
| An Deklarationen binden | Attributschleifen in `src/parser.lyx`, mehrere Stellen |
| `@wcet`, `@stack_limit`-Kette | Nachlauf in `src/lyxc.lyx` |
| `@stack_limit`-Rahmen | Funktionsende in `src/codegen_x86.lyx` |

## Berichts- und Prüfschalter

| Schalter | Exit | Erzeugte Dateien neben dem Binary | erste Ausgabezeile nach dem Banner |
|---|---:|---|---|
| `--map-file` | 0 | p.map | lyxc: Karte geschrieben: p.map |
| `--compile-profile` | 0 | p.lyxc-profile.json (JSON, Schluessel: schema_version, invocation_id, compiler, inputs) | === LCBS Security Audit ========================================== |
| `--compile-profile=prof.json` | 0 | prof.json (JSON, Schluessel: schema_version, invocation_id, compiler, inputs) | === LCBS Security Audit ========================================== |
| `--mcdc` | 0 | - | [MC/DC] Coverage structure analysis |
| `--mcdc-report` | 0 | - | [MC/DC] Coverage structure analysis |
| `--mcdc --mcdc-report` | 0 | - | [MC/DC] Coverage structure analysis |
| `--static-analysis` | 0 | - | === Statische Analyse: Stapelbedarf === |
| `--provenance` | 0 | - | === PROVENANCE === |
| `--dump-sema` | 2 | - | lyxc: '--dump-sema' ist angenommen, aber nicht umgesetzt -- der Schalter erzeugt keine Ausgabe. |
| `--dump-ir` | 0 | - | 0: irConstInt  t11 = , label@0 |
| `--lint` | 0 | - | === LCBS Security Audit ========================================== |
| `--perf-report` | 2 | - | lyxc: unbekannter Schalter '--perf-report' |
| `--evidence-report` | 2 | - | lyxc: unbekannter Schalter '--evidence-report' |
| `--capability-report=c.json` | 2 | - | lyxc: unbekannter Schalter '--capability-report=c.json' |
| `--flow=report` | 2 | - | lyxc: unbekannter Schalter '--flow=report' |
| `--check-binary <Binary>` | 0 | - | check-binary: p /   Kein .lyx_lic -- nicht lizenziert / lyxc: ungueltiger Lizenzschluessel. |

`--static-analysis` nennt für ein `int64[32]` nur 8 Byte Rahmen. Siehe `docs/pc-bestand.md`.

## Doppelt geplante Bestandteile

| Bestandteil | Heute | Geplant in | Konflikt |
|---|---|---|---|
| Aufrufgraph | Klasse `CallGraph` (`src/ir_call_graph.lyx`), in `src/lyxc.lyx` mehrfach neu gebaut; dazu `src/cg_erreichbar.lyx` | CDC, IFC, PC, EDP-04 | eine gemeinsame Instanz fehlt |
| Effekte je Intrinsic | keine Tabelle im Compiler; gemessen in `docs/cdc-effektquellen.md` | CDC, IFC, EDP-03 | drei Klassifikationen möglich |
| Bericht | je Schalter eigene Textausgabe; JSON nur `--compile-profile` | CDC `--capability-report`, IFC `--flow=report`, PC `--perf-report`, EDP/FDC `--evidence-report` | vier Berichtsformate |
| Zielprofil | `--target`, `--target-cpu`, `--target-energy` | PC `--perf-profile`, EDP/FDC `--target-profile` | zwei Profilschalter |
| Diagnosecodes | Linter `W…`; kein `LYX-`, `CDC`, `DEC` oder `NUM`-Code im Compiler | `CDC001`, `DEC001`–`008`, `LYX-FLOW-…`, `LYX-PERF-…`, `LYX-EVID-…`, `NUM…` | zwei Schemata |

## Gleiche Namen, verschiedene Bedeutung

| Name | Heute | Konzepte |
|---|---|---|
| `@stack_limit(N)` | Rahmen und Aufrufkette, ohne Rücksprungadresse | EDP und PC: transitiver Gesamtbedarf |
| `@wcet(N)` | Iterationen | PC: darf nicht mit Zyklen verglichen werden |
| `@no_network` | nicht vorhanden | IFC: Verbot der Übergabe an Netzsenken; EDP: Verbot jedes Netzwerkeffekts |
| `@performance(...)` | nicht vorhanden | PC und EDP |
| `@energy(N)` | Backend-Stufe 1–5 | PC und DEC: beschränkt den Suchraum, kein Joule |
