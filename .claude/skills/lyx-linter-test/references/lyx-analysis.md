# Lyx-Pipeline und Linter (belegt am Baum)

- Pipeline in `src/lyxc.lyx` (~3190): Lexer → Parser → Sema → **Linter** (`--lint`, `--lint-only`, `--no-lint`; `--warn-all`/`-Wall`; `--warnings-as-errors`) → IR → Codegen.
- Linter: `src/frontend/linter.lyx` (~1100 Zeilen), Klasse `Linter`, Präfix `lnt_`. Knotenkonstanten `LNK_*` sind **Kopien** der Parser-`NK_*` — Drift ist die Fehlerklasse von #2958 (falsche Nummern: LNK_CAST, THROW). `tests/linter_klassenmethoden_2958_test.sh` hält Tabellen zusammen; bei Parseränderung neu fahren.
- Einstieg `Lint(head)` besucht auf Modulebene nur IMPORT, FUNC_DECL, TYPE_DECL (→ Methodenkette `c1`). Alles andere dort bleibt ungelintet.
- Ausgabe: stderr, `datei:ZEILE: Wnnn Text`, eine Zeile je Meldung, **keine Spalte, kein JSON, kein SARIF, kein Schweregrad im Text**. `lnt_warn(code, msg, len, line)` — Meldungstextlänge ist **handgezählt**: abgeschnittene/überlange Texte sind eine Fehlerklasse (#1137), Text immer vollständig vergleichen.
- Gruppen: `lnt_gruppe` (D/S); unterdrückte S-Meldungen werden nicht gezählt.
- Exit (gemessen): `--lint-only` mit Warnungen → rc 0; mit `--warnings-as-errors` → rc 1; unlesbare Datei → rc 1 (`Error: Cannot read input file`). Copyright-Banner steht auf **stdout**, Warnungen auf **stderr** — Erwartungen ohne Banner formulieren (CLAUDE.md).
- Zeilen: ab 1.2.x korrigiert (#1137: Token bekam die Zeile des vorigen).
- Testbestand: `tests/lint_output_test.sh` (14 Prüfungen: Zeile, Text, Strom), `tests/linter_schalter_2946_2947_test.sh`, `tests/linter_klassenmethoden_2958_test.sh`, Golden `tests/regression/lint/*.lyx` (7 Dateien, Suite `tests/suite-full.txt`; nur W001/2/3/4/6/7/8/9 + 16/20 laut #3402), `tools/lint_bestand.sh` / `make lint` (Zahlen je Code über `src/`, macht nichts rot; Korpusprobe).
- Eintragen neuer Tests: `tests/liste-parallel.txt`; Wächter `tests/test_coverage_test.sh`.
- Spracheigenheiten für Sonden: `:=` Zuweisung, `==` Vergleich, `as` Cast, Typnamen `int8..int64`, `uint8..uint64`, `f32/f64`, `pchar`; `type K = class { felder; fn M() {...} };`; Kommentare `//`. Grammatik: `docs/ebnf.md`. Nicht raten — bei Zweifel Skill `lyx-dev`.
- Bekannte Nachbarprüfungen, die **nicht** der Linter sind: sema (Typfehler, #3399), `@stack_limit`-Rekursion (CallGraph in lyxc.lyx), Capabilities-Warnung (`tests/lyxos_caps_warnung_test.sh`, `grant_warnung_test.sh`). Diese Meldungen nicht als Linterregeln zählen.
- Sprachmerkmale ohne Linterabdeckung (Ausblick, nicht gemessen): Speicherverwaltung (`alloc`/`free`), Division durch 0, Überlauf, Shift-Breiten, Nebenläufigkeit — vor Planung erst prüfen, ob Lyx dafür eine Spezifikation hat (docs/SPEC.md, docs/DATATYPES.md).
