# Testverfahren

## Orakel
Erwartung kommt aus (a) Sprachdefinition (`docs/ebnf.md`, `docs/SPEC.md`, `docs/DATATYPES.md`), (b) dokumentierter Regelabsicht (Kopf von `linter.lyx`), (c) gebauter Sonde mit bekannter Wahrheit. **Nie** aus der aktuellen Linterausgabe (sonst Selbstbestätigung). Ist die Absicht unklar → Klärungsfrage, Status INCONCLUSIVE.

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
Strukturorientiert, grammatikgesteuert aus `docs/ebnf.md`; Seed und Parameter im Dateinamen/Kopf speichern. Orakel nur über Metamorphik, Programm-Mutation oder „kein Absturz/Timeout". Immer `ulimit -v` + `timeout` (Disassembler-Absturz #1370 riss eine fremde Konsole mit). Minimieren per Halbieren (Zeilen/Blöcke). Unterscheide: Compilerabsturz, Linterabsturz (rc ≥ 128), falsche, fehlende Diagnose. Zufallsprogramm ohne Orakel ist kein Test.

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

## Nachmessung #3533 (1.3.7C), erster Durchgang

Dieser Zwischenstand ist ueberholt. Es gilt der Abschnitt "Stand #3533" am Ende.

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

## Stand #3533: jeder ueberlebende Mutant (1.3.7C)

Gemessen mit `tools/lint_mutation.sh` an `linter.lyx` von 750d0a974: 992 Mutanten,
1 uebersetzt nicht. Erster Lauf mit 11 Linter-Tests: 766 getoetet, 225 ueberlebt.
Neue Sonden `mut_*.lyx` toeten 30 davon (174, 774 und 840 kamen zuletzt dazu).
Ergebnis: 796 von 991 getoetet, 195 ueberleben. Davon sind 185 aequivalent,
9 nicht beobachtbar (Klasse SPEICHER) und 1 offen (Nr. 90).

Nummern und Zeilen gelten nur fuer diesen Stand von `linter.lyx`.
`tools/lint_mutation.sh -w` schreibt die Mutantenliste neu.

### Klassen

- **K0** (127): Der Mutant aendert `< 0` zu `<= 0` oder `>= 0` zu `> 0`. Der
  Unterschied zeigt sich nur bei Knotenindex 0. Knoten 0 ist der erste, den der
  Parser anlegt: eine Deklaration oder Direktive der obersten Ebene oder die
  Bedingung eines `@if` am Dateianfang. Gemessen an 659 uebersetzbaren Dateien
  (Arten 1, 2, 4, 5, 6, 8, 10, 46, 90, 104, 110). Die `@if`-Bedingung besucht
  der Linter nicht (`_pruneAtIf` ueberschreibt `c0`). An den Stellen dieser Klasse
  steht ein Index fuer Anweisung, Ausdruck, Typ, Parameter, Fall oder Muster.
- **TOK** (4): Token 0 ist nie das Klammer- oder `if`-Token eines Blocks.
- **NAM** (7): Ein Name ist an dieser Stelle nie leer.
- **LNT** (6): Der Code liegt stets in 1..63. `lnt_warn` uebergibt 1..40,
  `lyxc.lyx` ruft `lnt_SetLevel` mit 1..63.
- **DECL** (3): Beim Aufruf gibt es stets eine Variable bzw. einen offenen
  Geltungsbereich.
- **CACHE** (7): Der Merker aendert nur, ob `lnt_exprCls` neu rechnet, nicht das
  Ergebnis.
- **W016** (9): nur Buchfuehrung fuer W016; W016 ist abgeschaltet.
- **SPEICHER** (9): Der Mutant liest oder schreibt hinter ein Feld. Bei der
  heutigen Allokationsfolge wird der Nachbar nie gelesen oder vor dem Lesen neu
  beschrieben. Das ist keine Aequivalenz: eine andere Folge macht ihn sichtbar.
