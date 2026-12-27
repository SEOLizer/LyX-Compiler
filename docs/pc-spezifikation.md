# Performance Contracts: Spezifikation (#3729)

Performance Contracts (PC) legen Ressourcengrenzen je Funktion fest.
Dieses Dokument entscheidet Semantik, Nachweisklassen, Speicherform, Variantenebene und Fehlercodes.
Der gemeinsame Rahmen steht in `docs/edp-rahmen.md`.
Capability-Driven Compilation (CDC) steht in `docs/cdc-spezifikation.md`.
Kurzformen: Aufrufschnittstelle des Ziels (ABI), Zwischendarstellung (IR) und Syntaxbaum (AST) des Compilers.

Status: Entwurf, Fachprüfung offen. Es enthält keine Implementierung.
`@performance` gibt es noch nicht.

Gemessen mit lyxc 1.3.15A, Quellstand d0e43ca96, Linux x86-64.
Den Bestand beschreibt `docs/pc-bestand.md` (Stand lyxc 1.3.9A).

Spalte „Herkunft“: **Nutzer** heißt Entscheidung vom 2026-12-26.
**Entwurf** heißt Entwurfsentscheidung dieses Dokuments.

## 1. Nachweisklassen und Zustände

Die Namen des Konzepts entsprechen den Werten aus `docs/edp-rahmen.md`, Abschnitt 2.

| Konzept | Im Rahmen | Darf eine harte Zyklengrenze erfüllen? |
|---|---|---|
| `EXACT` | `EXACT_ARTIFACT` | nur bei vollständigem Zeitnachweis |
| `BOUND` | `STATIC_BOUND` | ja, bei passender Abdeckung |
| `MEASURED` | `MEASURED` | nein |
| `ESTIMATE` | `ESTIMATED` | nein |
| `UNKNOWN` | kein Beleg, Status `UNPROVEN` | nein |
| `UNPROVEN` | Status `UNPROVEN` | nein |
| `VIOLATED` | Status `FAIL` | nein |

| Regel | Grund | Herkunft |
|---|---|---|
| Die Klasse gilt je Metrik | eine exakte Codegröße wertet keine Zeitprognose auf | Entwurf |
| `unknown` ist ein eigener Zustand und nie die Zahl 0 | ein fehlender Wert würde sonst jede Grenze erfüllen | Entwurf |
| Eine Schranke über der Grenze ergibt `UNPROVEN`, nicht `FAIL` | die Schranke belegt keine Verletzung | Entwurf |
| Jeder Status außer `PASS` sperrt eine harte Grenze | so lautet der Rahmen | Entwurf |

