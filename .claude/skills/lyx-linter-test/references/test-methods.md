# Testverfahren

## Orakel
Erwartung kommt aus (a) Sprachdefinition (`ebnf.md`, `SPEC.md`, `DATATYPES.md`), (b) dokumentierter Regelabsicht (Kopf von `linter.lyx`), (c) gebauter Sonde mit bekannter Wahrheit. **Nie** aus der aktuellen Linterausgabe (sonst Selbstbestätigung). Ist die Absicht unklar → Klärungsfrage, Status INCONCLUSIVE.

## Sonde (Clang-`-verify`-Prinzip)
`// EXPECT Wnnn [Wmmm]` auf der Diagnosezeile; ohne EXPECT = Negativprobe. `lintprobe.sh` vergleicht die Menge (Zeile, Code), Doppelmeldungen zählen. `// FLAGS:` Schalter, `// KNOWN: #n ZEILE:Wnnn` (Zeile 1-3) bekannter roter Befund: deckt nur die genannten Paare. Uebersetzungsfehler, fehlende Datei und rc != 0 sind UNSUPPORTED, nie PASS. Nur Zeilen — Spalten gibt der Linter nicht aus (Lücke für Spaltenprüfung, siehe diagnostic-quality.md).
Text prüfen zusätzlich: `lyxc ... 2>&1 | grep ':ZEILE: Wnnn '` und vollständigen Wortlaut vergleichen (Längenfehler #1137).

## Kontextmatrix (je Regel durchgehen, Lücken notieren)
freie Funktion · Klassenmethode · Konstruktor/Destruktor (falls vorhanden) · if-Zweig/else · while · for/range · verschachtelt (≥3) · nach return/break · Modulebene (`con`, `var` global!) · importierte Unit · Generics (vor/nach Instanz, nur wenn Parser sie kennt, `project_lyx_generische_typen`). Gemessener Ausfall: Modulebene (W005), toter Code (W001).

## Tiefenleiter (je Fehlerklasse)
Literal → `con` → lokale Variable → Ausdruck → vorherige Zuweisung → Verzweigung → Funktionsrückgabe → Methode → importierte Funktion. Je Stufe notieren: nötige Analyse (Syntax / Konstantenfaltung / Typ / lokaler Datenfluss / interprozedural / Modul). Erwarte nur, was die Regelabsicht verspricht; der Rest = Erweiterungskandidat, kein Defekt. Heute hat der Linter **keine Typinformation und keinen Datenfluss** (nur Namenstabelle, Lese-/Änderungsflags).

## Metamorph
Transformationen, die den Regelbefund erhalten: Bezeichner umbenennen (Stilregeln W003–W005 ausnehmen), Kommentare/Leerzeilen einfügen (Zeile verschiebt sich um +n, Code gleich), Klammern, `con`-Äquivalente, Ausdruck in Zwischenvariable (Achtung: erzeugt ggf. W009/W001 — Relation nur für die Zielregel prüfen), Block verschieben. Dead-Code-Einfügung nach EMI-Idee (nicht erreichte Zweige ändern nichts, Zielregel unverändert). Orakel ist **Relation**, nicht Absolutwert. Ausnahmen begründen und im Bericht nennen. Skriptbar: Sonde kopieren, `sed`, `lintprobe.sh` gegen angepasste EXPECT-Zeilen.

## Mutation des Linters (nur Kopie!)
`git worktree add <scratchpad>/mut HEAD` oder `cp -r` der nötigen Quellen; eigenen Compiler bauen (`make bootstrap` im Worktree; Selbstbau ist ASLR-flaky → mehrere Anläufe, vorher Flakiness von Regress trennen, `singularity` macht fünf). Mutanten: Regel deaktivieren, `<`↔`<=`, `lnt_next` überspringen, falscher Code in `lnt_warn(`, `lineOf(ni)`→`lineOf(c0)`. Je Mutant: Sondensuite fahren → erkannt / überlebt / nicht baubar / Timeout. Überlebt: lesen — äquivalent (Verhalten gleich) oder echte Lücke? Nur Letzteres ist Befund. Nie im Arbeitsbaum des Nutzers, nie ungesicherte Änderungen überschreiben; `make clean` verboten.

## Programm-Mutation
Aus einer sauberen Sonde gezielt Fehler erzeugen (Rückgabe löschen → sema-Fehler „Funktion ohne return“, seit #3415 kein W010 mehr, gemessen 2026-12-17; Variable nicht lesen → W001; zweites `return` → W006). Erwartung ist die Mutation selbst, daher echtes Orakel.

## Fuzzing (nur nach Bedarf)
Strukturorientiert, grammatikgesteuert aus `ebnf.md`; Seed und Parameter im Dateinamen/Kopf speichern. Orakel nur über Metamorphik, Programm-Mutation oder „kein Absturz/Timeout". Immer `ulimit -v` + `timeout` (Disassembler-Absturz #1370 riss eine fremde Konsole mit). Minimieren per Halbieren (Zeilen/Blöcke). Unterscheide: Compilerabsturz, Linterabsturz (rc ≥ 128), falsche, fehlende Diagnose. Zufallsprogramm ohne Orakel ist kein Test.

## Korpus-Gegenprobe (False Positives im Realcode)
`WARN_ALL=1 make lint` bzw. `tools/lint_bestand.sh`; Stichprobe der Treffer an der Quelle lesen und als echt/Fehlalarm klassifizieren. Zählen allein beweist nichts. Gemessen 2026-12-17: `src/lyxc.lyx` 8×W001, 14×W002, 1×W006.

## Bewertung bestehender Tests
Je Testdatei fragen: wäre er **vor** dem Fix rot gewesen? Invariantentest (nur „irgendeine Warnung")? Setzt er eine Lücke voraus? Läuft er (in `tests/liste-parallel.txt`)? Golden-Dateien `tests/regression/lint/*.lyx` haben für W010/W012/W013/W014/W017/W018 **keinen** Test (nachgemessen: Dateien enthalten nur W001/2/3/4/6/7/8/9-Fälle) — prüfen, ob noch aktuell.

## Mutationslauf #3484: Stand und Ueberlebende

Gemessen 2026-12-18 mit `tools/lint_mutation.sh` am `linter.lyx` von df0f6844e
(933 Mutanten, 1 uebersetzt nicht). Zehn Linter-Tests: 669 getoetet, 263
ueberlebt. Mit den Sonden `examples/mut_*.lyx`: 731 getoetet (78,4 %), 201
ueberlebt. LIN, LEN, OFF und NUM sind vollstaendig getoetet. Zeilenangaben
stehen absichtlich nicht da: der Lauf schreibt sie nach `ergebnis.tsv`.

**Aequivalent (begruendet):**

- Vermutlich aequivalent: 124 x `< 0` -> `<= 0` bzw. `>= 0` -> `> 0` an
  Knotenindizes, falls Index 0 nie ein Kind ist. Nach Muster zugeordnet; weder
  einzeln gelesen noch die Voraussetzung gemessen.
- W016 ist abgeschaltet (`LNT_W016_AKTIV`): `lnt_addImport`,
  `lnt_markImportUsed`, `lnt_checkUnusedImports` samt ihren Aufrufen.
- Laengenpruefungen `len > 0` an Namen: ein Name ist nie leer.
- `lnt_treeEq`/`lnt_chainEq`: fehlt ein Teilbaum, liefert auch der Vergleich mit
  dem Waechterknoten "ungleich".
- `lnt_checkChain`: ein dritter Durchlauf und vertauschte Seiten melden dasselbe.
- `lnt_checkConName`: die abweichenden Faelle verlangen ein Zeichen, das zugleich
  Kleinbuchstabe und Grossbuchstabe ist.
- `lnt_lintExpr` (Literale haben keine Kinder), `lnt_lintChildren` c3 (nur
  C-Schleife und Funktion, beide gesondert behandelt), `lnt_lintMatchCase` (ein
  Muster enthaelt keinen pruefbaren Ausdruck), `lnt_lintFunc` self (`self` ist
  als Parametername verboten), Rekursionsstapel (W019 gibt es nicht).
- Grenzen der Schaltertabelle (`lnt_level`, `lnt_SetLevel`, `lnt_Init`): Code 0
  und 64 kommen nicht vor.

**Nicht bewiesen, offen:** Kappen bei Schachtelung und Bereichen
(`lnt_declVar`, `lnt_pushScope`, `lnt_popScope`, `absDepth`), `@`-Direktive im
Zweigvergleich, verschachtelte Musterbindung, Waechter fuer Zuweisungsziele in
`lnt_lintStmt0`, Raender des Kommentar-Scans (W007), `@if`-Beschneidung,
`@allow` ueber genau ein Token (`lnt_SetAllow`) sowie die uebrigen
`||`/`&&`-Waechter auf Knotenart (nur bei zufaellig passendem Namen oder
Operator unterscheidbar).

## Nachmessung #3533 (1.3.7C)

`linter.lyx` hat seit der Messung oben 982 statt 933 Mutanten. Die 201
Ueberlebenden wurden ueber den Zeilentext zugeordnet (200 Treffer) und nur
gegen `linter_sonden_3458_test.sh` gefahren: 2 getoetet, 198 ueberlebt. Die 52
Mutanten neuer Zeilen: erst 30 getoetet (alle Linter-Tests), mit
`mut_w038_rein.lyx` 32; 20 ueberleben.

**Korrektur:** Knoten 0 kann ein Kind sein. Er ist die erste Deklaration der
Datei und haengt unter `@if` oder einer Direktive als `c0` an deren Knoten
(gemessen mit instrumentiertem Parser ueber 513 Dateien: 2 Treffer, beide
`_sc0`). Die `< 0`-Mutanten sind also nur dort aequivalent, wo der Index nie
eine Deklaration oder Direktive bezeichnet. Fuer Ausdrucks- und
Anweisungsindizes ist das eine Folgerung, nicht je Mutante nachgewiesen.


### Einordnung der 20 neuen Ueberlebenden (lnt_mustFree bis lnt_checkFree)

- **Aequivalent, Index ist nie 0** (Anweisung, Teilausdruck oder Fund von
  `lnt_walk`; Knoten 0 ist immer eine Deklaration der obersten Ebene): alle
  `< 0` -> `<= 0` und `>= 0` -> `> 0` (17 Mutanten).
- **Aequivalent:** `ol > 0` -> `ol >= 0` (bei `ol == 0` liefert `lnt_findVar`
  keinen Treffer).
- **Vermutlich aequivalent, nicht gemessen:** `&&` -> `||` am `LNK_BLOCK`-Test
  in `lnt_checkFree` (ein then-Zweig ist immer ein Block).
- **Offen:** `&&` -> `||` am `LNK_IDENT`-Test der Alias-Quelle in
  `lnt_scanAliases` (braeuchte eine lokale Variable mit dem Namen der
  aufgerufenen Funktion).

Die alten 198 sind nicht neu je Stelle eingeordnet. Die Sonden
`mut_erstknoten_*.lyx` haben keine davon getoetet; getoetet haben nur
`mut_namen_rein.lyx` und `mut_litziel.lyx` (je eine).