- **E**: einzeln begruendet, siehe unten.
- **GETOETET** (1, #3581): Nr. 90 schreibt bei `ni == clsCap` 16 Byte hinter
  `clsTab`, in die naechste Arena-Allokation (die Variablentabelle). Sonde
  `examples/mut_cls_90.lyx`: der Mutant stuerzt ab (rc 139), der Linter nicht.
  Aufbau: die erste verschachtelte Rechnung (Knoten 9) legt die Kapazitaet
  2*9+1024 = 1042 fest; der Operand Knoten 1042 ist der Grenzfall, und die
  Variablentabelle liegt direkt dahinter. Die Knotennummern folgen der
  Parserreihenfolge: verschiebt sich Knoten 9 oder die Zahl der Knoten davor,
  geht die Sonde ins Leere und muss neu gebaut werden (`--dump-parser`).

### Einzelbegruendungen (E)

- 123: Ein dritter Durchlauf prueft wieder `c0`. Was er melden wuerde, hat der erste Durchlauf schon gemeldet und verlassen.
- 124: Vertauscht nur die Reihenfolge der Seiten. Meldung und Zeile sind gleich.
- 215: `cond` ist nie -1. Andere Knotenarten scheitern an den folgenden Pruefungen auf Operator und Operanden.
- 232: Wie 215.
- 248: Ein fehlender Schluessel ist der Waechterknoten; er passt zu keiner Markenart, also bleibt es bei 0.
- 299: `lnt_litTargetNode` laeuft nur, wenn `lnt_litTarget` 1 lieferte. Dessen Kette enthaelt nur Cast, `+` und `-`.
- 343: `allCaps` kann nur bei grossem ersten Zeichen 1 werden, und dort ist `isValid` schon 1.
- 344: Das Zeichen hinter dem Namen ist weder Grossbuchstabe, Ziffer noch `_`. `allCaps` wirkt ausserdem nie (Mutant 343).
- 462: `lnt_treeEq` wird nur von `lnt_chainEq` mit zwei vorhandenen Knoten gerufen.
- 465: Wie 462.
- 476: Fehlt genau eine Seite, liefert `lnt_treeEq` 0: dasselbe Ergebnis wie ohne den Schleifendurchlauf.
- 541: Bei `ol == 0` findet `lnt_findVar` keinen leeren Namen.
- 558: Der then-Zweig ist immer ein Block (der Parser verlangt `{`).
- 615: Literale haben keine Kinder. `lnt_lintChildren` tut bei ihnen nichts.
- 616: Wie 615.
- 641: `c3` tragen nur C-Schleife, `for` mit `step`, Funktion, Typ und extern. Alle haben einen eigenen Zweig.
- 657: `c1` eines Musters ist nie ein Bindungsmuster (Bereich: Literal; `|`: Literal, Bereich, `_`).
- 834: Der letzte Schritt liest nur das folgende `}`. Es bildet mit `/` oder `*` keinen Kommentar.
- 893: `self` ist als Parametername verboten (Parserfehler). Der Zweig ist unerreichbar.
- 903: Bei `funcCount == 0` setzt der Mutant 0 auf 0.
- 982: Nur `type`-Deklarationen tragen eine Methodenkette in `c1`. Bei allen anderen Arten ist `c1` keine Funktion; `lnt_lintFunc` kehrt sofort zurueck.
- 990: Bei `count == 0` legt der Mutant 1 Byte an und durchlaeuft die Schleife nicht.

### Tabelle

| Nr | Op | Zeile | Funktion | Aenderung | Klasse |
|---|---|---|---|---|---|
| 19 | ROR | 497 | `lnt_level` | < -> <= (1) | LNT |
| 20 | ROR | 497 | `lnt_level` | >= -> > (1) | LNT |
| 21 | COR | 497 | `lnt_level` | && -> \|\| (1) | LNT |
| 69 | ROR | 563 | `lnt_growVars` | < -> <= (1) | SPEICHER |
| 71 | ROR | 588 | `lnt_declVar` | > -> >= (1) | DECL |
| 77 | ROR | 639 | `lnt_setLastCls` | > -> >= (1) | DECL |
| 79 | ROR | 647 | `lnt_setLastUns` | > -> >= (1) | DECL |
| 81 | ROR | 657 | `lnt_typeCls` | < -> <= (1) | K0 |
| 83 | ROR | 683 | `lnt_exprCls` | != -> == (1) | CACHE |
| 84 | ROR | 683 | `lnt_exprCls` | != -> == (2) | CACHE |
| 85 | ROR | 683 | `lnt_exprCls` | < -> <= (1) | CACHE |
| 86 | ROR | 683 | `lnt_exprCls` | >= -> > (1) | CACHE |
| 87 | COR | 683 | `lnt_exprCls` | && -> \|\| (1) | CACHE |
| 88 | COR | 683 | `lnt_exprCls` | \|\| -> && (1) | CACHE |
| 89 | COR | 683 | `lnt_exprCls` | \|\| -> && (2) | CACHE |
| 90 | ROR | 684 | `lnt_exprCls` | >= -> > (1) | OFFEN |
| 91 | ROR | 688 | `lnt_exprCls` | < -> <= (1) | SPEICHER |
| 93 | ROR | 701 | `lnt_exprClsRoh` | < -> <= (1) | K0 |
| 112 | ROR | 751 | `lnt_isLitInt` | < -> <= (1) | K0 |
| 118 | ROR | 756 | `lnt_isLitInt` | >= -> > (1) | K0 |
| 123 | ROR | 774 | `lnt_checkChain` | < -> <= (1) | E |
| 124 | ROR | 776 | `lnt_checkChain` | == -> != (1) | E |
| 126 | ROR | 778 | `lnt_checkChain` | >= -> > (1) | K0 |
| 130 | ROR | 781 | `lnt_checkChain` | >= -> > (1) | K0 |
| 156 | ROR | 825 | `lnt_pure` | < -> <= (1) | K0 |
| 176 | ROR | 846 | `lnt_constEval` | < -> <= (1) | K0 |
| 210 | ROR | 885 | `lnt_checkConstCond` | < -> <= (1) | K0 |
| 214 | ROR | 900 | `lnt_absGuard` | < -> <= (1) | K0 |
| 215 | COR | 900 | `lnt_absGuard` | \|\| -> && (1) | E |
| 231 | ROR | 912 | `lnt_absGuardElse` | < -> <= (1) | K0 |
| 232 | COR | 912 | `lnt_absGuardElse` | \|\| -> && (1) | E |
| 246 | ROR | 942 | `lnt_sameCaseKey` | < -> <= (1) | K0 |
| 247 | ROR | 942 | `lnt_sameCaseKey` | < -> <= (2) | K0 |
| 248 | COR | 942 | `lnt_sameCaseKey` | \|\| -> && (1) | E |
| 263 | ROR | 962 | `lnt_checkDupCase` | >= -> > (1) | K0 |
| 276 | ROR | 982 | `lnt_checkBinop` | >= -> > (1) | K0 |
| 277 | ROR | 982 | `lnt_checkBinop` | >= -> > (2) | K0 |
| 282 | ROR | 1000 | `lnt_litTarget` | >= -> > (1) | K0 |
| 294 | ROR | 1016 | `lnt_litTargetNode` | >= -> > (1) | K0 |
| 299 | COR | 1019 | `lnt_litTargetNode` | && -> \|\| (1) | E |
| 303 | ROR | 1052 | `lnt_stmtEndet` | < -> <= (1) | K0 |
| 314 | ROR | 1065 | `lnt_stmtEndet` | >= -> > (1) | K0 |
| 318 | ROR | 1073 | `lnt_stmtEndet` | < -> <= (1) | TOK |
| 320 | ROR | 1076 | `lnt_stmtEndet` | >= -> > (1) | K0 |
| 322 | ROR | 1089 | `lnt_pushScope` | < -> <= (1) | SPEICHER |
| 333 | ROR | 1150 | `lnt_blockReturns` | < -> <= (1) | K0 |
| 336 | ROR | 1164 | `lnt_checkVarName` | > -> >= (1) | NAM |
| 341 | ROR | 1175 | `lnt_checkConName` | > -> >= (1) | NAM |
| 343 | ROR | 1179 | `lnt_checkConName` | == -> != (1) | E |
| 344 | ROR | 1182 | `lnt_checkConName` | < -> <= (1) | E |
| 349 | ROR | 1216 | `lnt_typeIsUns` | < -> <= (1) | K0 |
| 351 | ROR | 1230 | `lnt_isUns` | < -> <= (1) | K0 |
| 355 | ROR | 1242 | `lnt_isZeroLit` | < -> <= (1) | K0 |
| 364 | ROR | 1286 | `lnt_isName` | < -> <= (1) | K0 |
| 366 | ROR | 1294 | `lnt_walkChain` | >= -> > (1) | K0 |
| 367 | ROR | 1296 | `lnt_walkChain` | >= -> > (1) | K0 |
| 368 | ROR | 1303 | `lnt_walk` | < -> <= (1) | K0 |
| 402 | ROR | 1320 | `lnt_walk` | >= -> > (1) | K0 |
| 423 | ROR | 1328 | `lnt_walk` | >= -> > (1) | K0 |
| 424 | ROR | 1330 | `lnt_walk` | >= -> > (1) | K0 |
| 425 | ROR | 1332 | `lnt_walk` | >= -> > (1) | K0 |
| 428 | ROR | 1348 | `lnt_checkDeadStore` | < -> <= (1) | K0 |
| 435 | ROR | 1362 | `lnt_checkDeadStore` | < -> <= (1) | K0 |
| 437 | ROR | 1363 | `lnt_checkDeadStore` | > -> >= (1) | NAM |
| 440 | ROR | 1366 | `lnt_checkDeadStore` | >= -> > (1) | K0 |
| 441 | ROR | 1367 | `lnt_checkDeadStore` | >= -> > (1) | K0 |
| 442 | ROR | 1368 | `lnt_checkDeadStore` | >= -> > (1) | K0 |
| 448 | ROR | 1392 | `lnt_checkDiscarded` | < -> <= (1) | K0 |
| 457 | ROR | 1404 | `lnt_isEndless` | < -> <= (1) | K0 |
| 460 | ROR | 1413 | `lnt_treeEq` | < -> <= (1) | K0 |
| 461 | ROR | 1413 | `lnt_treeEq` | < -> <= (2) | K0 |
| 462 | COR | 1413 | `lnt_treeEq` | && -> \|\| (1) | E |
| 463 | ROR | 1414 | `lnt_treeEq` | < -> <= (1) | K0 |
| 464 | ROR | 1414 | `lnt_treeEq` | < -> <= (2) | K0 |
| 465 | COR | 1414 | `lnt_treeEq` | \|\| -> && (1) | E |
| 474 | ROR | 1432 | `lnt_chainEq` | >= -> > (1) | K0 |
| 475 | ROR | 1432 | `lnt_chainEq` | >= -> > (2) | K0 |
| 476 | COR | 1432 | `lnt_chainEq` | && -> \|\| (1) | E |
| 478 | ROR | 1437 | `lnt_chainEq` | < -> <= (1) | K0 |
| 479 | ROR | 1437 | `lnt_chainEq` | < -> <= (2) | K0 |
| 486 | ROR | 1458 | `lnt_freeTarget` | < -> <= (1) | K0 |
| 490 | ROR | 1460 | `lnt_freeTarget` | < -> <= (1) | K0 |
| 494 | ROR | 1463 | `lnt_freeTarget` | >= -> > (1) | K0 |
| 497 | ROR | 1464 | `lnt_freeTarget` | < -> <= (1) | K0 |
| 500 | ROR | 1474 | `lnt_mustFree` | < -> <= (1) | K0 |
| 504 | ROR | 1482 | `lnt_mustFree` | >= -> > (1) | K0 |
| 507 | ROR | 1489 | `lnt_mustFree` | >= -> > (1) | K0 |
| 509 | ROR | 1496 | `lnt_scanFreed` | >= -> > (1) | K0 |
| 510 | ROR | 1498 | `lnt_scanFreed` | >= -> > (1) | K0 |
| 512 | ROR | 1500 | `lnt_scanFreed` | >= -> > (1) | K0 |
| 516 | ROR | 1505 | `lnt_scanFreed` | >= -> > (1) | K0 |
| 525 | ROR | 1521 | `lnt_scanAliases` | >= -> > (1) | K0 |
| 530 | ROR | 1530 | `lnt_scanAliases` | >= -> > (1) | K0 |
| 533 | ROR | 1534 | `lnt_scanAliases` | >= -> > (1) | K0 |
| 536 | ROR | 1535 | `lnt_scanAliases` | >= -> > (1) | K0 |
| 541 | ROR | 1540 | `lnt_scanAliases` | > -> >= (1) | E |
| 546 | ROR | 1543 | `lnt_scanAliases` | >= -> > (1) | K0 |
| 548 | ROR | 1544 | `lnt_scanAliases` | >= -> > (1) | K0 |
| 549 | ROR | 1544 | `lnt_scanAliases` | >= -> > (2) | K0 |
| 552 | ROR | 1556 | `lnt_checkFree` | >= -> > (1) | K0 |
| 557 | ROR | 1564 | `lnt_checkFree` | >= -> > (1) | K0 |
| 558 | COR | 1564 | `lnt_checkFree` | && -> \|\| (1) | E |
| 559 | ROR | 1565 | `lnt_checkFree` | >= -> > (1) | K0 |
| 560 | ROR | 1567 | `lnt_checkFree` | >= -> > (1) | K0 |
| 562 | ROR | 1570 | `lnt_checkFree` | < -> <= (1) | K0 |
| 565 | ROR | 1583 | `lnt_lintExpr` | < -> <= (1) | K0 |
| 581 | SDL | 1621 | `lnt_lintExpr` | Aufruf entfaellt | W016 |
| 584 | ROR | 1638 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 588 | ROR | 1648 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 591 | ROR | 1657 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 595 | ROR | 1670 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 603 | ROR | 1687 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 606 | ROR | 1697 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 615 | COR | 1718 | `lnt_lintExpr` | \|\| -> && (1) | E |
| 616 | COR | 1718 | `lnt_lintExpr` | \|\| -> && (2) | E |
| 620 | ROR | 1727 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 624 | ROR | 1739 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 633 | ROR | 1758 | `lnt_lintExpr` | >= -> > (1) | K0 |
| 641 | SDL | 1776 | `lnt_lintChildren` | Aufruf entfaellt | E |
| 642 | ROR | 1781 | `lnt_lintChain` | >= -> > (1) | K0 |
| 650 | ROR | 1801 | `lnt_declPatternBinds` | >= -> > (1) | K0 |
| 652 | ROR | 1802 | `lnt_declPatternBinds` | > -> >= (1) | NAM |
| 657 | SDL | 1807 | `lnt_declPatternBinds` | Aufruf entfaellt | E |
| 658 | ROR | 1819 | `lnt_lintStmt` | < -> <= (1) | K0 |
| 676 | ROR | 1836 | `lnt_lintStmt0` | < -> <= (1) | K0 |
| 684 | ROR | 1852 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 686 | ROR | 1855 | `lnt_lintStmt0` | < -> <= (1) | K0 |
| 695 | ROR | 1876 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 699 | ROR | 1879 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 704 | ROR | 1889 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 708 | ROR | 1897 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 717 | ROR | 1913 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 727 | ROR | 1933 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 731 | ROR | 1942 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 733 | ROR | 1948 | `lnt_lintStmt0` | < -> <= (1) | K0 |
| 737 | ROR | 1957 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 741 | ROR | 1963 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 772 | ROR | 2030 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 783 | ROR | 2051 | `lnt_lintStmt0` | > -> >= (1) | NAM |
| 787 | ROR | 2056 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 789 | ROR | 2059 | `lnt_lintStmt0` | > -> >= (1) | NAM |
| 797 | ROR | 2076 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 799 | ROR | 2079 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 800 | ROR | 2081 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 801 | ROR | 2082 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 806 | ROR | 2091 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 807 | ROR | 2094 | `lnt_lintStmt0` | >= -> > (1) | K0 |
| 808 | ROR | 2094 | `lnt_lintStmt0` | >= -> > (2) | K0 |
| 809 | ROR | 2094 | `lnt_lintStmt0` | >= -> > (3) | K0 |
| 832 | ROR | 2146 | `lnt_blockWrittenEmpty` | < -> <= (1) | TOK |
| 834 | ROR | 2152 | `lnt_blockWrittenEmpty` | < -> <= (1) | E |
| 846 | ROR | 2174 | `lnt_isPrunedAtIf` | < -> <= (1) | TOK |
| 849 | ROR | 2185 | `lnt_lintPrunedBranches` | < -> <= (1) | K0 |
| 850 | ROR | 2185 | `lnt_lintPrunedBranches` | >= -> > (1) | K0 |
| 854 | ROR | 2187 | `lnt_lintPrunedBranches` | < -> <= (1) | K0 |
| 855 | ROR | 2187 | `lnt_lintPrunedBranches` | >= -> > (1) | K0 |
| 858 | ROR | 2191 | `lnt_lintBlock` | < -> <= (1) | K0 |
| 860 | ROR | 2195 | `lnt_lintBlock` | < -> <= (1) | K0 |
| 865 | ROR | 2213 | `lnt_lintBlock` | >= -> > (1) | K0 |
| 868 | ROR | 2219 | `lnt_lintBlock` | < -> <= (1) | K0 |
| 876 | ROR | 2235 | `lnt_lintBlock` | >= -> > (1) | K0 |
| 880 | ROR | 2261 | `lnt_lintMembers` | >= -> > (1) | K0 |
| 885 | ROR | 2280 | `lnt_lintFunc` | > -> >= (1) | NAM |
| 890 | ROR | 2308 | `lnt_lintFunc` | >= -> > (1) | K0 |
| 893 | SDL | 2325 | `lnt_lintFunc` | Aufruf entfaellt | E |
| 894 | ROR | 2333 | `lnt_lintFunc` | >= -> > (1) | K0 |
| 900 | ROR | 2341 | `lnt_lintFunc` | < -> <= (1) | SPEICHER |
| 901 | ROR | 2347 | `lnt_lintFunc` | >= -> > (1) | K0 |
| 903 | ROR | 2353 | `lnt_lintFunc` | < -> <= (1) | E |
| 904 | ROR | 2355 | `lnt_lintFunc` | >= -> > (1) | K0 |
| 905 | ROR | 2355 | `lnt_lintFunc` | >= -> > (2) | K0 |
| 912 | ROR | 2372 | `lnt_lintFunc` | >= -> > (1) | K0 |
| 919 | ROR | 2402 | `lnt_blockEndLine` | < -> <= (1) | TOK |
| 925 | ROR | 2423 | `lnt_calcComplexity` | < -> <= (1) | K0 |
| 948 | ROR | 2461 | `lnt_calcComplexity` | >= -> > (1) | K0 |
| 949 | ROR | 2472 | `lnt_addImport` | >= -> > (1) | SPEICHER |
| 950 | ROR | 2476 | `lnt_addImport` | < -> <= (1) | SPEICHER |
| 951 | ROR | 2480 | `lnt_addImport` | != -> == (1) | W016 |
| 952 | ROR | 2493 | `lnt_markImportUsed` | < -> <= (1) | SPEICHER |
| 953 | ROR | 2497 | `lnt_markImportUsed` | == -> != (1) | W016 |
| 954 | COR | 2497 | `lnt_markImportUsed` | && -> \|\| (1) | W016 |
| 955 | ROR | 2507 | `lnt_checkUnusedImports` | < -> <= (1) | W016 |
| 956 | ROR | 2521 | `lnt_checkUnusedImports` | == -> != (1) | W016 |
| 960 | SDL | 2537 | `Lint` | Aufruf entfaellt | W016 |
| 962 | ROR | 2549 | `lnt_lintTop` | == -> != (1) | W016 |
| 963 | SDL | 2550 | `lnt_lintTop` | Aufruf entfaellt | W016 |
| 970 | ROR | 2560 | `lnt_lintTop` | >= -> > (1) | K0 |
| 973 | ROR | 2562 | `lnt_lintTop` | >= -> > (1) | K0 |
| 982 | ROR | 2584 | `lnt_lintTop` | == -> != (2) | E |
| 985 | ROR | 2629 | `lnt_Init` | < -> <= (1) | SPEICHER |
| 986 | ROR | 2641 | `lnt_SetLevel` | < -> <= (1) | LNT |
| 987 | ROR | 2641 | `lnt_SetLevel` | >= -> > (1) | LNT |
| 988 | COR | 2641 | `lnt_SetLevel` | && -> \|\| (1) | LNT |
| 990 | ROR | 2653 | `lnt_SetAllow` | <= -> < (1) | E |
| 991 | ROR | 2656 | `lnt_SetAllow` | < -> <= (1) | SPEICHER |
