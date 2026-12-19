---
name: lyx-linter-test
description: Prüft und verbessert die Qualität des Lyx-Linters (src/frontend/linter.lyx, Codes W001–W020, lyxc --lint/--lint-only/--warn-all) — Regeln auf Auslösbarkeit, False Positives, False Negatives, Zeilenpositionen, Meldungstexte und AST-Kontexte (freie Funktion, Klassenmethode, verschachtelt) messen, Positiv-/Negativsonden schreiben, Wirksamkeit der Tests per Mutation und metamorphe Tests prüfen, Befunde als Issue aufbereiten. Nutzen bei - Linter testen, Linter-Regel prüfen oder neu entwickeln, Linter-Lücken/False Positives/False Negatives suchen, Compilerdiagnosen analysieren, Diagnosetexte oder -positionen verbessern, Regressionstests für Diagnosen, Änderungen an linter.lyx, parser-Knotennummern, sema oder AST die den Linter betreffen, "meldet der Linter das", "W013 feuert nie", "Warnung falsch". Auch explizit über /lyx-linter-test. NICHT für Sprachsemantik-Bugs im Codegen (dafür lyx-dev) und nicht für Stil des Lyx-Quelltexts.
allowed-tools: Read, Grep, Glob
---

# Lyx-Linter prüfen

