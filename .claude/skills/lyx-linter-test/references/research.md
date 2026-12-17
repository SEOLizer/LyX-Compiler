# Recherche (Abruf 2026-12-17)

Gelesen = Primärseite per WebFetch abgerufen (Zusammenfassung durch ein Hilfsmodell, keine Wortkopie). Suche = nur Suchtreffer, **nicht** am Volltext belegt — nicht als Beleg verwenden.

| Quelle | URL | Status | Erkenntnis | Übertragbar auf Lyx | Grenze |
|---|---|---|---|---|---|
| Clippy: Adding lints | https://doc.rust-lang.org/clippy/development/adding_lints.html | gelesen | UI-Tests `tests/ui/*.rs` + `.stderr`, Erwartungsmarker `//~`, `.fixed` für Autofix, Bless-Workflow (`cargo uibless`), Kategorien (pedantic, nursery, restriction, style…) | Golden + Inline-Marker (→ `// EXPECT`), Bless nur nach Prüfung, Kategorie ≠ Level | Kein Fix-Konzept im Lyx-Linter |
| Clippy: Writing tests | …/writing_tests.html | gelesen | Erst Tests (positiv+negativ), dann Logik; `ui-toml` für Konfig | Sondenpaare, Konfig-Fälle ≈ `--warn-all` | Applicability hier nicht erklärt |
| Clippy: Defining lints | …/defining_lints.html | gelesen | Doku-Pflicht je Lint (What/Why/Example) | Je Regel Katalogzeile mit Grund | — |
| rustc JSON | https://doc.rust-lang.org/rustc/json.html | gelesen | Diagnostic: code, level, spans (line/column/byte, is_primary), children, `suggestion_applicability` (MachineApplicable/MaybeIncorrect/HasPlaceholders/Unspecified) | Vorbild für Maschinenformat und Fix-Stufen | Lyx hat nichts davon |
| ESLint RuleTester | https://eslint.org/docs/latest/integrate/nodejs-api | gelesen | `valid`/`invalid`; je Fehler messageId, line, column, endLine, endColumn; `output` für Fix, `suggestions` | messageId ≈ Wnnn statt Text prüfen; valid/invalid-Paare | Keine Spalten in Lyx |
| SARIF 2.1.0 | https://docs.oasis-open.org/sarif/sarif/v2.1.0/sarif-v2.1.0.html | teils (result §3.27, region §3.30) | result: message, ruleId, level, locations; region: startLine Pflicht | CI-Format möglich | **`fixes` (§3.55–3.57) nicht gelesen**; nur auf Auftrag |
| Clang Diagnostics | https://clang.llvm.org/diagnostics.html | gelesen | Source ranges, Notes, Fix-its (nur lokal/klein) | Zielbild für Notes/Bereiche | Beschreibt Format, keine Testmethode |
| Clang `-verify` | https://clang.llvm.org/docs/InternalsManual.html („Verifying Diagnostics") | gelesen | `expected-warning {{..}}`, `@+1`/`@-1`, Zähler, Teilstring, `-re`, Präfixe | Direktes Vorbild von `lintprobe.sh` | Zeilenbezug, keine Spalte |
| FileCheck / TestingGuide | https://llvm.org/docs/CommandGuide/FileCheck.html, …/TestingGuide.html | gelesen | CHECK/-NOT/-NEXT/-DAG; Negativtests verlangt; XFAIL/UNSUPPORTED | CHECK-NOT ≙ Negativprobe; UNSUPPORTED/KNOWN-Status | lit/FileCheck nicht im Repo |
| LibFuzzer | https://llvm.org/docs/LibFuzzer.html | gelesen | `-max_total_time`, `-timeout`, `-rss_limit_mb`, `-minimize_crash` | Zeit-/Speicherdeckel, Minimierung | Struktur-Mutatoren dort nur verwiesen; kein libFuzzer für Lyx |
| EMI (Le, Afshari, Su, PLDI 2014, „Compiler Validation via Equivalence Modulo Inputs") | https://www.cs.ucdavis.edu/~su/publications/emi.pdf | gelesen (PDF) | Varianten durch Ändern nicht ausgeführten Codes; Differenztest | Dead-Code-Relation für Linter | Orakel dort = Ausführungsgleichheit; Linter führt nichts aus |
| Csmith (Yang et al., PLDI 2011) | https://users.cs.utah.edu/~regehr/papers/pldi11-preprint.pdf | gelesen (PDF) | Zufallsprogramme ohne UB, Differenztest | Generator für gültige Lyx-Programme | Braucht Referenzimplementierung; Linter hat keine |
| Papadakis et al., Mutation Testing Advances (2017) | https://mutationtesting.uni.lu/survey.pdf | nur Titel bestätigt | Äquivalente Mutanten unentscheidbar | Bewertungsregel „überlebend ≠ Lücke" | Inhalt nicht ausgewertet |
| Jia & Harman, Mutation Testing Survey | (Suche) | Suche | — | — | nicht belegt, nicht zitieren |
| Statfier / Studien zu Fehlern in Static Analyzern (arXiv 2408.13855, 2402.14366) | (Suche) | Suche | Hypothese: Metamorphik findet FN/FP | Metamorphe Relationen (Umbenennen, Leerzeilen) | **Nicht am Volltext gelesen**; Zahlen nicht übernehmen |
| ESLint-Fix-Tests, clang-tidy fix-Tests | (Suche) | Suche | Fix anwenden, Ergebnis vergleichen | Fix-Prüfkette in diagnostic-quality.md | Kein Beleg für „neu parsen" als Pflichtschritt — eigene Festlegung |

Nicht recherchiert (nur genannt): GCC-Diagnostics, Abstract Interpretation/Dataflow, Symbolic Execution — für Lyx erst relevant, wenn der Linter Typ- und Datenflussinformation bekommt (heute keine).
Eigene Festlegungen (kein Quellenbeleg): Statusmenge PASS/FAIL/KNOWN_RED/STALE_KNOWN, Dead-Code-Relation als Linter-Variante von EMI.
