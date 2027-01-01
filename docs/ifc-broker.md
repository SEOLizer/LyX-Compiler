# Speicherbroker zu den Information Flow Contracts

Dieses Dokument beschreibt `std/flow/broker.lyx` für Entwicklerinnen und Entwickler, die Daten mit Speicherort, Zweck und Frist ablegen.

Der Broker ist eine Laufzeitbibliothek. Er ist **keine Zusage des Compilers**.
Er wirkt nur auf Daten, die Ihr Programm über ihn speichert und lädt.
Wer die Datenbank direkt öffnet, umgeht ihn.

## Aufbau

| Teil | Aufgabe |
|---|---|
| Policy-Datei | nennt Policies, geprüfte Speicherorte und den Takt des Löschlaufs |
| Datenbank (SQLite) | hält die Datensätze. Sichern und wiederherstellen dürfen Sie diese Datei. |
| Kontenbuch (SQLite) | hält Zeitanker, Löschmarken, Sperren, Entscheidungen und die höchste gesehene Zeit. **Nicht** mit den Daten sichern oder zurückspielen. |
| Schlüssel | mindestens 32 Byte für die Datensätze, mindestens 32 Byte für den Zweckkontext |

Policy-Datei:

```text
policy kunde region=eu purpose=support days=30
backend daten.db primary=eu replicas=none backups=eu
sweep interval=86400
```

`backend` nennt den Dateinamen der Datenbank.
`primary`, `replicas` und `backups` müssen alle in der Region der Policy liegen. `none` heißt: Es gibt keine.
Fehlt eine Angabe, lehnt der Broker ab.

Diese Angaben sind Ihr Nachweis. Der Broker prüft nicht, wo die Dateien liegen.
Er prüft auch nicht, wer die Policy-Datei geschrieben hat. Schützen Sie die Datei vor Änderungen.

## Aufrufe

| Aufruf | Zweck |
|---|---|
| `BrokerOpen(policy, datenbank, kontenbuch, key, keyLen, ctxKey, ctxLen)` | öffnen; `0` bei Fehler |
| `BrokerKontext(ctxKey, ctxLen, zweck, bis)` | Zweckkontext ausstellen. Das tut die Komponente, die den Zweck autorisiert. |
| `BrokerStore(h, kontext, id, policy, daten)` | speichern; `0` oder Code |
| `BrokerLoad(h, kontext, id)` | laden; bei Ablehnung `NULL` |
| `BrokerCode(h)` | Code des letzten Aufrufs |
| `BrokerSweep(h)` | Löschlauf; Anzahl gelöschter Sätze oder `-Code` |
| `BrokerSperre(h, id, an, wer, grund)` | rechtliche Sperre setzen oder aufheben |
| `BrokerStatus(h)` | Alarm, wenn der Löschlauf überfällig ist |
| `BrokerUhr(h, sekunden)` | vertrauenswürdige Zeit Ihres Zeitdienstes; `0` nimmt die Systemuhr |
| `BrokerClose(h)` | schließen |

Die Daten sind Text ohne Nullbyte.

## Laufzeitcodes

Jede Ablehnung schreibt eine Zeile auf die Fehlerausgabe, zum Beispiel `LYX-FLOW-103 op=store`.
Die Zeile enthält keine Nutzdaten und keine Datensatzkennung.

| Code | Bedeutung |
|---|---|
| 101 | Zweckkontext gefälscht, abgelaufen oder für einen anderen Zweck |
| 102 | Policy-Datei nicht lesbar oder Policy unbekannt |
| 103 | Speicherort nicht nachgewiesen |
| 104 | Datensatz, Label oder Kontenbuch verändert oder nicht lesbar; Policy-Wechsel |
| 105 | Frist abgelaufen oder Satz gelöscht |
| 106 | Datenbankfehler oder Satz fehlt |
| 107 | Uhr liegt mehr als 300 Sekunden hinter der höchsten gesehenen Zeit |
| 108 | Löschlauf überfällig; der Broker speichert dann nichts Neues |
| 109 | Satz unter rechtlicher Sperre; kein Überschreiben |

