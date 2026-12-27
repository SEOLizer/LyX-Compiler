# Evidence-Driven Programming: Rahmenentscheidungen (#3752)

Evidence-Driven Programming (EDP) ist der Rahmen für prüfbare Programmeigenschaften.
Seine Teile sind Capability-Driven Compilation (CDC), Information Flow Contracts (IFC) und Performance Contracts (PC).
Dieses Dokument nutzt zwei weitere Kurzformen:
die Aufrufschnittstelle des Ziels (ABI) und das Programmformat von Linux (ELF).

Dieses Dokument legt fest, was CDC, IFC und PC gemeinsam haben.
Die Dokumente `docs/cdc-spezifikation.md`, `docs/ifc-spezifikation.md` und `docs/pc-spezifikation.md` verweisen darauf.

Status: Entwurf, Fachprüfung offen. Es enthält keine Implementierung.

Gemessen mit lyxc 1.3.15A, Quellstand d0e43ca96, Linux x86-64, Kernel 7.0.

Spalte „Herkunft“: **Nutzer** heißt: Entscheidung vom 2026-12-26.
**Entwurf** heißt: Entwurfsentscheidung dieses Dokuments.

## 1. Vertragsmodell und Verpflichtung

Eine Verpflichtung ist eine prüfbare Forderung aus einem Vertrag.

| Feld | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Kennung | `<unit>.<symbol>[<Spezialisierung>]/<Art>`, zum Beispiel `app.calculate/max_stack` | Ohne Zeilennummern bleibt sie über Änderungen stabil | Entwurf |
| Domäne | zulässige Eingaben und Vorbedingungen; unbewiesene Vorbedingungen sind Annahmen | Ein Nachweis gilt nur für diese Domäne | Entwurf |
| Annahmen | Liste, jede mit Quelle; jede Annahme steht im Bericht | Eine stille Annahme macht den Nachweis wertlos | Entwurf |
| Zielprofil | Ziel, ABI, CPU-Erweiterungen, Laufzeitannahmen; ein Schalter `--target-profile=<Datei>` für alle Domänen | Zwei Profilschalter führen zu zwei Wahrheiten | Entwurf |
| Nachweisforderung | verlangte Nachweisart je Verpflichtung | Eine Messung ersetzt keine Schranke | Entwurf |
| Ergebnis | Status, Nachweisart, Beleg, offene Punkte, Abhängigkeiten | Status und Nachweisart sind getrennte Größen | Entwurf |
| Durchsetzung | Build-Fehler, CI-Sperre oder Information | Der Bericht muss zeigen, was blockiert | Entwurf |

## 2. Status und Nachweisarten

Status und Nachweisart sind zwei getrennte Felder.

| Status | Bedeutung |
|---|---|
| `PASS` | erfüllt mit geeigneter Nachweisart |
| `FAIL` | Verletzung durch Gegenbeispiel oder exakte Auswertung belegt |
| `UNPROVEN` | Nachweis fehlt oder ist zu grob |
| `UNSUPPORTED` | Konstrukt oder Ziel wird nicht geprüft |
| `ERROR` | der Prüfer konnte nicht arbeiten |
| `STALE` | der Beleg gehört zu einem anderen Stand oder Artefakt |

| Nachweisart | Aussage |
|---|---|
| `STATIC_PROOF` | für alle Eingaben im Modell bewiesen |
| `STATIC_BOUND` | sichere Schranke unter benannten Annahmen |
| `EXACT_ARTIFACT` | exakt am identifizierten Artefakt bestimmt |
| `EXHAUSTIVE` | endliche Domäne vollständig geprüft |
| `TESTED` | ausgewählte Fälle geprüft |
| `MEASURED` | Beobachtung nach dokumentiertem Messprotokoll |
| `ESTIMATED` | Prognose eines Modells |
| `ASSUMED` | ungeprüfte Annahme |

Entscheidung (Entwurf): Alle Domänen nutzen nur diese Werte.
Grund: Jede Domäne brächte sonst eigene Namen für dieselbe Sache.