Eine Regel gilt erst als geprüft, wenn **Auslösung, Nichtauslösung, Zeile und
Meldungstext** gemessen sind. Eine `lnt_warn(...)`-Zeile im Quelltext ist keine
funktionierende Regel (#2947: sechs von zwanzig Codes hatten keine Aufrufstelle;
#3402: W013/W017 haben eine und feuern trotzdem nie).

Sprachsemantik und Codegen (kein Linter): Skill `lyx-language-verification`.

## Umfang aus dem Auftrag ableiten

| Auftrag | Tun |
|---|---|
| eine Regel (`prüfe W013`) | Katalogzeile lesen → Sondenpaar → Kontexte der Regel → fertig |
| False Positives / Negatives | Phase 3, nur die genannten Regeln, Korpus-Gegenprobe |
| Diagnosetexte/-positionen | `references/diagnostic-quality.md` |
| Änderung seit Commit | `git diff --name-only`, betroffene Codes aus dem Diff, nur diese + `make`-Linter-Tests |
| Wirksamkeit der Tests | Phase 5 (Mutation, nur in Kopie) |
| Vollaudit | Phasen 0–6 der Reihe nach, Bericht nach `references/issue-template.md` |

Kleiner Auftrag ⇒ kein Vollaudit.

## Phasen

0. **Baseline und Herkunft.** `./lyxc --version`, `git rev-parse --short HEAD`,
   `ls -l lyxc` gegen `git log -1 --format=%cd -- src/frontend/linter.lyx`.
   Ist `lyxc` älter als der letzte Linter-Commit → alte Binary
   (CLAUDE.md: „Regression" = alte Binary, bis das Gegenteil belegt ist);
   `make bootstrap`, nie `make clean`. Bestehende Linter-Tests laufen lassen:
   `tests/lint_output_test.sh tests/linter_*_test.sh`, Golden-Dateien in
   `tests/regression/lint/`. Vorhandenes zuerst lesen (`references/lyx-analysis.md`).
1. **Inventar.** Regeln aus `references/rule-catalog.md` (gemessener Stand,
   Datum beachten) — bei Zweifel neu messen: `grep -n "lnt_warn(" src/frontend/linter.lyx`.
   Historische Issues (#3402, #3399, #2947, #2958) als Hinweis, **am Baum
   nachmessen**, nicht übernehmen.
2. **Sonden.** Je Regel ein Paar *positiv* (`// EXPECT Wnnn` auf der
   Diagnosezeile) und *negativ* (verdächtig aussehend, aber korrekt, ohne
   EXPECT). Muster in `examples/`. Syntax **nur** aus Parser, `docs/ebnf.md`,
   `tests/` und laufenden Beispielen ableiten (Skill `lyx-dev`): `:=`
   Zuweisung, `==` Vergleich, `as` für Casts, Typnamen `int64`/`uint8`/`f64`,
   keine Zeiger-Syntax. Scheitert eine Sonde schon vor dem Linter, ist sie
   `UNSUPPORTED` und zählt nicht.
3. **Lauf.** `scripts/lintprobe.sh -o <scratchpad>/ergebnis.tsv examples/*.lyx`
   (Deckel `ulimit -v`, `timeout` eingebaut). Status: PASS FAIL KNOWN_RED
   STALE_KNOWN UNSUPPORTED TIMEOUT CRASH.
4. **Tiefe und Kontext.** Dieselbe Regel in Matrix `references/test-methods.md`
   §Kontexte (freie Funktion, Methode, if/else, while/for, verschachtelt,
   Import) und §Tiefe (Literal → Konstante → Variable → Ausdruck →
   interprozedural). Zuerst „X geht, Y nicht — bei identischem Objekt": dann
   fehlt eine *Herkunft/ein Kontext*, kein Rechenfehler (CLAUDE.md).
   Fehlende Analysefähigkeit ⇒ Erweiterungskandidat, kein Defekt.
5. **Testgüte.** Metamorph (Umbenennen, Kommentare, Leerzeilen, Zerlegen:
   Code bleibt, Zeile verschiebt sich um erwarteten Betrag) und Mutation des
   Linters **nur in Kopie** (`references/test-methods.md`). Überlebende Mutante
   fachlich bewerten; äquivalente beweist keine Lücke.
6. **Befund.** Reproduzierbar mit Minimalcode, Befehl, erwartet/tatsächlich,
   Revision. Vorher `gh issue list --search` auf Überschneidung. Ein Issue je
   Ursache, nicht je Syntaxvariante. `gh` ohne `--body-file` für /tmp
   (CLAUDE.md); Text inline oder Datei im Repo-Baum.

## Harte Regeln

- **Compilerfehler ≠ Lintwarnung.** Fehlt eine *notwendige* Prüfung (z. B.
  #3399: `var b: uint8 := 300` wird still zu 44), gehört sie in sema/Compiler,
  nicht in eine Linterregel. Spezifikation unklar → als Klärungsfrage melden.
- **Beide Seiten messen** (Positiv und Negativ), sonst ist eine zu weite Regel
  unsichtbar. **Wert und Position messen**, nicht nur „irgendeine Warnung".
- **Fremdmeldung an der Originalquelle prüfen**; Minimalnachbau kann das
  Problem verlieren.
- **Kein Test darf eine offene Lücke voraussetzen**: bekannte Rote mit
  `// KNOWN: #Issue ZEILE:Wnnn` markieren, nicht entfernen.
- Eingaben und Ausgaben nie raten: Eine nicht ausgeführte Sonde ist nie PASS.
- Linter-Quelle **nicht** ändern, außer der Auftrag verlangt den Fix; Mutation
  nie im Arbeitsbaum des Nutzers (`git worktree`/Kopie im Scratchpad).
- Neue Sonden/Tests, die dauerhaft bleiben: in `tests/liste-parallel.txt`
  eintragen (sonst rügt `tests/test_coverage_test.sh`).
- Keine Qualitätsurteile über „den Linter" ohne Messung; Ergebnisse als
  „gemessen: …" bzw. „Schluss: …" trennen.

## Unbekannte Semantik / fehlende Werkzeuge

Sprachregel nicht belegbar → nicht erraten: in `docs/ebnf.md`, `docs/SPEC.md`,
`docs/DATATYPES.md`, DokuWiki nachsehen, sonst als offene Frage melden und Sonde
als INCONCLUSIVE führen. Kein `qemu`/`gh`/Netz → im Bericht nennen, was
ungeprüft blieb.

## Referenzen

- `references/rule-catalog.md` — W001–W020, gemessener Zustand
- `references/lyx-analysis.md` — Pipeline, Knotentabelle, Ausgabeformat, Testbestand
- `references/test-methods.md` — Matrizen, Metamorph, Mutation, Fuzzing, Orakel
- `references/diagnostic-quality.md` — Code, Schweregrad, Text, Position, Fixes, Formate
- `references/research.md` — Quellen mit Übertragbarkeit
- `references/issue-template.md` — Befund- und Berichtsvorlage