## 2. Sprachform und Wertebereich

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Ziele | freie, geschachtelte Funktionen und Methoden | wie `@wcet`; Grenzen an Methoden sind nötig | Entwurf |
| Anzahl | ein `@performance` je Funktion, sonst `LYX-PERF-001` | eindeutig | Entwurf |
| Grenzwerte | 0 bis 2^63-1; größer ist `LYX-PERF-001` | `int64` trägt das Vorzeichen | Nutzer |
| `max_*: 0` | gültig | `max_heap: 0` ist der Kernfall | Entwurf |
| `@stack_limit` und `@wcet` | Bereich 1 bis 16777215 bleibt | heutiger Stand (Meldung gemessen) | Entwurf |
| `max_heap` größer 0 | kumulierte Nutzbytes je Pfad (#3749) | Konzept, Abschnitt 3.3 | Entwurf |
| Generics | je Spezialisierung geprüft | Konzept, Abschnitt 2.3 | Entwurf |
| unbekannter oder doppelter Schlüssel | `LYX-PERF-001` | kein stiller Default | Entwurf |

Schlüssel von `@performance`. Vor dem genannten Paket weist lyxc den Schlüssel laut ab.

| Schlüssel | Vorgabe bei Auslassung | ab Paket |
|---|---|---|
| `max_stack` | keine Grenze | #3732 |
| `max_heap` | keine Grenze | #3733 (0), #3749 (größer 0) |
| `max_code_size` | keine Grenze | #3734 |
| `max_rodata`, `max_static` | keine Grenze | #3735 |
| `scope` (`"closure"` oder `"local"`) | `"closure"` | #3734 |
| `target_cycles`, `evidence` (`"estimate"`) | kein Zeitziel | #3740 |
| `prefer` | Zeit, dann Codegröße und Stack | #3739 |
| `evidence: "measured"` | keine | #3742 |
| `variant` (`"scalar"`, `"unroll2"`, `"unroll4"`, `"vector"`) | Wahl durch `@energy` | #3738 |
| `max_cycles` | kein Zeitnachweis | noch keines: braucht ein Maschinenmodell (PC-10, PC-11 im Konzept) |

Stand: `max_stack`, `max_heap: 0`, `max_code_size`, `max_rodata`, `max_static` und `scope` prüft lyxc am fertigen Maschinencode (x86-64, `src/frontend/pc_pruefen.lyx`).
Grenzen dieser Prüfung:
- Vertragsfunktionen in geschachtelten Funktionen ergeben immer `LYX-PERF-003`.
- Die Prüfung läuft nur beim Bau eines statischen Programms. `--emit-obj` und `--shared` weisen Verträge ab. `--compile-unit` schreibt den Vertrag einer öffentlichen freien Funktion in die `.lyu`; aus der `.lyu` allein ist er nicht nachweisbar (`LYX-PERF-003`).
- Der Stack von Signalbehandlern zählt nicht mit.
- `max_rodata` und `max_static` zählen die Datenobjekte, auf die der Code verweist, als obere Schranke.
  `con`, `let` und Literale sind rodata, `var` und Laufzeitzellen static. Objekte unbekannter Herkunft zählen in beiden.
  Ohne Beleg bleiben Tabellen, deren Anfangswerte erst der Programmstart schreibt.
- Der Wert von `max_stack` enthält die Rücksprungadresse der Vertragsfunktion (8 Byte).
  Konzept 3.2 rechnet sie dem Aufrufer zu. Der Beleg nennt sie und die Stapelargumente des Aufrufers getrennt.
  Das Beispiel mit 216 Byte ergibt darum 224 Byte.
- Verträge aus Units, die nur als `.lyu` vorliegen, werden nicht geprüft.

Grund für die Reihenfolge: Die Pakete liefern je eine prüfbare Metrik.

## 3. Speicherform im Compiler

Entscheidung (Entwurf): Eine eigene Knotenart für `@performance`, an den Funktionsknoten gekettet.
Vorbild ist `NK_USES_CALLER_CAP`.

Grund: `iVal` von `NK_FUNC_DECL` hat kein freies Bit mehr.
`ANNO_OPERATION` belegt Bit 15, und `src/parser.lyx` schreibt diese Attributmaske nach `iVal`.
Die Angabe „nur Bit 15 frei“ in #3729 und im Kommentar zu `@cpu` ist damit überholt.
Sieben Zahlenfelder bis 2^63-1 passen ohnehin nicht in freie Bits.
Eine Seitentabelle wäre eine zweite Zuordnung, die jeder Durchlauf mitpflegen müsste.

## 4. Variantenebene

| Frage | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Wo entstehen Varianten auf x86-64? | im AST-Weg von `src/codegen_x86.lyx`, je Funktion mit Schaltern (#3738) | x86-64 übersetzt nicht über die IR (`emitX86_64` in `src/lyxc.lyx` hat keinen IR-Codegen) | Entwurf |
| Kanonische Ausgangsform | der geprüfte AST einer Funktion | die IR ist dort nicht vorhanden | Entwurf |
| Erste Varianten | die Stufen von `@energy` | nur sie ändern heute nachweisbar den Code | Entwurf |
| Vom Nutzer gesetztes `@energy` | legt die Stufe fest; die Suche überschreibt sie nicht | eine Angabe des Entwicklers gilt | Entwurf |
| Variantensuche | Vorgabe aus (`--perf-search=off`) | Builds ohne Opt-in bleiben gleich | Entwurf |

Gemessen mit lyxc 1.3.9A (`docs/pc-bestand.md`, nicht mit 1.3.15A wiederholt): `calculate` hat mit `@energy(1)` 143 Byte, mit `@energy(5)` 409 Byte.
`--target-cpu`, `@cpu` und `-O3` ändern die Befehle der Demo nicht.
Methodentabellen (`new K`) und in den Code eingebettete Meldetexte zählen als `rodata`.
LYX-PERF-006 vergleicht Code und Datenbereich der Datei. `evidence_check.py --freigabe` sperrt auch einen Bericht ohne Verpflichtung.
`@energy(N)` ohne `;` vor einer Deklaration, die keine Funktion ist, ist ein Fehler.

Schalter je Funktion (#3738): `@performance(variant: "scalar"|"unroll2"|"unroll4"|"vector")`.
Das Regelprotokoll steht in `--explain-performance` und als Annahme im Bericht.
`@energy` an derselben Funktion und `@flight_crit` sind mit dem Schalter ein Fehler.
Belegt durch `tests/pc_varianten_3738_test.sh`.

Neue Varianten brauchen je Familie eine Vorbedingung und einen Wirkungsnachweis.

## 5. Konfliktregeln

| Attribut | Regel | Grund | Herkunft |
|---|---|---|---|
| `@stack_limit(N)` | gilt zusätzlich zu `max_stack`; die kleinere Zahl wirkt, gegen die neue Bilanz (#3732) | beide sind Zusagen | Nutzer |
| `@stack_limit` als Beleg | nie `STATIC_BOUND` | die heutige Zahl ist eine Untergrenze (#3820) | Entwurf |
| `@wcet(N)` | zählt Iterationen; wird nie mit Zyklen verglichen oder in Zyklen umgerechnet | andere Einheit | Entwurf |
| `@energy` | schränkt den Suchraum ein; keine Umrechnung in Joule | siehe Abschnitt 4 | Entwurf |
| `@redundant` | alle Berechnungen und der Abstimmer zählen; Varianten erhalten die Redundanz | ein Vorteil darf keinen Schutz entfernen | Entwurf |
| `@flight_crit` | keine Variantensuche, nur die Vorgabeübersetzung wird geprüft | keine Änderung am zertifizierten Weg | Entwurf |
| `@no_heap` | dieselbe Prüfung wie `max_heap: 0` | ein Verbot, eine Prüfung | Nutzer |
| widersprüchliche Zeitfelder | `max_cycles` und `target_cycles` schließen sich aus | Konzept, Abschnitt 2.3 | Entwurf |

## 6. Fehlercodes

Die Familie `LYX-PERF` ist entschieden (Nutzer). Die Zuordnung ist Entwurf.

| Code | Bedeutung | Zusatzangabe | ab |
|---|---|---|---|
| `LYX-PERF-001` | ungültiger oder auf diesem Ziel nicht unterstützter Vertrag | Schlüssel, Typ, Fundstelle | #3730 |
| `LYX-PERF-002` | Grenze nicht eingehalten: exakter Wert (`FAIL`) oder obere Schranke (`UNPROVEN`) liegt darüber | Pfad oder exakter Bereich, Differenz | #3732 |
| `LYX-PERF-003` | unbekannter Ressourceneffekt | erste offene Aufrufkante | #3731 |
| `LYX-PERF-004` | Zeitschranke fehlt oder ist zu grob | fehlendes Modell oder Obergrenze | #3730 |
| `LYX-PERF-005` | keine passende Variante im Suchbudget oder verlangte `variant` für keine Schleife zulässig | geprüfte und ausgelassene Pläne | #3739 |
| `LYX-PERF-006` | Abbild weicht vom Nachweis ab | geänderte Abhängigkeit oder Layout | #3736 |
| `LYX-PERF-007` | weiches Ziel verfehlt oder unbekannt | beste zulässige Alternative | #3740 |
| `LYX-PERF-008` | Widerspruch zwischen Nachweis und Messung | Artefakt, Eingabe, Modell | #3742 |

## 7. Schalter

| Schalter | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| `--target-profile=<Datei>` | gemeinsames Profil aller Domänen; ersetzt `--perf-profile` des Konzepts | ein Profil, eine Wahrheit | Entwurf |
| `--perf-search=off\|bounded` | Vorgabe `off`; `off` prüft die Grenzen trotzdem | Suche ist Opt-in, Prüfung nicht | Entwurf |
| `--perf-check` | entfällt | die Prüfung läuft bei jedem Vertrag, der Schalter hätte keine Wirkung | Entwurf |
| `--perf-report=<Datei>` | schreibt in das Schema `lyx.evidence/1.0` | ein Berichtsformat | Entwurf |
| `--explain-performance` | zeigt Auswahl und Ablehnungsgründe | der Entwickler muss die Wahl nachvollziehen | Entwurf |
| unbekannter Wert | Fehler | kein stiller Default | Entwurf |

Stand (#3736): `--perf-report` und `--explain-performance` sind gebaut.
Stand (#3739, #3740): `--perf-search` und `--target-profile` sind gebaut.
Ein Plan hat heute eine Transformation je Funktion (`variant`); die Grenze von zwei Transformationen ist damit eingehalten.
Kombinationen wie Vektor plus Entrollen gibt es nicht.
`tools/evidence_check.py <bericht> <erzeugnis> --freigabe <version>` gibt nur frei, wenn Hash und Compiler-Version stimmen und jede Verpflichtung `PASS` ist.

## 8. Andere Ziele

Entscheidung (Nutzer): Das erste Ziel ist x86-64 Linux, SysV.
Jedes andere Ziel weist einen Vertrag laut mit `LYX-PERF-001` ab (Text: Ziel nicht unterstützt).
Es gibt keinen stillen Durchlass.
Grund: Dort allein liegen Messungen, Stackbilanz und Abbildprüfung vor.
AArch64 und RISC-V folgen mit #3745.

## 9. Was mit CDC geteilt wird

| Teil | Entscheidung | Grund |
|---|---|---|
| Effekte je Builtin (#3670) | `src/security/effekte.lyx`, ergänzt um Heap-Stellen des Codegens | eine Liste |
| Aufrufgraph (#3671) | `src/cg_erreichbar.lyx`, erweitert durch #3731 | kein zweiter Graph |
| Artefaktprüfung (#3675) | `tools/effekt_artefakt.py` und `--map-file` als Ausgang | dieselbe Zuordnung Funktion zu Bereich |
| Bericht mit Hash (#3680) | Schema `lyx.evidence/1.0` | ein Format |

Herkunft: Teilen **Entwurf**. Gemeinsam gilt das Aufteilen aus `docs/edp-rahmen.md`.

Eine Vorbedingung bleibt: Die Effekttabelle erfasst vom Codegen erzeugte Allokationen nicht.
Ein lokales `var a: int64[512]` ruft zur Laufzeit `mmap` auf, `--effects` meldet nichts.
`max_heap: 0` darf erst `PASS` melden, wenn diese Lücke geschlossen ist (#3733).
Die Prüfung aus #3733 zählt deshalb die Heap-Stellen des Codegens und zusätzlich die Effekte `mmap` und IPC-Speicher.

## 10. Abnahme von #3729

| Lieferumfang | Abschnitt |
|---|---|
| Nachweisklassen, `unknown` nie 0 | 1 |
| Speicherform | 3 |
| Wertebereich | 2 |
| Variantenebene | 4 |
| Konfliktregeln | 5 |
| Fehlercodes, Schalter, andere Ziele | 6 bis 8 |
| Teilen mit CDC | 9 |

Offene Punkte für neue Issues:

1. Vom Codegen erzeugte Allokationen in der Effekttabelle erfassen (auch `docs/edp-rahmen.md`).
2. Kommentar in `src/parser.lyx` zu freien `iVal`-Bits berichtigen.
3. Wirkungsnachweis für weitere Variantenfamilien (in #3738 führen).
