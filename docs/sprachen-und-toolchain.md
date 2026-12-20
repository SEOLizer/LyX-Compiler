# Sprach- und Toolchain-Richtlinie

> Stand 2026-12-09, angelegt mit #2957. Verbindlich fuer diesen Baum (aurum).
> Die Arbeitsregeln fuer den Compilerkern stehen in `CLAUDE.md`; diese Datei
> beantwortet die Frage davor: **welche** Sprachen und Werkzeuge hier ueberhaupt
> vorkommen duerfen und woran jeder Bestand haengt.

Anlass: Es gab kein Soll. Ohne Soll gibt es keine Abweichung, nur Geschmack —
und tatsaechlich lagen im Baum zwei Eigenbestaende (Delphi, Kotlin), bei denen
nichts sagte, wer sie pflegt, womit sie gebaut werden und ob sie noch gewollt
sind, sowie ein eingecheckter Build-Ausgabebaum mit 1670 fremden Dateien ohne
Lizenznachweis (#2953).

## 1. Zugelassene Sprachen, je Zweck

| Sprache | Zweck | Laeuft in | Pflege |
|---|---|---|---|
| **Lyx** (`.lyx`) | Compiler (`src/**`), Standardbibliothek (`std/**`), Beispiele, Lyx-Tests | fuenf CI-Gruppen (`test`, `messung`, `lyx`, `lyxos`, `schnappschuss`) | Kernbestand |
| **Shell** (`.sh`, bash) | Testrunner und Werkzeuge (`tests/**`, `tools/**`) | `make test` ueber `tests/run_parallel.sh` | Kernbestand |
| **Assembler** (GNU as, `.s`, x86-64) | Quelle der eingebetteten Maschinencode-Kerne `src/backend/vlibm_*.s` (#2901); die erzeugten Bytes liegen in `src/backend/vlibm_kern.lyx`, der Bau braucht kein `as` | `tests/vlibm_2901_test.sh` (Ausfuehrung; Abgleich `.s` gegen Bytes mit `as`/`objcopy`/`readelf`) ueber `make test` | Kernbestand, Erzeuger `tools/gen_vlibm_kern.sh` |
| **Python 3** | Pruefschritte in Tests, wo Shell zu umstaendlich wird (z. B. `tests/doku_verweise_test.sh`) | mit dem jeweiligen Test | nur als Hilfsmittel IN einem Test, nie als Produktcode |
| **Python 3** (Dokumentationswerkzeug) | KTD-Pruefer des Skills `technical-documentation` (`.claude/skills/technical-documentation/scripts/`) | `tests/ktd_skill_test.sh` ueber `make test` | Werkzeug fuer Dokumentation, nicht ausgeliefert, nicht Produktcode |
| **Pascal/Delphi** (`.pas`) | nur noch `lyx-pascal` (Seed-Compiler, historisch, eigenes Repo) | nicht in diesem Baum | — |
| **Kotlin** (`.kt`) | `jetbrains-aurum-plugin/src/**` (IDE-Plugin) | nicht im Lauf — siehe 3. | offen (#2957) |
| **C++** (`.cpp`, `.h`) | `qt_wrapper/**` (Qt5-Huelle fuer `std/qt5_app.lyx`, Wirkungstest offscreen) | nur lokal: `make -C qt_wrapper test` (braucht Qt5); nicht in `make test` und nicht in der CI — siehe 3. | Zustand 2, nicht ausgeliefert (#3350) |

Eine weitere Sprache kommt nur mit einer Zeile in dieser Tabelle hinzu. Wer
sie einfuehrt, nennt Zweck, Werkzeug mit Fassung und das Ziel, an dem sie
haengt.

## 2. Jeder Eigenbestand haengt an einem Ziel

Drei Zustaende sind zulaessig, ein vierter nicht:

1. **gebaut und getestet** — ein `make`-Ziel baut ihn, ein Test prueft ihn, die
   CI faehrt beides. Das ist der Normalfall (Lyx, Shell).
2. **nur Quelle, kein Bau** — ausdruecklich so gekennzeichnet, im Kopf der
   Dateien oder einer `README.md` daneben, mit dem Grund und dem Hinweis, dass
   der Stand ungeprueft ist. Dann wird er auch **nicht ausgeliefert**.
3. **archiviert** — im Baum belassen als Nachweis der Geschichte, aus allen
   Ziel- und Paketlisten heraus.

Nicht zulaessig ist der vierte Zustand: **im Baum, aber ohne Ziel und ohne
Vermerk**. Genau der lag bei `KassenSichV/**` vor (siehe 3.).

Die Pruefung dazu ist nicht papierbasiert: `tests/test_coverage_test.sh` wacht
darueber, dass jede Testdatei an einem Ziel haengt, und `make test` faehrt
alles, was in `tests/liste-parallel.txt` bzw. `tests/liste-seriell.txt` steht.
Ein Runner, der an keinem Ziel haengt, ist derselbe Verfall wie ein Test, der
nicht laeuft.

## 3. Was heute offen ist

**`KassenSichV/**` ist mit #2957 ausgegliedert** und liegt nicht mehr in
diesem Baum. Gemessen am 2026-12-09, vor dem Ausbau: kein Test nannte es,
keine CI-Gruppe baute es, und mit dem hier vorhandenen Werkzeug ist es
**nicht uebersetzbar** —

```
$ fpc -Mdelphi -Fu. KassenSichV.Types.pas
KassenSichV.Types.pas(15,3) Fatal: Can't find unit System.SysUtils
```

Free Pascal 3.2.2 kennt die Delphi-Unit-Namen mit Punkt (`System.SysUtils`)
nicht; der Bestand braucht Delphi selbst. Fachlich hat eine Bibliothek fuer
Kassen-Sicherungseinrichtungen mit einem Compiler nichts zu tun, und ein
Teilprojekt in einer Sprache, die sonst nirgends im Baum vorkommt, haette hier
auf Dauer keinen Lauf bekommen. Entschieden wurde daher: **eigenes Repo mit
eigener CI**.

Die 13 Dateien stehen weiter in der Geschichte dieses Repos; wer das neue Repo
aufsetzt, holt den Stand mit

```
git archive <commit vor dem Ausbau> KassenSichV | tar -x -C <neues repo>
```

Zur Richtigstellung einer Annahme aus #2957: **ausgeliefert war der Bestand
schon vorher nicht mehr.** `tools/make_deb.sh` fuehrt in `QUELLEN` nur `std`
und `data`, und `install-data` kopiert ausschliesslich `share/pci.ids` samt
Lizenzdatei — `KassenSichV` wurde mit #2447 aus dem Paketbaum genommen; die
beiden Makefile-Zeilen, die es nannten, sind Rueckblicke in Kommentaren. Die
Abweichung war also nicht „ausgeliefert, aber ungeprueft", sondern Zustand 4
ohne Auslieferung: im Baum, ohne Ziel, ohne Vermerk.

**`qt_wrapper/**` (C++, Qt5).** Die Huelle hat einen Wirkungstest,
`qt_wrapper/qt_wrapper_offscreen_test.cpp`, der ueber `make -C qt_wrapper test`
laeuft: Tabellenzellen setzen und lesen, Baumeintrag, Platzhalter, Farbdialog
(gewaehlte Farbe kommt zurueck), Schriftdialog und Dateifilter laufen offscreen
mit programmatisch bedienten Dialogen. Der Test braucht Qt5 und laeuft nicht in
`make test` oder der CI; `tools/make_deb.sh` nimmt `qt_wrapper/` nicht mit auf.
Damit ist es Zustand 2: gebaut und gemessen, aber nicht Teil des Laufs.

**`jetbrains-aurum-plugin/**` (Kotlin, Gradle).** Der eingecheckte
Build-Ausgabebaum ist mit #2953 aus der Versionskontrolle genommen; die
Quellen bleiben. Gebaut oder getestet wird das Plugin nicht — Zustand 2, und
bisher ohne den Vermerk, der dazugehoert.

## 4. Fremdbestandteile tragen Herkunft und Lizenz daneben

Vorbild ist `share/pci.ids` mit `share/pci.ids.LICENSE`: Herkunft, Lizenz
(GPL-2.0+ ODER BSD-3) und Verwendungszweck stehen in einer Datei neben den
Daten, und das Makefile liefert die Lizenzdatei neben den Daten aus. Derselbe
Massstab gilt fuer jeden weiteren Fremdbestandteil.

Dieses Repo steht unter der **LPCL** („All rights reserved"); Fremdinhalt ohne
genannte eigene Bedingungen wird damit unter einer proprietaeren Lizenz
mitverteilt. Genau das war der Grund, den eingecheckten Sandbox-Baum des
IDE-Plugins zu entfernen (#2953): 1670 Dateien aus einer IntelliJ-IDEA-
Ultimate-Installation, null Lizenzdateien.

## 5. Fassungen der Werkzeuge stehen an einer Stelle

Noch offen: #2954 fuehrt, dass die CI-Eingaben nicht gepinnt sind (Actions auf
Tag, `pip` und `apt` ungepinnt, keine SBOM). Solange das so ist, ist die
Werkzeugfassung das Laeuferbild, und das ist keine Angabe. Diese Datei nennt
daher heute nur die Werkzeuge, nicht ihre Fassungen — die Liste gehoert nach
#2954 hierher.

## 6. Nachweis

* `tests/doku_verweise_test.sh` — jeder in einer `*.md` genannte Dateiname
  existiert (war vor der Korrektur rot: `AGENTS.md`, `selfhosted.md`).
* `tests/repo_artefakte_test.sh` — kein Build-Ausgabebaum ist getrackt (war vor
  #2953 rot: 1959 Dateien).
* `tests/test_coverage_test.sh` — jede Testdatei haengt an einem Ziel.
