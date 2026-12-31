# Arbeitsregeln für aurum (lyxc)

Destillat aus den Postmortems. Jede Regel hat schon einmal Zeit oder
Korrektheit gekostet. Ausführliche Belege im Bug-Store — hier nur der Auslöser.

## Bevor du debuggst

- `bug_recall` zuerst (`projekt=aurum`, dann projektübergreifend); nach jedem
  verstandenen Fix `bug_record` mit der Ursache, nicht dem Symptom.
- **Herkunft des Artefakts vor dem Code prüfen.** „Regression" mit Disassembly
  wie der alte Bug = alte Binary, bis das Gegenteil belegt ist.
- **`make bootstrap`, nie `make clean`.** `make clean` löscht `./lyxc`; danach
  fängt `bootstrap` wieder beim Seed an. Ein nacktes `make` baut seit #3101 den
  Compiler aus dem Seed (`build`). Der Seed-Build scheitert ASLR-bedingt
  sporadisch (`singularity` macht deshalb fünf Anläufe).
- **Patch bricht den Selbstbau:** erst eine beiseitegelegte Compiler-Kopie
  dagegenhalten (Flakiness vs. Regress trennen), dann halbieren
  (Aufrufstelle aus → Rumpf tot → Rumpf in Hälften). Kein `git stash`: die
  Stash-Liste gilt für alle Worktrees gemeinsam. Alten Stand per
  `git show <rev>:<datei>` ins Scratchpad holen.
- **Ältere Meldung erst nachmessen, Prämisse eingeschlossen.** Von fünf Issues
  einer Runde war genau eines ein offener Defekt in der beschriebenen Form:
  #1815 war kernelseitig behoben, #1748 nicht mehr reproduzierbar, #1823 nannte
  einen Namen, den es gibt (`process.exec`), #1820 zwölf „fehlende" Funktionen,
  von denen acht nur anders heißen. Stimmt die Prämisse nicht, im Issue
  richtigstellen — wer später sucht, liest den Titel.
- **Fremdmeldung an der ORIGINALQUELLE prüfen**, mit zurückgedrehter Umgehung.
  Eine nachgebaute Minimalfassung mit denselben Zutaten übersetzte fehlerfrei;
  erst `vegagrid/metrics.lyx` selbst, von rohen Blöcken zurück auf `TIntArray`,
  war aussagekräftig (#1748). Fremdes Projekt nur lesen, Kopie ins Scratchpad.
- **Neuer Code beim ERSTEN Lauf unter `ulimit -v`.** Ohne Deckel trifft ein
  Fehler nicht nur den eigenen Prozess: der OOM-Killer sucht sich den größten
  Verbraucher im System. Der Disassembler aus #1370 lief in eine endlose
  Rekursion und hat dabei eine fremde Konsole mitgerissen.

## Die häufigsten Ursachen

**Stiller Default** — ein Catch-all, der etwas Plausibles tut statt zu melden,
macht aus jeder Lücke stille Fehlfunktion. Belegt: 16 verworfene Opcodes samt
Sicherheits-Asserts (`emit_lyxos`), `|~` → 0, `for i in range` → kein Code,
unbekanntes Feld → Offset 0, `zstd` → Müll ohne Fehlerflag.
→ Default-Zweige scheitern laut. Wer einen entschärft, belegt vorher, dass
nichts Legitimes durchfällt, und kommentiert den gewollten Durchfall.

**Die richtige Ebene fehlt im Entwurf** — trifft ein Konstrukt *konsequent* das
Falsche, lautet die Frage nicht „wo wird falsch gerechnet", sondern „wo müsste
das Richtige entstehen — gibt es die Stelle?". Belegt: `defer` (#1006,
Vorabpass ohne Blockbegriff), `&&`/`||` (#1023, nie eine bedingte Auswertung
erzeugt), `ir_lower` (kannte nur das eigene Modul), `_exprTypeNode` (#1787 —
der Typ war nur für einen Bezeichner bestimmbar, `h.b.W()` gab still 0).