## Fristen, Löschen, Wiederherstellung

Ihre Anwendung verantwortet Fristen und Sperren. Lyx setzt sie durch und protokolliert.

- Die Frist zählt ab dem ersten Speichern einer Kennung. Erneutes Speichern setzt sie nicht zurück.
- Rufen Sie `BrokerSweep` mindestens im Takt `sweep interval` auf. Vor dem ersten Lauf speichert der Broker nichts.
- Lassen Sie Ihre Überwachung `BrokerStatus` abfragen. `108` ist der Alarm.
- Der Löschlauf setzt zuerst eine Löschmarke im Kontenbuch und löscht dann den Satz.
- Anker und Frist liest der Löschlauf nur aus dem Kontenbuch. Kann er einen Satz nicht beurteilen, bleibt der Satz stehen. Der Lauf liefert `-104` und gilt nicht als erfolgt.
- Der Broker schaltet `PRAGMA secure_delete` ein. SQLite überschreibt damit gelöschte Daten in der Datenbankdatei. Für Sicherungen und das Dateisystem darunter gilt das nicht.
- Spielen Sie eine Sicherung zurück, bleibt ein gelöschter oder abgelaufener Satz gesperrt. Der nächste Löschlauf entfernt ihn.
- Eine Sperre verhindert Löschen und Überschreiben. Nach Fristablauf bleibt der Satz trotzdem unlesbar.
- Sicherungen und Replikate selbst löscht der Broker nicht. Geben Sie ihnen eine eigene Aufbewahrung.

## Grenzen

- Der Broker erkennt nicht, wenn jemand eine **ältere gültige Fassung** eines Datensatzes zurückschreibt. Der Schutz prüft die Echtheit, nicht die Neuheit.
- Wer das Kontenbuch zurücksetzt, hebt Löschmarken und Uhrenschutz auf.
- Stellt jemand die Uhr weit vor, löscht der nächste Lauf zu früh. Das lässt sich nicht rückgängig machen.
- Ein Prozess zur selben Zeit. Gleichzeitige Schreiber sind nicht geprüft.
- Die Daten liegen unverschlüsselt in der Datenbank.
- Der Broker gibt Zwischenspeicher nicht frei. Für Dauerläufer ist der Speicherbedarf nicht gemessen.

## Plattformmatrix

Stand 2026-12-27, gemessen mit `tests/ifc_abnahme_3726_test.sh`.

| Plattform | Broker baut | Laufzeitkontrollen nachgewiesen | Grund |
|---|---|---|---|
| linux-x86_64 | ja | ja | |
| linux-arm64 | ja | **nein** | keine `libsqlite3` für das Ziel, nicht ausgeführt |
| linux-riscv64 | ja | **nein** | wie arm64 |
| macOS x86_64 | **nein** | **nein** | `extern fn` wird auf diesem Ziel nicht gebunden (#2836) |
| macOS arm64 | **nein** | **nein** | `libsqlite3.so.0` hat keine macOS-Entsprechung (#2836) |
| Android arm64 | ja | **nein** | nicht ausgeführt |
| Android x86_64 | **nein** | **nein** | nur mit `--shared` (#2118) |
| ESP32 (xtensa) | **nein** | **nein** | kein `alloc` auf freistehendem Ziel |
| `lyxos-kernel` | ja | **nein** | nicht ausgeführt; das Ziel hat laut `lyxc --help` keine POSIX-Importe |
| Windows | **nein** | **nein** | Systemaufruf ohne Windows-Entsprechung (#2519) |
| LyxOS | **nein** | **nein** | `extern fn` nicht bindbar (#2140) |
| wasm32 | **nein** | **nein** | fehlendes Builtin |

Auf allen Plattformen mit „nein“ sagt Lyx keine Laufzeitkontrolle zu.

Die Compilerprüfung (`--flow`) gibt es nur für linux-x86_64.