| Name in einem Teilkonzept | Name im Rahmen |
|---|---|
| PC `EXACT` | `EXACT_ARTIFACT` |
| PC `BOUND` | `STATIC_BOUND` |
| PC `MEASURED` | `MEASURED` |
| PC `ESTIMATE` | `ESTIMATED` |
| PC `UNKNOWN` | kein Beleg, Status `UNPROVEN` |
| PC `VIOLATED` | `FAIL` |
| `Effektergebnis: PASS` von `lyxc --effects` | heißt nur „kein Effekt `unbekannt`“; ist keine erfüllte Verpflichtung |

## 3. Aufrufgraph und Effektzusammenfassung

| Bestandteil | Eigentümer | Grund | Herkunft |
|---|---|---|---|
| Programmweiter Aufrufgraph | `src/cg_erreichbar.lyx` (#3671, umgesetzt) | er entscheidet schon, was erzeugt wird; `docs/cdc-effekte.md` | Entwurf |
| Wurzeln je Funktion und offene Kanten | #3731, als Erweiterung desselben Moduls | kein vierter Graph | Entwurf |
| Effekt je Builtin | `src/security/effekte.lyx` (#3670, umgesetzt) | eine Tabelle, ein Wächter | Entwurf |
| Effektzusammenfassung je Funktion | #3731 liefert sie; #3755, #3732 und #3733 lesen sie | `--effects` rechnet heute nur programmweit | Entwurf |
| Fluss-Zusammenfassung je Funktion (Labels) | #3714, auf demselben Graphen | Labels sind eine zweite Größe, kein zweiter Graph | Entwurf |

### Vorbedingungen: Lücken der Effekttabelle

Die folgenden Lücken machten einen Effektvertrag falsch positiv. Sie sind geschlossen (#3663).
Die Spalte `--effects` zeigt den Stand davor. Nachweis: `tests/effekt_luecken_test.sh`.

| Sonde | `--effects` | Wirkung zur Laufzeit | Regel |
|---|---|---|---|
| lokales `var a: int64[512]` | leere Menge | `strace` zeigt einen `mmap`-Aufruf | Jede vom Codegen erzeugte Allokation zählt als `system.memory.heap` |
| `read(0, …)` mit `@capabilities([system.exit])` | kein Effekt | Abbruch mit `SIGSYS` (rc 159) | Lesen von Deskriptor 0 zählt als `fs.read` |
| `write(fd, …)` mit `fd` als Parameter | `fs.write` | der Deskriptor kann ein Socket sein | siehe unten |

Entscheidung zum unbekannten Deskriptor (Entwurf):

- Erzeugt das Programm nirgends einen Socket und empfängt keine Deskriptoren, bleibt der Effekt `fs.write`.
- Sonst ist der Effekt `unbekannt`, außer der Deskriptor stammt nachweislich aus `open`.
- Geerbte Deskriptoren sind eine Annahme und stehen im Bericht.

Grund: Ohne Socket-Erzeugung kann der Schreibzugriff kein Netz erreichen.
Eine pauschale Ablehnung machte `std.fs` unbrauchbar.

## 4. Namenskollisionen

| Kollision | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| `@no_network` (Effekt hier, Datenlabel in #3708) | `@no_network` ist der Effekt. Das Datenattribut heißt `@local_only` | ein Name, eine Bedeutung | Nutzer |
| `@no_heap` gegen `max_heap: 0` (#3733) | `@no_heap` ist eine andere Schreibweise für `max_heap: 0`; eine Prüfung | zwei Prüfungen würden auseinanderlaufen | Nutzer |
| `@stack_limit` gegen den Schlüssel `max_stack` von `@performance` (#3732) | beide gelten; die kleinere Zahl wirkt, gegen die neue Bilanz | beide sind Zusagen des Entwicklers | Nutzer |
| `@stack_limit` als Beleg | die heutige Prüfung liefert nie `STATIC_BOUND` | sie ist eine Untergrenze (`docs/pc-bestand.md`, #3820) | Entwurf |

Stand #3755: `lyxc` prüft `@no_heap`, `@no_network` und `@performance`.
Rekursion macht beide Effektverträge zu `UNPROVEN` (Vorgabe aus #3755), auch wenn Abschnitt 7 die Effekte für prüfbar hält.
`@no_network` meldet `LYX-PERF-002` (verletzt) und `LYX-PERF-003` (nicht beweisbar), wie `@no_heap`.
`UNPROVEN` ist auch `read` oder `write` auf einem Deskriptor, der weder 0, 1, 2 ist noch aus `open` stammt, wenn das Programm einen Socket erzeugt oder eine offene Stelle hat.
Nachweis: `tests/edp_effektvertraege_3755_test.sh`.

## 5. Diagnosecodes

Entscheidung (Nutzer): Jede Familie hat ihre eigenen Codes.

Grund: Jedes Teilkonzept bringt eigene Codes mit.
Ein gemeinsamer Nummernraum zwänge alle zur Abstimmung.

| Familie | Codes | Stand in `src/` |
|---|---|---|
| Rahmen | `LYX-EVID-001` ff. | neu |
| Capability | `CDC001` ff. | neu |
| Informationsfluss | `LYX-FLOW-001` ff. | neu |
| Performance | `LYX-PERF-001` ff. | neu |
| Numerik | `NUM001` ff. | vorhanden: `NUM001` bis `NUM006` |
| Entscheidung | `DEC001` ff. | neu |
| Failure-Driven Compilation | `LYX-FDC-002` ff. | neu |
| Linter | `W…` | vorhanden |

`src/error_collector.lyx` vergibt Kennungen der Form `LYX-S0001`, `LYX-P0001`, `LYX-W0001`.
Die neuen Familien kollidieren damit nicht, weil sie ein Wort und einen Bindestrich tragen.

Entscheidung (Entwurf): Eine Verletzung erscheint einmal, mit dem Code der fordernden Familie.
Hat die Familie einen Code für den Fall, gilt er, auch für „Ziel nicht unterstützt“ oder „veralteter Beleg“.
`LYX-EVID` gilt nur für Verpflichtungen über mehrere Familien und für die Freigabeprüfung (#3756).
Grund: Doppelte Meldungen verdecken die Ursache.

## 6. Attribute gegen Sprachformen

| Frage | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Attribute | stehen nur vor Deklarationen und ändern die Semantik nicht | so lautet die veröffentlichte Regel (`docs/edp-bestand.md`) | Entwurf |
| `@decision(exact)` | eigene Sprachform `@decision(exact) if (...)` (#3689) | sie ändert die Semantik des Vergleichs; kein Hinweis, den man entfernen darf | Nutzer |
| falsches Ziel oder unbekannter Name | Fehler | schon heute so (#3706, #1099) | Entwurf |

## 7. Erstes ABI und erste Sprachteilmenge

Entscheidung zum Ziel (Nutzer): x86-64 Linux. Jedes andere Ziel wird laut abgewiesen.

Präzisierung (Entwurf): SysV-ABI, statisches ELF, Übersetzung über `src/codegen_x86.lyx`.
Grund: Nur dort gibt es `--effects`, seccomp und Landlock.

Erste prüfbare Teilmenge (Entwurf):

| Konstrukt | Behandlung |
|---|---|
| Lyx-Units mit direkten Aufrufen | prüfbar |
| Rekursion | Effekte prüfbar; Stack `UNPROVEN` |
| `extern fn` ohne vertraute Deklaration | `UNPROVEN` |
| Inline-Assembler, Funktionszeiger, virtueller und Interface-Aufruf, `mmap` mit `PROT_EXEC` | `UNPROVEN` |
| Threads | Stack je Thread `UNPROVEN` |

Grund: Diese Fälle meldet `docs/cdc-effekte.md` schon als offene Ziele.
Gemessen: Ein Interface-Aufruf ergibt `UNPROVEN`.

## 8. Ein Bericht

Entscheidung (Entwurf): Es gibt ein Schema, `lyx.evidence/1.0` (#3754).
`--capability-report` (#3680) und `--perf-report` schreiben in dieses Schema.
IFC ergänzt darin seine Befunde.
Grund: `docs/edp-bestand.md` zählt vier geplante Berichtsformate.

### Stand der Umsetzung (#3754)

`lyxc ... -o <erzeugnis> --evidence-report <datei>` schreibt den Bericht nach einer
gelungenen Übersetzung. Mit `--lint-only` weist `lyxc` den Schalter ab.
`tools/evidence_check.py <datei> <erzeugnis>` prüft Schema und Artefakthash:
erste Zeile `OK` (rc 0), `STALE` (rc 1) oder `ERROR` (rc 2).

| Kopffeld | Inhalt |
| --- | --- |
| `schema` | `lyx.evidence/1.0` |
| `compiler`, `checker` | Name und Version |
| `target_profile` | Zielname |
| `options` | Ziel und die Schalter ohne Pfadanteil |
| `subject` | Dateiname und SHA-256 des Erzeugnisses |
| `sources` | SHA-256 je Wurzeldatei (Dateiname), `unit:<name>` (Quelle) und `lyu:<name>` |
| `obligations` | je Vertrag eine Verpflichtung, siehe unten |
| `open_obligations` | Kennungen mit Status ungleich `PASS` |

Felder je Verpflichtung: `id`, `kind`, `unit`, `symbol`, `origin`, `model_version`,
`domain`, `events`, `behaviour`, `deadline`, `required_evidence`, `enforcement`,
`target_profile`, `limit`, `limit_unit`, `value`, `status`, `evidence_kind`,
`evidence_ref`, `open`, `call_closure`, `assumptions[{text, owner, source}]`.
Ein fehlender Wert ist `null`. Der Bericht trägt keine Zeitstempel.

- `call_closure` ist `bekannt` oder die erste offene Aufrufkante (#3731).
- `@stack_limit` ergibt `kind: stack_limit` mit Status `UNPROVEN`:
  die Prüfung rechnet eine untere Schranke (#3820), also nie `STATIC_BOUND`.
- `--numeric-report` (#3652) bleibt ein Textbericht. Im Schema stehen die
  `accuracy`-Verträge der Wurzeldatei als Verpflichtungen.

Nicht enthalten: Signaturen, Werte `value` aus Messungen.
Die Freigabeentscheidung beschreibt `docs/edp-freigabe.md` (#3756), die Vertrauensbasis `docs/edp-vertrauensbasis.md` (#3757).

Eine Verpflichtung mit vollständiger Aufrufhülle trägt zusätzlich `depends` (#3760, `tools/evidence_graph.py`).
`@portable` ergibt je Profil eine Art `portable:<Profil>` (#3761), `@preserve_behaviour` die Art `preserve_behaviour` (#3763).

### Capability-Teil (#3680)

`--capability-report=<f>` schreibt denselben Bericht und verlangt `strict` oder `audit`.
Unter `strict` entsteht er auch ohne Angabe als `<erzeugnis>.caps.json`.
Er enthält eine Verpflichtung `kind: capability`. Nur sie trägt das Feld `capability`:

| Feld | Inhalt |
| --- | --- |
| `schema_version`, `registry`, `abi`, `profile`, `result` | Version, Rechtezahl und Gruppen, Ziel-ABI, Profil, Ergebnis |
| `roots`, `declared`, `forbidden`, `required` | Wurzeln, A, F, E |
| `unknown_targets`, `assumed` | offene Stellen und angenommene `extern fn` |
| `gc_functions`, `removed_symbols` | entfernte Funktionen, nur mit `--gc-functions` |
| `static_check` | Ergebnis der Quelltextprüfung und Systemaufrufe des fertigen Codes |
| `runtime_policy` | installierte Regeln und ihre Grenzen |
| `tests_executed` | leer: `lyxc` führt keine Tests aus |

Hash und Signatur: `lyxc` bildet den Hash über die fertigen Bytes des Erzeugnisses.
Reihenfolge: erst das Erzeugnis, dann der Bericht, dann die Signatur.
Die Signatur liegt getrennt neben beiden und ändert keines von beiden.
Ein in das Erzeugnis eingebettetes Signieren macht den Bericht ungültig.

## 9. Abnahme von #3752

| Abnahmepunkt | Erfüllt durch |
|---|---|
| Entscheidungsdokument unter `docs/`, jede Frage mit Grund | Abschnitte 1 bis 8 |
| #3664, #3707, #3729 können verweisen | die drei Dokumente nennen diese Datei |

Offene Punkte für neue Issues:

1. Effekttabelle: vom Codegen erzeugte Allokationen als `system.memory.heap` zählen.
2. Effekttabelle: Lesen von Deskriptor 0 als `fs.read` zählen.
3. Effektanalyse: Herkunft von Deskriptoren aus `open` verfolgen.
