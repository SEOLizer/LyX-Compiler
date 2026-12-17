# Befund- und Berichtsvorlage

Vor dem Anlegen: `gh issue list --search "W0nn" --state all` (Überschneidung); ein Issue je Ursache; Prämisse falsch → schließen und neu aufsetzen (CLAUDE.md). Text **inline** an `gh` (keine /tmp-Datei); Backticks nur über Datei im Repo-Baum. Issues ohne Zugriff als Datei unter `docs/issues/` ablegen.

## Befund
**Titel:** `Linter: <Code> <Symptom in einem Satz>`  
**Art:** bestätigter Fehler | Verbesserung | Sprachfrage (Klärungsbedarf)  
**Klasse:** unerreichbar | falsche Diagnose | falsche Position | False Positive | False Negative | Textqualität | Testlücke  
**Revision / Compiler:** `git rev-parse --short HEAD` · `lyxc --version`  
**Minimalquelle:** (Lyx, getestet, mit `// EXPECT`)  
**Befehl:** `lyxc --lint-only [--warn-all] datei.lyx`  
**Erwartet / Tatsächlich:** (wörtlich)  
**Begründung des Orakels:** (Spezifikationsstelle oder Regelabsicht)  
**Ursache (gesichert/Vermutung):** … Stelle `src/frontend/linter.lyx:ZEILE`  
**Auswirkung · Korrektur · Regressionstest:** Sonde unter `.claude/skills/lyx-linter-test/examples/` oder `tests/regression/lint/`, in `tests/liste-parallel.txt` eintragen; Sonde trägt `// KNOWN: #n` bis zum Fix.

## Bericht (Vollaudit)
1. Zusammenfassung: Regeln geprüft, Sonden ausgeführt, PASS/FAIL/KNOWN_RED/UNSUPPORTED/nicht ausgeführt, bestätigte Lücken, FP, FN, Diagnoseprobleme.
2. Regelübersicht (Tabelle aus `rule-catalog.md`, mit Datum).
3. Analyseabdeckung: Kontexte × Tiefen (Matrix aus test-methods.md; leere Zellen = ungemessen).
4. Priorisierte Befunde (Reihenfolge: wirkungslose Regeln → falsche Diagnosen → Semantiklücken mit hohen Folgen → fehlende Tests → Kontexte → Datenfluss/Typ → Metamorphes → Speicher/Kontrollfluss → Fuzzing → Mutation).
5. Nächste Schritte.
Gemessen und Schluss getrennt halten; nichts „funktioniert" nennen, was nicht lief.
