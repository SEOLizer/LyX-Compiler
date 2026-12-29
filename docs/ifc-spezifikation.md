# Information Flow Contracts: Spezifikation (#3707)

Information Flow Contracts (IFC) legen im Quelltext fest, wohin Daten gelangen dürfen.
Dieses Dokument legt Semantik, Bedrohungsmodell, Attribute und Fehlercodes fest.
Der gemeinsame Rahmen steht in `docs/edp-rahmen.md`.
Capability-Driven Compilation (CDC) regelt die Rechte. Sie steht in `docs/cdc-spezifikation.md`.
Zwei Kurzformen: Aufrufe fremder Bibliotheken (FFI) und die Schnittstelle zwischen Programmteilen (ABI).

Status: Entwurf, Fachprüfung offen.
Umgesetzt sind die Attribute, die Typidentität, das Senkenregister und `--flow=report|explicit|strict`.
Dazu kommen Zusammenfassungen je Funktion, die `.lyu`-Angaben, implizite Flüsse und Aliase (#3708 bis #3719).
Abschnitt 8a nennt die Grenzen.

Gemessen mit lyxc 1.3.15A, Quellstand d0e43ca96, Linux x86-64.
Den Bestand zu Senken und Typidentität beschreibt `docs/ifc-bestand.md` (Stand lyxc 1.3.9A).

Spalte „Herkunft“: **Nutzer** heißt Entscheidung vom 2026-12-26.
**Entwurf** heißt Entwurfsentscheidung dieses Dokuments.

## 1. Zusage und Grenzen

Zusage: Im ausgewiesenen Profil erreicht kein erfasster Fluss eine verbotene Senke.
Sie setzt korrekte Modelle aller beteiligten Operationen voraus.

Grenzen:

- kein Beweis für Nichtinterferenz
- keine Aussage zur Konformität mit der Datenschutz-Grundverordnung (DSGVO)
- Laufzeit, Speicheradressen, Mikroarchitektur, Abstürze und andere verdeckte Kanäle fehlen
- Kontrollflussabhängigkeiten erst ab Stufe 2
- Fehler im Compiler oder Betriebssystem fehlen

## 2. Bedrohungsmodell

| Fall | Behandlung |
|---|---|
| versehentlicher Abfluss über Logging, Serialisierung, Hilfsfunktionen, erlaubtes Netz | wird erfasst |
| FFI, Assembler, Rohspeicher, Funktionszeiger | sichtbare Grenze, im strengen Profil Fehler ohne Vertrag |
| manipulierter Compiler oder privilegierte Infrastruktur | nicht erfasst |

## 3. Klassenmenge

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Menge | fest und klein, nicht erweiterbar | prüfbar und erklärbar | Nutzer |
| Klassen | `public` (ohne Angabe), `confidential`, `unknown` | mehr Klassen braucht Stufe 1 nicht | Entwurf |
| Verbote | `@no_log` und `@local_only` als eigenständige Einschränkungen | sie gelten auch nach einer Freigabe der Klasse | Entwurf |
| Zusammenführung | Klasse strenger, Verbote vereinigen | Konzept, Abschnitt 5 | Entwurf |
| `unknown` | gilt nie als `public` | kein stiller Default | Entwurf |
| `@personal_data` | Stufe 3 (#3723) | braucht Zweck und Speicherort | Entwurf |

## 4. Geschützte Typidentität

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Typalias mit IFC-Attribut | wird ein eigener benannter Typ | das Label braucht eine eigene Identität | Nutzer |
| Typalias ohne IFC-Attribut | bleibt durchsichtig | bestehende Programme ändern sich nicht | Nutzer |
| Umwandlung Grundtyp zu geschütztem Typ | erlaubt, der Wert erhält das Label | sonst lässt sich kein Geheimnis anlegen | Entwurf |
| Umwandlung geschützter Typ zu Grundtyp | erlaubt, das Label bleibt am Wert | Casts dürfen Labels nicht entfernen | Entwurf |
| Aufruf einer Funktion ohne Zusammenfassung | `LYX-FLOW-004` | Labels gingen an der Grenze verloren | Entwurf |
| IFC-Attribut an `struct` | das Label gilt für alle Felder und bleibt beim Auslesen erhalten | Konzept, Abschnitt 4.3 | Entwurf |

Gemessen: Ein Alias auf `pchar` nimmt heute jeden `pchar` an.
Zwischen zwei Struct-Typen meldet sema `anderer benannter Typ` (`docs/ifc-bestand.md`, T9 bis T14).

## 5. Senkenklassen

Entscheidung (Nutzer): „Log“ sind Konsole, Dateien, Telemetrie und Fehlertexte.
„Netz“ ist eine eigene Klasse.

| Senke | Klasse | Grund | Herkunft |
|---|---|---|---|
| Ausgabe auf stdout oder stderr, `Print…`, `panic`, `std.log`, `trace…`, `Inspect` | Log | Konsole zählt zum Log | Nutzer |
| Dateiinhalt | Log | Dateien zählen zum Log | Nutzer |
| Dateinamen und Pfade an Syscalls, erweiterte Attribute | Log | sie werden gespeichert oder erscheinen in Fehlertexten | Entwurf |
| Telemetrie und Fehlertexte, auch in Ausnahmen | Log | so entschieden | Nutzer |
| `sys_send`, `sys_sendto`, `sys_sendmsg`, `sys_sendmmsg`, Netzfunktionen der `std` | Netz | die Daten verlassen den Rechner | Nutzer |
| Prozessargumente und Umgebung (`sys_execve`), IPC, Unix-Sockets | Netz | der Empfänger kann die Daten weiterleiten | Entwurf |
| `write` auf unbekannten Deskriptor | Log und Netz zugleich | die strengere Annahme | Entwurf |
| Funktion ohne Modell | unbekannt | kein stiller Default | Entwurf |

IPC heißt Kommunikation zwischen Prozessen.
Der Empfänger ist dort unbekannt. Deshalb gilt dort die strengere Klasse Netz.

Wirkung der Attribute:

| Wert trägt | verboten an | Code | Grund |
|---|---|---|---|
| `@confidential` | Log und Netz | `LYX-FLOW-001` | beide sind öffentliche Ausgaben |
| `@local_only` | Netz | `LYX-FLOW-002` | das Attribut verlangt Verbleib auf dem Rechner |
| `@no_log` | Log | `LYX-FLOW-003` | das Attribut verbietet Protokolle |

Treffen mehrere Regeln zu, meldet lyxc nur den spezifischsten Code: `002` vor `003` vor `001`.
Grund: Ein ausdrückliches Verbot nennt die Ursache genauer als die allgemeine Klasse.

## 6. Attributregister

| Attribut | Ziel | Argument | Stufe |
|---|---|---|---|
| `@confidential` | `type` | keines | 1 (#3708) |
| `@local_only` | `type` | keines | 1 (#3708) |
| `@no_log` | `type` | keines | 1 (#3708) |
| `@flow_sink(kind: "log"\|"network", data: [n])` | Funktion, Parameterindex ab 0 | wie links | 1 (#3711) |
| `@declassify(policy: "…")` | Funktion | Name der Regel | 2 (#3721) |
| `@personal_data`, `@storage`, `@retention`, `@purpose` | `type` | siehe Konzept | 3 (#3723) |

Gründe: Die Daten-Attribute stehen an `type`, weil das Label am Typ hängt.
`@flow_sink` und `@declassify` beschreiben Verhalten und stehen an Funktionen.
Die Stufen folgen den Paketen des Epics #3704.
Ein `@flow_sink` kann nur verschärfen. Es macht keinen Code vertrauenswürdig.
Unbekannte Namen und falsche Ziele sind Fehler.

Die Issue-Texte nennen `@no_network`. Der entschiedene Name ist `@local_only`.

## 7. Fehlercodes

Entscheidung (Entwurf): Das Register ist diese Tabelle. Es gibt bisher kein `LYX-`-Register.

| Code | Bedeutung | ab Stufe |
|---|---|---:|
| `LYX-FLOW-001` | vertrauliche Daten erreichen öffentliche Ausgabe | 1 |
| `LYX-FLOW-002` | Netzverbot verletzt | 1 |
| `LYX-FLOW-003` | verbotene Logausgabe | 1 |
| `LYX-FLOW-004` | unbekannter oder ungeprüfter Datenflusseffekt | 1 |
| `LYX-FLOW-005` | unzulässiger Zweck oder fehlender Kontext | 3 |
| `LYX-FLOW-006` | Speicherregion nicht nachgewiesen | 3 |
| `LYX-FLOW-007` | nicht autorisierte Herabstufung | 2 |

Die Codes 101 bis 109 meldet der Speicherbroker zur Laufzeit (`docs/ifc-broker.md`).

Laufzeitverletzungen erhalten ab Stufe 3 eigene Codes ab `LYX-FLOW-101`.
Diagnosen nennen nie Werte.

## 8. Profile und Schalter

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Schalter | `--flow=off\|report\|explicit\|strict`, Vorgabe `off` | Opt-in | Entwurf |
| `report` | listet Befunde, der Build läuft weiter; die Ausgabe nennt das Profil | ein Bericht ist kein Nachweis | Entwurf |
| `explicit` | verbotene explizite Flüsse sind Fehler | erster nutzbarer Fehler | Entwurf |
| `strict` | zusätzlich Kontrollfluss und geschlossene Grenzen (#3720, Abschnitt 8c) | ab Stufe 2 | Entwurf |
| zwei verschiedene Angaben oder unbekannter Wert | Fehler | keine Herabstufung | Entwurf |
| Verhältnis zu `--capability-profile` | unabhängige Achsen; kein Profil schaltet das andere ein | Rechte und Datenfluss sind zwei Fragen | Entwurf |
| Freigabe | verlangt beide in ihrem strengen Profil (#3756) | ein erlaubter Socket erlaubt keine Daten | Entwurf |

Ein Programm ohne IFC-Attribute erzeugt bytegleiche Artefakte.

### 8b. Regeln für Kontrollfluss und Terminierung (#3717, nur `strict`)

| Punkt | Regel |
|---|---|
| Verzweigung, Schleife, `switch`, `match`, `catch` | alles darin trägt die Kennzeichnung der Bedingung |
| `&&`, `\|\|`, `??` | die rechte Seite trägt die Kennzeichnung der linken |
| `return`, `break`, `continue`, `throw`, `panic`, `exit` unter einer Bedingung | alles Folgende derselben Funktion trägt sie, bei einer Schleife auch ihr Anfang |
| `throw`, `panic`, `exit` in einer aufgerufenen Funktion | gilt ebenso für den Aufrufer |
| `defer` | trägt die Kennzeichnung jedes bedingten Abbruchs der Funktion |
| Terminierung | nicht erfasst: ob eine Schleife endet, gilt nicht als Kennzeichnung |
| Laufzeit, Mikroarchitektur | nicht erfasst |

## 8c. Die Policy-Datei `--flow-trust=<Datei>` (#3720, #3721, #3723)

Der Build gibt die Datei vor. Der Quelltext kann sie weder ergänzen noch ersetzen.
Eine Zeile ist ein Eintrag. `#` leitet einen Kommentar ein. Werte enthalten keine Leerzeichen.

```text
contract <fn> link=<soname> lib=<Datei> sha256=<hex> abi=sysv64 params=<n> owner=<wer> [log=0,1] [net=0] [write=1] [ret=args|unknown] [effects=none|<Rechte>]
trust <Unit-Pfad> sha256=<hex> owner=<wer>
exception <Datei>[:<fn>] code=LYX-FLOW-004 owner=<wer> until=JJJJ-MM-TT reason=<Text>
release <policy> fn=<name> returns=<Typ> lifts=<Dimensionen> sinks=<Senken> purpose=<p> owner=<wer> [sha256=<hex>]
purpose <name>
region <name>
sink <fn> [purpose=<p>] [region=<r>]
worker <absoluter Pfad> sha256=<hex> report=<Datei> owner=<wer>
```

Ein unbekanntes Wort, ein unbekannter oder fehlender Schlüssel und ein doppelter Eintrag sind Fehler.

| Eintrag | Wirkung | Grenzen |
|---|---|---|
| `contract` | Ein Aufruf der `extern fn` ist keine offene Grenze. `log` und `net` nennen die Parameter, die eine Senke sind. `write` nennt Parameter, in die die Funktion schreibt. | Der Vertrag gilt nur bei passendem Hash der Bibliothek, `link` und `params`. Rückrufe sind nicht erlaubt. |
| `trust` | `lyxc` meldet in der Unit kein `LYX-FLOW-004`. | Nur bei passendem Hash der Quelldatei. `LYX-FLOW-001` bis `003` bleiben. |
| `exception` | Ein `LYX-FLOW-004` in Datei oder Funktion bricht den Build nicht. | Nur `004`. Nach `until` bricht jeder Build ab, auch ohne betroffene Stelle. |

`effects=` liest nur die Effektanalyse (`docs/cdc-effekte.md`, #3686). Den Eintrag `worker` liest nur `strict` (ebenda). Die Datei wirkt darum auch mit `--capability-profile`, `@forbid` oder `--effects`.

`lib=` gilt ab dem Verzeichnis der Policy-Datei.
`lyxc` prüft die genannte Datei.
Ob der Lader zur Laufzeit dieselbe Datei nimmt, prüft `lyxc` nicht.

Unter `strict` ist jede Grenze ohne Vertrag ein `LYX-FLOW-004`, auch ohne gekennzeichneten Wert.

## 8d. Freigaben mit `@declassify` (#3721)

`@declassify(policy: "name")` steht an einer freien Funktion.
Ohne passenden Eintrag `release` meldet ein Aufruf `LYX-FLOW-007`.

Ein Aufruf ist autorisiert, wenn alle Bedingungen gelten:

1. Der Eintrag `release` nennt diese Funktion.
2. Die Funktion ist eindeutig und gibt den Typ `returns` zurück, nicht `pchar` oder `string`.
3. Aufrufer und Funktion stehen in verschiedenen Modulen.
4. `sha256` stimmt mit der Quelldatei der Funktion überein. Ohne `sha256` darf der Rumpf keine Senke, keine ungeprüfte Stelle, keinen Abbruch und keinen Schreibzugriff auf Module, Felder oder Parameter haben.

Das Ergebnis verliert nur die Dimensionen in `lifts` (`confidential`, `no_log`, `local_only`).
Fehlt `log` oder `network` in `sinks`, darf das Ergebnis dorthin nicht.

Kommt ein Argument aus einem Parameter der aufrufenden Funktion, ist seine Herkunft dort offen.
Dann gilt jede Einschränkung, die `lifts` nicht nennt.
Eine Hülle um die Freigabe braucht deshalb alle drei Dimensionen in `lifts`.

Eine Unit, die nur als `.lyu` vorliegt, gibt nichts frei. Ihre Kennzeichnungen bleiben.

## 8e. Infrastrukturkennzeichen (#3723)

`@personal_data`, `@purpose("a,b")`, `@storage(region)` und `@retention(days: n, anchor: "x")` stehen an `type`.
`anchor` ist ohne Angabe `capture`.
Zwecke und Regionen müssen als `purpose` und `region` in der Policy-Datei stehen (`LYX-IFC-018`).

| Regel | Verhalten |
|---|---|
| Senke | Nur die Policy-Datei sagt mit `sink`, welchen Zweck und welche Region eine Funktion hat. |
| Zweck | Die Senke muss in der Zweckliste jedes beteiligten Werts stehen, sonst `LYX-FLOW-005`. |
| Region | Dasselbe für die Region, sonst `LYX-FLOW-006`. |
| Frist | Bei gleichem Anker gilt die kürzeste Frist. Verschiedene Anker sind `LYX-FLOW-005`. |
| Durchsetzung | `lyxc` prüft nicht, ob jemand löscht. Die Fristen stehen als Laufzeitanforderung im Bericht. |

Je Übersetzung sind höchstens 9 verschiedene Kombinationen möglich (`LYX-IFC-019`).
Erreicht eine Funktion mit einem Parameter ohne gekennzeichneten Typ zwei verschiedene Senken, gilt keine davon als freigegeben.

## 8f. Buildmanifest (#3722)

Das Manifest ist der Teil `flow` der Verpflichtung `<unit>.program/flow` in `lyx.evidence/1.0` (`--evidence-report`).
Es gibt kein zweites Format.

| Feld | Inhalt |
|---|---|
| `profile`, `policy_version`, `strict_audit` | `strict_audit` ist nur bei `strict` mit `PASS` wahr |
| `violations`, `unchecked` | Anzahl |
| `checked_units` | Dateinamen der geprüften Units, sortiert |
| `trusted_boundaries`, `exceptions`, `releases` | benutzte Verträge und Units, Ausnahmen, Freigaben |
| `runtime_requirements` | Kennzeichen und kürzeste Frist je Senke |
| `uncovered_channels` | nicht erfasste Kanäle |

Artefakt- und Quellhashes stehen in `subject` und `sources`, die Policy-Datei als `flow-trust`.
Gleiche Eingaben ergeben gleiche Bytes. Der Bericht trägt keine Signatur.
Verglichen wird nur linux-x86_64, weil `--flow` andere Ziele abweist (`LYX-IFC-008`).

## 8a. Stand der Umsetzung (#3708 bis #3719)

| Punkt | Verhalten |
|---|---|
| Ziel | nur x86-64 Linux; jedes andere Ziel: `LYX-IFC-008` |
| Geprüft | jede Quelltext-Unit; im `std`-Baum nur, was der Aufrufgraph erreicht |
| Genauigkeit | ohne Ablaufreihenfolge: eine Variable trägt alle je zugewiesenen Kennzeichnungen |
| Felder | nach Feldnamen; ein gekennzeichnetes Feld kennzeichnet das ganze Objekt |
| Funktionsgrenze | Zusammenfassung je Funktionsname; gleiche Namen werden vereinigt |
| Funktionszeiger | die Senken aller Funktionen mit genommener Adresse; das Ziel bleibt `LYX-FLOW-004` |
| Alias | zwei Namen für denselben Speicher: ein Schreiben trifft beide |
| Vertrauensgrenze | FFI, `asm`, Funktionszeiger, Rohspeicher: Zeile `IFC-Vertrauensannahme`; unter `strict` Fehler ohne Vertrag (8c) |
| `LYX-FLOW-004` | in `explicit` Hinweis (`UNPROVEN`, rc 0), in `strict` Fehler |
| `std` | aus dem Quelltext zusammengefasst; registrierte Funktionen behalten die Senkenklasse aus dem Register |
| Meldungen in `std` | `LYX-FLOW-004` ohne Kennzeichnung schweigt dort; `001` bis `003` und Befunde mit Kennzeichnung bleiben |
| Speicher lesen (`peek*`, `atomic_*`, `mmap`) | immer unbekannt: nicht jeder Schreibweg in einen Puffer wird verfolgt |
| Ergebnis einer `std`-Funktion, das eine Adresse sein kann (nicht `bool`, `f32`, `f64`, `void` oder bis 32 Bit) | zusätzlich unbekannt |
| Eingaben (`ArgvGet`, `GetArg*`, `Random`, `rdrand64`, `rdseed64`) | unbekannt |
| `.lyu` | `--compile-unit` schreibt die Angaben, wenn die Unit IFC-Attribute hat oder `--flow` gesetzt ist |
| Unit ohne Angaben | Zeile `IFC: Unit ohne IFC-Angaben`; Aufrufe sind unbekannt |
| Belegbericht | Verpflichtung `<unit>.program/flow`; `PASS` nur ohne Befund und ohne Hinweis, nie in `report` |

Modul- und Feldspeicher über Funktionsgrenzen (#4131):

- `lyxc` führt den Speicher, den ein Modul, ein Feld oder ein Behälter erreicht, als eine gemeinsame Klasse.
- Schreibt eine Funktion einen unbekannten oder gekennzeichneten Wert in diesen Speicher, gilt jeder Zeiger darauf an einer Senke zusätzlich als unbekannt.
- Die Meldung ist dann `LYX-FLOW-004`, nicht `001`. Unter `explicit` baut das Programm.
- Die Klasse ist grob: Auch ein Puffer, in den niemand schreibt, kann gemeldet werden.

Senkenregister (#4131): `tests/ifc_senken_std.txt` führt jede öffentliche Funktion der `std`, die schreibt oder sendet.
`tests/ifc_senken_register_4131_test.sh` meldet eine neue ungeführte Funktion.
Die Liste enthält auch die Konsolenausgabe, aber keine Klassenmethoden und keine Funktionen, die nur `panic` erreichen.
`python3 -I tools/ifc_senken_sonde.py` setzt an jeden `pchar`-Parameter jeder geführten Funktion einen `@confidential`-Wert.
Gemessen sind 1620 Stellen. 12 bleiben still, ohne Fluss zu einer Senke; `tests/ifc_senken_still.txt` nennt sie mit Grund.
Funktionen ohne `pchar`-Parameter und Klassenmethoden sind nicht geprüft.

Ursachen der `LYX-FLOW-004`-Zeilen an `examples/`, gemessen an 83 Programmen mit 529 Zeilen.
Je Messung war nur eine Ursache eingeschaltet. Eine Zeile hat meist mehrere Ursachen, darum ist die Summe größer als 529.
Ohne alle Ursachen blieb keine Zeile. Eine einzelne Ursache abzuschalten, entfernte höchstens 35 Zeilen.

| Ursache | Zeilen allein durch diese Ursache |
|---|---:|
| Argument eines nicht modellierten Builtins gilt als beschrieben | 481 |
| Ergebnis eines Builtins, das Speicher oder Eingaben liefert (`mmap`, `peek64`, `atomic_load`, `sys_read`) | 463 |
| Puffer aus `read`, `sys_read`, `sys_recvfrom` | 382 |
| Modul- und Feldspeicher als gemeinsame Klasse | 299 |
| `extern` oder nicht aufgelöster Aufruf beschreibt Argumente | 32 |
| Aufruf ohne Zusammenfassung | 25 |

An allen 354 Programmen: 247 Programme mit 1568 Zeilen.
Obergrenze, gemessen an allen 354 Programmen: Die beiden ersten Ursachen gemeinsam abzuschalten,
senkt `explicit` von 247 Programmen und 1568 Zeilen auf 197 Programme und 1413 Zeilen.
Eine genauere Beschreibung dieser Builtins entfernt darum höchstens rund ein Zehntel der Zeilen.

`std`-Ergebnisse, die ein Puffer sein können, gelten nicht mehr pauschal als unbekannt.
Sie folgen derselben Regel wie Modul- und Feldspeicher.

Verbleibende Meldungen ohne Geheimnis: Speicherinhalte und Daten von außen bleiben unbekannt.
Sie erreichen eine Senke als `LYX-FLOW-004`, unter `strict` als Fehler.
Messung an `examples/` (207 Programme), gegen den Stand ohne Zusammenfassung der `std` (175a4c7b6):

| Profil | Programme mit `LYX-FLOW-004`, vorher | jetzt | Befunde `001` bis `003` |
|---|---:|---:|---:|
| `explicit` | 197 | 196 | 0 |
| `strict` | 199 | 196 | 0 |

Die gemeldeten Zeilen steigen dabei von 871 auf 1066 (`explicit`) und von 2210 auf 2811 (`strict`).
Gemessen wurde mit einem ungenutzten gekennzeichneten Typ.
Ohne gekennzeichneten Typ prüft `lyxc` nichts und meldet das.

Messung zu #4131 an allen 354 Programmen mit `main` unter `examples/`, gegen lyxc 1.3.16A, mit einem ungenutzten gekennzeichneten Typ:

| Profil | Programme mit `LYX-FLOW-004`, vorher | jetzt | Meldezeilen, vorher | jetzt |
|---|---:|---:|---:|---:|
| `explicit` | 257 | 247 | 1552 | 1568 |
| `strict` | 271 | 262 | 5250 | 5214 |

Die Befunde `001` bis `003` bleiben bei 0. Die zusätzlichen Zeilen sind der Preis für die geschlossenen stillen Fälle.
`std`-Ergebnisse, die ein Puffer sein können, gelten nicht mehr pauschal als unbekannt.
Die Messungen liefen auf einer ausgelasteten Maschine mit 120 s Zeitgrenze je Programm.
Ein Programm ohne Übersetzungsergebnis zählt wie ein Programm ohne Meldung.

`LYX-FLOW-004` entfällt nicht, wenn kein gekennzeichneter Wert entstehen kann.
Grund: Das Konzept, Abschnitt 6.1, sagt: „Ein Typ allein genügt nicht, wenn ein Wert aus einer unmodellierten Quelle kommt.“
Abschnitt 15.3 verlangt, unmodellierte Grenzen im strikten Profil sichtbar abzuweisen.

| Code | Bedeutung |
|---|---|
| `LYX-IFC-001` | Attribut doppelt |
| `LYX-IFC-002` | falsches Ziel |
| `LYX-IFC-003` | Form von `@flow_sink` |
| `LYX-IFC-004` | Parameterindex von `@flow_sink` außerhalb der Funktion |
| `LYX-IFC-005` | Wert von `--flow` unbekannt |
| `LYX-IFC-006` | zwei verschiedene `--flow`-Angaben |
| `LYX-IFC-010` | IFC-Angaben in einer `.lyu` unlesbar |
| `LYX-IFC-015` | Policy-Datei nicht lesbar oder falsch aufgebaut |
| `LYX-IFC-016` | Vertrag oder vertraute Unit passt nicht (Hash, `link`, `params`) |
| `LYX-IFC-017` | Ausnahme abgelaufen |
| `LYX-IFC-018` | Zweck oder Region nicht registriert |
| `LYX-IFC-019` | Form eines Attributs oder mehr als 9 Infrastrukturkennzeichen |
| `LYX-IFC-008` | Ziel ohne IFC |
| `LYX-IFC-009` | `--flow` mit `--lint-only` |

## 9. Berührung mit CDC

| Berührungspunkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Effekt- und Senkentabelle (#3670) | eine Tabelle; IFC ergänzt je Parameter die Senkenklasse | keine zweite Aufzählung | Nutzer |
| Aufrufgraph (#3671) | ein Erreichbarkeitsgraph: IFC nutzt `cg_erreichbar` wie Effekte und CDC. Die Kanten je Aufrufstelle löst IFC weiter selbst über den Namen auf | die Effektanalyse speichert nur Namenskanten, IFC braucht je Stelle die Zuordnung der Argumente | Nutzer |
| FFI-Regeln (#3677) | gleiche Erkennung der Grenze, getrennte Vertrauensregeln | Rechte und Daten sind verschiedene Verträge | Entwurf |
| Bericht (#3680) | ein Schema `lyx.evidence/1.0` | `docs/edp-rahmen.md`, Abschnitt 8 | Entwurf |

Das Vertrauen von CDC in `std.*`/`src.*` gilt für Rechte.
Es gilt nicht für Datenfluss.

## 10. Vertraute Low-Level-Module

Entscheidung (Nutzer): Vertraut ist nur, was in einer Liste mit Hash und Verantwortlichem steht.

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Form der Liste | Datei `--flow-trust=<Datei>`: Pfad oder Bibliothek, SHA-256, verantwortliche Person, Vertrag | prüfbar je Build | Entwurf |
| Vertrag | Eingaben, Rückgabe, Speicheränderungen, Senken, Rückrufe | eine Rechtezuordnung ersetzt keinen Vertrag | Entwurf |
| Hash weicht ab | Fehler; Ausnahme nur befristet (#3720) | ein Wechsel entwertet den Nachweis | Entwurf |
| `std` | Zusammenfassungen aus dem Quelltext berechnen (#3714, über Unit-Grenzen #3715), nicht pauschal vertrauen | sonst ist jede `std`-Funktion unbelegt | Entwurf |

## 11. Offene Entscheidungen des Konzepts (§19)

| §19 | Entscheidung | Abschnitt |
|---|---|---|
| 1 Klassen | kleine feste Menge | 3 |
| 2 Alias | eigene Identität nur mit Attribut | 4 |
| 3 Log | Konsole, Dateien, Telemetrie, Fehlertexte | 5 |
| 4 Low-Level | Liste mit Hash und Verantwortlichem | 10 |
| 5 Plattformen | Stufe 1 nur statisch; Laufzeitkontrollen und Plattformmatrix in #3726 | 8 |
| 6 Konflikte, Sperren, Fristen | Nutzer: die Anwendung verantwortet sie; Lyx setzt durch und protokolliert (#3725) | außerhalb dieses Dokuments |

## 12. Referenzbeispiele

Die Beispiele 1 und 2 übersetzen ohne `--flow`.
Beispiel 3 scheitert mit `--flow=explicit`.

Beispiel 1: Ohne Attribut erreicht ein Geheimnis die Konsole ohne Meldung.

```lyx
type Password = pchar;

fn send(s: pchar) {
    PrintLn(s);
}

fn main(): int64 {
    var p: Password := "geheim"c;
    var m: pchar := StrConcat("pw: "c, p);
    send(m);
    return 0;
}
```

Beispiel 2: Ein Geheimnis als Struct. Zwischen Struct-Typen prüft sema die Identität schon heute (Beispiel 2a).

```lyx
type Password = struct { text: pchar; };

fn check(p: Password, candidate: pchar): bool {
    return StrEquals(p.text, candidate);
}

fn main(): int64 {
    var p: Password;
    p.text := "geheim"c;
    var ok: bool := check(p, "geheim"c);
    PrintInt(ok);
    return 0;
}
```

Beispiel 2a: Die Gegenprobe wird abgewiesen mit `Argument: anderer benannter Typ`.

```lyx-abgewiesen
type Password = struct { text: pchar; };
type Name = struct { text: pchar; };

fn show(n: Name) {
    PrintLn(n.text);
}

fn main(): int64 {
    var p: Password;
    p.text := "geheim"c;
    show(p);
    return 0;
}
```

Beispiel 3:

```text
@confidential
type Password = pchar;

fn example(p: Password) {
    var m: pchar := StrConcat("pw: "c, p);
    PrintLn(m);      // erwartet: LYX-FLOW-001
}
```

## 13. Testfälle aus §15.1 nach Ausbaustufe

Stufe 1 sind die Pakete #3708 bis #3716, Stufe 2 die Pakete #3717 bis #3722, Stufe 3 die Pakete #3723 bis #3726.

| Nr. | Fall | Stufe | Paket |
|---:|---|---:|---|
| 1 | Passwort direkt an `PrintLn` | 1 | #3712 |
| 2 | Passwort über Verkettung zum Netzwerk (`LYX-FLOW-002`) | 1 | #3710, #3712 |
| 3 | Cast auf Basistyp vor Ausgabe | 1 | #3710 |
| 4 | Hash oder Base64 eines Geheimnisses an Log | 1 (Fehler), 2 (Freigabe) | #3710, #3721 |
| 5 | öffentlicher Wert an erlaubte Senke | 1 | #3712 |
| 6 | vertrauliche Daten an lokalen Vergleich | 1 | #3712 |
| 7 | geheimnisabhängige Auswahl öffentlicher Literale | 2 | #3717 |
| 8 | Referenz auf geschütztes Feld nach Alias-Schreibzugriff | 2 | #3718 |
| 9 | unbekannter FFI-Aufruf mit geschütztem Argument | 1 (Meldung), 2 (Abweisung in `strict`) | #3713, #3720 |
| 10 | gemischte Daten mit unvereinbaren Zwecken | 3 | #3723, #3724 |
| 11 | unbekannter Speicherstandort | 3 | #3724 |
| 12 | Wiederherstellung eines abgelaufenen Datensatzes | 3 | #3725 |

## 14. Abnahme von #3707

| Punkt | Abschnitt |
|---|---|
| Klassenmenge | 3 |
| Typidentität und Alias | 4 |
| Senkenklassen | 5 |
| Fehlercode-Schema | 7 |
| Profile und CLI | 8 |
| Berührung mit CDC | 9 |
| Referenzbeispiele und Grenzen | 12, 1 |
| Testfälle aus §15.1 je Stufe | 13 |

Offene Punkte für neue Issues:

1. Titel von #3708 auf `@local_only` ändern.
2. Senken-Sonden: 50 von 50 sendenden Builtins belegt (`docs/ifc-bestand.md`).
3. Zusammenfassungen für 11 nicht gemessene Klassenmethoden der `std` (#3714 prüfen).