**Die zweite Stelle wurde nicht nachgezogen** — geht ein Konstrukt auf einem
Pfad und auf einem anderen nicht, ist die richtige Umsetzung meist schon da,
wenige Zeilen entfernt. Belegt: `cg_foldConst` rechnet `~` korrekt,
`cg_evalConExpr` kannte es nicht (#1799); die f64-Sperre aus #1499 steht in
`cg_foldConst`, im unären Zweig daneben fehlte sie (#1803, aus `-1.5` wurde
`-3.0`); die Parameter-Suche steht für den Lesezugriff da, `_findLocalSlot`
hatte sie nicht (#1806).
→ Erst nach der **funktionierenden** Umsetzung im selben Modul greppen, statt
die kaputte Stelle von vorn zu durchdenken. Wer eine zweite Stelle anlegt,
verweist im Kommentar auf die erste („dieselbe Rechnung wie X — die beiden
müssen übereinstimmen"), wie es `cg_parseFloat`/`_parseFloatBits` vormachen.

**Eine Aufzählung ist unvollständig** — die Schwester der vorigen Ursache: nicht
eine zweite Stelle fehlt, sondern *ein Fall* in einer Liste. Die Auflösung zählt
auf, woher ein Name kommen kann, und vergisst eine Herkunft. Dreimal belegt,
jedes Mal mit derselben Speicherart-Frage: `_localTypeNode` kannte Feld und
Aufrufergebnis nicht (#1787), `_findLocalSlot` keine Parameter (#1806),
`_localTypeNode` keine Modulvariablen (#1812).
→ Im Bericht klingt es immer gleich: **„X geht, Y nicht — bei identischem
Objekt."** Dann nicht nach einem Rechenfehler suchen, sondern fragen, welche
*Herkunft* Y hat, die X nicht hat. `_localTypeNode` und `_findLocalSlot` sind
zwei getrennte Aufzählungen derselben Sache; eine neue Speicherart muss in
**beide**.

**Eine Präfixprüfung vergibt Rechte zu weit** — sie trifft auch jeden Namen,
den es noch gar nicht gibt, und die Wirkung fällt erst am Gerät auf. Dreimal
belegt: `audio` (5 Zeichen) hätte jedem künftigen `audio.*` still das
Mikrofonbit gegeben (#1826); `process` (7 Zeichen) traf alle fünf Namen, sodass
`@capabilities([process.exit])` `LBF_CAP_PROC_SPAWN` und damit `PLEDGE_EXEC`
setzte — „darf sich beenden" wurde zu „darf Programme starten" (#1823). Dazu
zwei tote Zweige `net.`/`proc.` ohne jeden deklarierbaren Namen.
→ In Rechtezuordnungen exakte Namen. Zum Prüfen jeden deklarierbaren Namen
EINZELN übersetzen und das Bit am Erzeugnis lesen, statt der Tabelle zu glauben.

## Tests

- **Den Weg prüfen, nicht das Ergebnis**, wenn der Defekt in der Ausführung
  liegt: Auswertungen zählen, Reihenfolgen vergleichen, Zweige über einen
  Seiteneffekt identifizieren. Prüffrage: *wäre der Test vor dem Fix rot?*
  Dreimal in Folge wäre ein Ergebnistest grün gewesen (`case _`, `&&`, `defer`).
- **Ein Test, der nur eine INVARIANTE prüft, ist blind für das falsche Ergebnis
  darin.** „Wert liegt in [-1,1]", „Opcode steht in der Liste", „Datei
  entsteht", „Rückgabewert plausibel" — jede dieser vier Prüfungen hat einen
  echten Defekt jahrelang verdeckt: `SinF64(1e16)` lieferte `sin(2)` und lag
  brav im Wertebereich (#1829); `WriteString` schrieb einen Beispieltext und
  meldete dessen Länge (#1827). Den WERT messen, die WIRKUNG, nicht das
  Vorhandensein.
- **Beide Seiten messen.** Ein Test, der belegt, dass die richtigen Namen ein
  Recht setzen, wäre auch von einer viel zu weiten Zuordnung erfüllt; er muss
  zusätzlich zeigen, dass die anderen es NICHT setzen (#1823).
- **„Opcode behandelt" ist keine Aussage über „richtig behandelt".** Eine Liste,
  die Vorhandensein prüft, meldet den *fehlenden* Opcode laut und übersieht den
  falschen Rumpf: `xt_opBehandelt` führte `IRO_DIV`, der Rumpf war `MOVI T0, 0`
  — jede Division lieferte still 0 (#1789). Nur Ausführung deckt das auf. Wo
  ein Ziel nicht läuft (lyxos braucht den Kernel), auf einem gegenmessen, das
  denselben IR-Weg geht: riscv und arm64 unter qemu. Dreimal war ein gemeldeter
  „lyxos-Bug" in Wahrheit der gemeinsame IR-Weg (#1786, #1787, #1798).
- **Ein Test darf nicht voraussetzen, dass eine Lücke offen bleibt.** Wer eine
  Ablehnungsmeldung als Nachweis nimmt, macht den Test rot, sobald die Lücke
  zugeht — in einer Sitzung viermal passiert. Vor dem Schließen einer Lücke in
  `tests/` nach ihrer Issue-Nummer und nach „meldet", „weist ab", „laut"
  suchen. Tragfähiger ist der Nachweis am **Erzeugnis** (`e_machine == 94`)
  oder an der **Wirkung** (Zusicherung löst aus, rc 132).
- **Ein Test, der nicht läuft, ist schlimmer als keiner.** Shell-Tests in
  `tests/liste-parallel.txt` oder `tests/liste-seriell.txt` eintragen,
  `.lyx`-Suiten in `tests/suite-*.txt`; `tests/test_coverage_test.sh` wacht —
  seit #1112 rekursiv, denn davor sah er nur `tests/*.sh` und übersah damit
  621 Dateien in Unterverzeichnissen. Ein *Runner*, der an keinem Ziel hängt,
  ist derselbe Verfall; die Prüfung erkennt ein Verzeichnis nur dann als
  abgedeckt, wenn sein Runner im Makefile aufgerufen wird.
- **Roter Test bleibt im Lauf.** Wer ihn aus dem Ziel nimmt, macht ihn
  unsichtbar. `tests/known-red.txt` führt ihn mit Issue weiter mit. Wird er
  wieder grün, wird `test-known-red` (`.sh`) bzw. `test-lyx-integration`
  (`tests/lyx/`) rot, damit der Eintrag verschwindet; Ausnahme `!flaky`.
  `make test` fährt die `.sh`-Einträge nicht mit.
- **Erwartete Ausgaben ohne Versionsbanner.** Snapshot-Erwartungen, die die
  Copyright-Zeile enthielten, verrotteten bei jedem Bump (`0.9.1A`).
- **Kein Test darf an einem fremden offenen Defekt hängen** — sonst ist unklar,
  was er misst. Rest als eigenes Issue.
- **Repro wörtlich übernehmen**, nicht in die eigene Schreibweise übersetzen.
- Erfolgskonvention im Bestand uneinheitlich (0, 42, „ALL PASS" + Exit 1) —
  `tests/run_lyx_suite.sh` urteilt nach der Ausgabe, rc ≥ 128 immer rot. Jeder
  Eintrag in dessen `KNOWN_RED` braucht ein Issue.

## Nachweis vor dem PR

- **Fixpunkt gen2 == gen3** (SHA-256), alle Testziele der CI
  (`.github/workflows/ci.yml`) grün, nicht nur `make test` und `make test-lyx`:
  eine neue sema-Regel fiel erst in `test-lyx-integration` auf (PR #2091). Bei
  Codegen-Änderungen zusätzlich der Beispiel-Sweep.
- **Version vor dem Nachweislauf bumpen, nie danach** — sie steckt im Binary,
  ein späterer Bump heißt: alles noch einmal. Reihenfolge je PR:
  1. `develop` holen.
  2. Version setzen (`tools/next_version.sh`), bauen, Seed, `.sha256`,
     `make sbom`, `.lyu`, CHANGELOG samt `changelog.gz`.
  3. Einen lokalen Volllauf fahren.
  4. Erst bei Grün pushen.
  5. Erst nach grüner PR-CI mergen, mit Merge-Commit statt Squash; der Branch
     muss `develop` enthalten. Sonst fährt die CI auf `develop` noch einmal voll
     (`tools/ci_baum_geprueft.sh`).
  Bump und Seed (Schritt 2) nur, wenn sich das Erzeugnis ändert; reine Doku-
  oder CI-PRs brauchen beides nicht.
  Hat sich `develop` bewegt, ist ohnehin ein neuer Lauf fällig. Ist die Nummer
  dort schon vergeben, neu bumpen.
- **lyxc auf LyxOS: `bash tools/lyxos_lyxc_version.sh`** in jedem Nachweislauf,
  bei Codegen-, Backend- und Versionsänderungen immer. Es baut `lyxc` für
  `--target=lyxos`, legt es in eine KOPIE des LyxOS-Abbilds (Nachbarprojekt
  `lyx-os`), bootet unter QEMU/KVM und liest `lyxc --version` per OCR aus dem
  Terminal; PASS heißt „der Gast nennt `lyxc <VERSION>`“. Exit 77 = Voraussetzung
  fehlt und ist KEIN Nachweis. Ziel von `make test` ist es nicht (braucht das
  Abbild und KVM). Stand 2026-12-17: PASS (1.3.6B und 1.3.6C; #3239 ist behoben).
  Tesseract liest `lyxc` im Terminal gelegentlich als `lyxe`; das Werkzeug prüft
  deshalb zusätzlich die serielle Konsole (Zeile `lyxc <VERSION>` im Klartext)
  und hält das Bild mit `KEEP=1` fest — bei Rot zuerst `scr.png` ansehen.
  Zwei Fallen aus dem Aufbau: das Abbild bringt sein eigenes
  `/bin/lyxc.lbf` mit (eine Kopie nach `::/` lief nie, die ersten Messungen
  haben das alte Programm gemessen); darum prüft das Werkzeug am Kernelprotokoll,
  dass die eigene Datei geladen wurde, und fährt ein Nullprogramm als Gegenprobe.
- **Den Lauf abkoppeln, nicht als Hintergrundaufgabe starten:**
  `setsid nohup bash -c 'ulimit -c 0; make test; echo "RC=$?"' > lauf.log 2>&1 &`,
  am Werkzeug bleibt nur ein Beobachter. Zweimal wurde ein `make test` ohne
  jede Ausgabe getötet — je rund 40 Minuten verloren. Filter eng fassen
  (`[1-9][0-9]* FAIL`), sonst meldet jede „0 FAIL"-Zeile.
- **Während eines Laufs NICHT bauen.** `make bootstrap` tauscht `./lyxc` mitten
  in der Messung aus; genau so ist einmal ein ganzer Nachweis wertlos geworden.
- **`make test` fährt seit 1.2.56C parallel** (`tests/run_parallel.sh`, zwei
  eingecheckte Listen) und **bricht nicht mehr beim ersten roten Test ab** — die
  vollständige FAIL-Liste steht am Ende, je Test ein Protokoll unter
  `build/test-logs/`. Stellschrauben: `TEST_JOBS`, `TEST_FILTER`,
  `TEST_FAILFAST=1` für das alte Verhalten. Für den Arbeitszyklus
  `make test-schnell FILTER=<bereich>`; der **Nachweis vor dem PR bleibt der
  vollständige Lauf**. Wer einen Test hinzufügt, trägt ihn in
  `tests/liste-parallel.txt` ein — oder, mit Grund, in `tests/liste-seriell.txt`
  (Zeiturteil, Selbstbau, fester Port). `tests/test_coverage_test.sh` wacht.
- **Die Rangliste steht in `build/test-logs/ergebnis.tsv`** (ms, rc, Skript,
  Protokoll), nicht im Bauchgefühl. Jeder Lauf überschreibt sie, auch
  `test-schnell`: sichern oder `TEST_LOGDIR` setzen. `tools/testzeit.sh` über
  `TESTRUNNER="bash tools/testzeit.sh"` wirkt nur auf Ziele, die `$(TESTRUNNER)`
  aufrufen, nicht auf `make test`. Eine `sleep`- oder `timeout`-Summe aus `grep`
  ist eine **Obergrenze über alle Zweige**, keine Laufzeit: `tls12_interop`
  trägt 89 s `sleep` im Text und braucht 2,1 s.
- **Codegen-Änderung oder Versionsbump heißt Seed neu verankern** — drei
  Handgriffe, sonst wird `singularity` bzw. `tests/sbom_test.sh` rot:
  Fixpunkt nach `src/lyxc_bootstrap` kopieren,
  `sha256sum src/lyxc_bootstrap > src/lyxc_bootstrap.sha256` (#2955),
  `make sbom`. Danach muss `make singularity` SINGULAR melden
  (`docs/BOOTSTRAP.md`). Der Seed liegt nicht im Git (#3618): **vor dem Push**
  als Release-Asset hochladen (Befehl in `docs/BOOTSTRAP.md`). Der Seed stand bis 1.0.12A auf 1.0.7B und belegte
  nichts mehr (#1167).

## Versionsschema

`MAJOR.MINOR.TAG` + Suffix. **TAG** zählt die Build-*Tage*, nicht die
Kalendertage: der erste Build an einem neuen Tag erhöht ihn und setzt den
Suffix auf `A`. Der **Suffix** zählt die Kompilate innerhalb des Tages —
`A`…`Z`, dann `BA`…`BZ`, dann `CA`…; `AA` gibt es nicht.

- `tools/next_version.sh` rechnet und setzt (aus `VERSION`/`VERSION_DATE`).
- **Reihenfolge: erst bumpen, dann verankern.** Die Version steckt im Binary,
  ein Bump erzeugt also einen neuen Fixpunkt — umgekehrt ist `singularity`
  sofort wieder rot.
- Die lebenden Versionsstellen setzt `tools/next_version.sh` (Kopfkommentar
  nennt sie), `tests/version_consistency_test.sh` hält sie zusammen. Nicht von
  Hand pflegen. **Historische Angaben bleiben stehen** — „bis 1.0.11D war das
  so" nennt einen Zeitpunkt.
- **Verbleibende Fehlschläge gegen den Vorgängerstand belegen**, statt sie als
  vorbestehend abzutun.
- Bei **Semantikänderungen** zusätzlich der Gegenbeleg, dass sich der Bestand
  nicht auf das alte Verhalten stützte.

## Sprach- und Repo-Fallen

- **Nie `&`/`|` in Vergleichsketten** — `a >= 265 & a <= 284` parst C-artig als
  `a >= (265 & a) <= 284`.
- **`0 - n` ist keine Betragsfunktion.** Für den kleinstmöglichen int64 liefert
  sie denselben Wert; `if (n < 0) { … 0 - n … }` rekursiert dort endlos. Genau
  dieses Bitmuster emittiert der Codegen als f64-Vorzeichenmaske, es steht also
  in fast jedem Erzeugnis — der Disassembler aus #1370 ist daran in eine
  unbegrenzte Speicherbelegung gelaufen. 64-Bit-Werte ohnehin hexadezimal
  ausgeben: es sind fast immer Adressen oder Bitmuster.
- **String-Literale sind keine Schreibpuffer** (Speicherkorruption); `alloc()`.
- **Zwei Allokatoren:** `std/alloc.lyx` (Pool für kleine Stücke, eigenes `mmap`
  über 4096 Byte, `free` gibt zurück) vs. `src/std/alloc.lyx` (Arena, `free`
  korrekt No-op, vom Compiler benutzt). „Den" Allokator gibt es nicht.
- **stdlib liegt als Quelle und als Vorkompilat vor** (`std/**` +
  `lyx-compiler/usr/include/lyx/units/`, seit #2447 nur `.lyu`). Resolver
  bevorzugt `.lyx` vor `.lyu` → Divergenz ist ein Korrektheitsproblem. Neue oder
  geänderte Unit → `.lyu` neu erzeugen und mit einchecken. `make` urteilt nach
  Zeitstempel und überspringt eine jüngere, aber veraltete `.lyu`: betroffene
  Dateien vorher löschen, dann `make units-baeume`.
  `tests/paket_lyu_frisch_2557_test.sh` prüft nur eine Stichprobe.
- **sema-Prüfungen über Typdeklarationen fail-open.** `SymNodeIdx == -1` bei
  importiertem Typ heißt „unentscheidbar", nicht „existiert nicht" — sonst gilt
  jedes geerbte Feld als unbekannt.
- **Vor dem Verschärfen einer sema-Regel prüfen, ob die eigene stdlib das
  Muster nutzt** (statische Factories wie `StringBuilder.Create`). Ein
  Bug-Report beschreibt die Absicht des Melders, nicht die Sprache.
- **Ein Workaround, der einen Fehler anderswo kompensiert, wird nach dem echten
  Fix selbst zum Bug** (`totalSlots`-Parität nach dem `_start`-Alignment).

## Messsonden und ihre Grenzen

- **Der lokale LBF-Lader** (`src.tools.lbf.loader`) führt lyxos-Abbilder unter
  LINUX aus. LyxOS liefert Syscall-Ergebnisse in `rdx`, Linux in `rax` — alles,
  was Speicher anfordert (allokierende Builtins, lokale Strukturen), bekommt
  darüber eine Mülladresse und faultet, obwohl es auf dem Gerät läuft. Nur
  Ganzzahlfälle so messen; sonst am Erzeugnis prüfen (Bytemuster, siehe
  `tests/lyxos_builtin_ids_test.sh`) oder arm64/riscv nehmen — gemeinsamer
  IR-Weg. Beim Vorbereiten von #1834 fiel die Sonde in beiden Formen aus.
  `make test-geraet` (#2599) läuft auf LyxOS in QEMU, fährt aber nur seine feste
  Nutzlast (`tests/lyxos_geraet/`) — ein grüner Lauf belegt den eigenen Fall
  nicht; SKIP ist gar kein Nachweis.
- **`--seccomp-trap` (#1348) ist der erste Griff bei SIGSYS** unter
  `@capabilities`. Von außen ist die verworfene Nummer nicht bestimmbar: KILL
  tötet vor dem ptrace-Stop, gdb bekommt keinen Stop, `dmesg` ist restricted.
  Mit TRAP steht sie als `si_syscall` im strace (#1830). Nicht bisektieren.
- **Ein Vergleich gegen `objdump`** braucht `-z` (sonst werden lange Nullfolgen
  mit `...` abgekürzt und der Rest gar nicht disassembliert) und
  `--no-show-raw-insn` (sonst zählen die Byte-Folgezeilen langer Befehle als
  eigene Befehle). Ohne beides sah ein korrekter Dekodierer nach 947
  Abweichungen aus (#1370). Verglichen werden die BEFEHLSGRENZEN, nicht der
  Text: eine falsche Länge verschiebt alles danach.

## Git und Issues

- Branches von **`develop`**, PRs gegen `develop`, nie direkt auf `main`.
- **Issues immer von Hand schließen.** `Closes #N` greift nur beim Merge in den
  Default-Branch (`main`) — gearbeitet wird gegen `develop`, also nie. Nach dem
  Merge Status prüfen und mit Ursache, Fix und Nachweis schließen.
- **Issue mit falscher Prämisse:** im Issue richtigstellen. Ist auch der Titel
  falsch, schließen und neu aufsetzen — wer später sucht, liest den Titel.
- Versionsbump umfasst `docs/ebnf.md` bei Grammatikänderungen, aber **historische
  Angaben bleiben stehen** (Rückblicke, Standvermerke unter `work/`).
- `gh` ist ein Snap: Es liest nichts unter `/tmp` oder im Scratchpad und
  erkennt das Repo nicht in jedem Worktree. Text inline übergeben (Backticks:
  `"$(cat datei)"`), bei Bedarf im Haupt-Checkout mit `--repo`, `--base develop`
  und `--head`.

## Sprachen und Toolchain

Welche Sprachen und Werkzeuge in diesem Baum vorkommen dürfen und woran jeder
Bestand hängt, steht in `docs/sprachen-und-toolchain.md` (#2957). Kurz: Lyx und
Shell sind Kernbestand und laufen in der CI; jeder andere Bestand ist
**gebaut und getestet**, **nur Quelle ohne Bau** (dann auch nicht ausgeliefert)
oder **archiviert** — „ausgeliefert, aber ungeprüft" ist kein zulässiger
Zustand. Fremdbestandteile tragen Herkunft und Lizenz in einer Datei daneben,
wie `share/pci.ids.LICENSE` es vormacht.

## Dokumentation für Leser

Wer Dokumentation für andere Menschen schreibt oder ändert (README,
Anleitung, Handbuch, Konzept, Changelog, Lernmaterial), lädt vorher den Skill
`technical-documentation` (`.claude/skills/technical-documentation/`). Das gilt
auch, wenn der Bedarf mitten in einer Codeänderung auffällt. Der Skill
verlangt: nur belegte Aussagen, Prüfung mit `check_documentation.py`, ehrlicher
Freigabestatus. Regelquelle KTD 0.2 ist ein Arbeitsentwurf, keine Norm.

## Sprachentscheidungen

**Ein Typ verhält sich an jeder Speicherstelle gleich** (Nutzerentscheidung
2026-12-25). Lokal, global, Parameter, Rückgabe, Feld und Array-Element folgen
derselben Regel. Stellt sich die Wahl „konsistent machen“ oder „Ausnahme
stehen lassen und abweisen“, gewinnt die konsistente Regel, auch bei größerem
Umbau. Die Änderung bekommt ein eigenes Issue mit Bestandsprüfung, weil sie
Ergebnisse still ändern kann. Anlass: `f32`-Variablen halten `f64`-Genauigkeit,
Felder runden.

## Umfang

Vollständig implementieren — **keine Stubs**. Was den Rahmen sprengt, wird
nicht halb angefangen, sondern als Issue mit Repro und Lösungsweg geführt und
im PR als nicht enthalten benannt.
