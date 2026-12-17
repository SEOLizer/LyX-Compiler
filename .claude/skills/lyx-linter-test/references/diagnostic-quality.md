# Diagnosequalität

Istzustand (gemessen): `datei:ZEILE: Wnnn Text` auf stderr. Code stabil (W001–W020, **Codes nie umnummerieren**; neue anhängen, abgeschaltete bleiben reserviert). Schweregrad: nur Gruppe D/S (D = immer, S = `--warn-all`); alle Meldungen „Warnung", kein error/note/help. Keine Spalte, kein Bereich, keine Notes, keine Fixes, kein JSON/SARIF.

## Prüfpunkte je Meldung
1. Code richtig, eindeutig, stabil (Text ändern darf Code nicht ändern).
2. Text nennt: was (Ausdruck/Name), warum, ggf. Korrektur. Beispiel Soll: `W001 Variable 'u' wird nie gelesen`; Ist: `W001 unused variable` (Name fehlt; W009 nennt ihn). Sprache einheitlich (Ist: Englisch, Kopfkommentare Deutsch — Konvention klären, nicht ändern ohne Auftrag).
3. Textlänge: handgezählt → vollständig vergleichen (kein Abschneiden).
4. Zeile: auf dem betroffenen Ausdruck, nicht auf der Funktionsdeklaration, wenn der Ausdruck lokalisierbar ist; Mehrzeiler (Startzeile?), Tab, Unicode (Zeilen zählen `\n`; Spaltenzählweise erst definieren, wenn Spalten kommen: Bytes vs. Zeichen festlegen und testen), importierte Dateien (Dateiname der Meldung = Quelldatei?).
5. Duplikate: dieselbe Stelle zweimal (W014+W007).
6. Zusatzkontext (Note): nur wenn er Verständnis bringt (Deklarationsort bei W008).
7. Fixes: nur vorschlagen, wenn sicher; Prüfung = auf Kopie anwenden → neu parsen → sema → neu linten → Verhaltenstest → keine neuen Warnungen. Stufen (aus rustc/Clippy): sicher / vermutlich / manuell. Heute gibt es keine Fixes; nicht erfinden.
8. Maschinenlesbar: nur auf ausdrücklichen Auftrag entwerfen. Vorschlag-Rahmen: Felder code, category, severity, message, file, startLine/startColumn/endLine/endColumn, notes[], fixes[], `schemaVersion`; Abbildung auf SARIF 2.1.0 (`ruleId`, `level`, `locations[].physicalLocation.region`). `fixes` in SARIF nicht am Volltext belegt (siehe research.md). Stabil/deterministisch sortiert (Datei, Zeile, Code).
9. CLI: Exitcodes (Ist: 0 bei Warnung; `--warnings-as-errors` → 1), Strom (stderr), Farbe/Pipe, Reihenfolge, mehrere Dateien (Ist ungeprüft: `lyxc` lintet je Aufruf eine Quelle + Importe? messen), unterdrückte Regeln (Ist: nur Gruppenschalter, **kein** Pragma/Disable je Regel gefunden — nachprüfen), fehlerhafte Eingabe (rc 1).

## Schweregradvorschlag (Entwurf, nicht beschlossen)
Trennen: *Kategorie* (correctness, suspicious, style, perf) von *Level* (error/warn/allow, konfigurierbar) — wie Clippy. Heutige D-Gruppe ≈ correctness/suspicious, S ≈ style. Ein sicher nachgewiesener Fehler gehört in sema (Error), nicht in eine Warnung.
