---
name: lyx-language-verification
description: Prüft die Sprache Lyx und den Compiler lyxc auf stille Fehlübersetzungen - mit den Werkzeugen des Repos aurum (Differenzlauf x86-64/arm64/riscv, Zufallsprogramme, Grenzwert- und erschöpfende Matrix, Merkmalskombinationen, metamorphe Tests, ABI-Matrix, Parser- und stdlib-Fuzzing, Mutation, Versionsvergleich, Ressourcen, zustandsbasierte Tests, Regelkatalog, Verkleinerer). Betriebsarten schnell / erweitert / Langlauf und edgecase (Grenzwerte aus dem Quelltext). Nutzen bei - Sprache verifizieren, Compiler testen, Codegen-Änderung absichern, "übersetzt, rechnet aber falsch", Zielabweichung x86/arm64/riscv, Grenzwerte/Edgecases prüfen, lyx-edgecase-test, Release-Nachweis der Sprachsemantik. NICHT für Linter-Regeln (dafür lyx-linter-test) und nicht zum Schreiben von Lyx-Programmen (dafür lyx-dev).
---

# Lyx-Sprachprüfung

Gesucht: Der Compiler übersetzt ohne Meldung, das Programm arbeitet falsch.
Alle Befehle aus der Repo-Wurzel. Werkzeuge, Schalter und Gegenproben stehen
in `references/bestandskarte.md`; die Köpfe der Skripte sind maßgeblich.

## Ablauf

1. **Binary.** `make lic_build_flags lic_secret` (einmal je Baum), dann
   `make bootstrap`, nie `make clean`. `./lyxc --version` und
   `git rev-parse --short HEAD` notieren. Während eines Laufs nicht bauen.
2. **Vorhandenes zuerst auswerten**, sonst wird Bekanntes neu gemeldet:
   - `tests/known-red.txt` (auch Zeilen `differenz:<Pfad>`)
   - `tests/kombi/bekannt/` (`.lyx`-Dateien) - offene Defekte, müssen rot sein
   - `tests/ressourcen/bekannt.txt`, `tests/versionsvergleich_gewollt.txt`
   - `tests/spezifikationskatalog.tsv` - Spalten mit `LUECKE` und `XFAIL:`
   - vorhandene Protokolle unter `build/`, falls ein Lauf sie erzeugt hat
   - offene Issues: `GIT_CONFIG_NOSYSTEM=1 gh issue list --search "<Stichwort>"`
3. **Betriebsart wählen** (unten), nur die Werkzeuge zum berührten Bereich.
4. **Fund verkleinern:** `tools/verkleinern.sh -m meldung|lauf|ziele fall.lyx`.
   rc 1 heißt: in diesem Modus kein Fehler. Urteilt die Mehrheit falsch
   (alle Ziele gleich falsch), eigenes Urteil mit `-p`.
5. **Melden** nach `references/berichtsvorlage.md`. Ein Issue je Ursache.
   Linter-Funde gehen an den Skill `lyx-linter-test`.

Der Skill meldet; Compiler, `std/` und Tests ändert er nur auf Auftrag.

## Betriebsarten

Programmzahl = Zufallsprogramme aus `tests/differenz_zufall_test.sh`
(je 3 Ziele x 2 Stufen).

| Art | Programme | Dauer Zufallsteil | dazu |
|---|---|---|---|
| schnell | 100 | 35 s (gemessen) | die Kurztests der Bestandskarte |
| erweitert | 10 000 | ca. 50 min (hochgerechnet) | lange Ziele zum berührten Bereich |
| Langlauf | 100 000 | ca. 8 h (hochgerechnet) | alle langen Ziele, abgekoppelt |

Messstand 2026-12-19, 8 Kerne (Last durch Parallelarbeit), `DIFF_JOBS=2`:
100 Programme 35 s, 1000 Programme 291 s (0,29 s je Programm). `make
fuzz-parser` 1000 Mutationen 42 s. `make abi-matrix ABI_MATRIX="-z x86 -n 100
-s 7"` 2 min, `make emi EMI_SEEDS=1` 10 min (das meiste ist `tests/differenz`),
`make versionsvergleich-lang` 2,5-3,5 min, `make grenzmatrix-lang` 3 min,
`make differenz-lang ZUFALL_ANZAHL=3` 2 min, `make mutation` (2 Mutanten)
4 min. Die Mengen der Tabelle über den gemessenen sind nicht gefahren.

Mengen der übrigen Erzeuger je Art (`make`-Ziele aus der Bestandskarte):

| Art | `make fuzz-parser` | `make emi` | `make abi-matrix` |
|---|---|---|---|
| schnell | `FUZZ_N=100` | Kurztest | Kurztest |
| erweitert | `FUZZ_N=10000` | `EMI_SEEDS=20` | `ABI_MATRIX="-n 200"` |
| Langlauf | `FUZZ_N=100000` | `EMI_SEEDS=200` | `ABI_MATRIX="-n 1000"` |

```bash
make test-schnell FILTER=grenzmatrix          # FILTER = berührter Bereich
ZUFALL_ANZAHL=100   DIFF_JOBS=2 bash tests/differenz_zufall_test.sh
ZUFALL_ANZAHL=10000 DIFF_JOBS=2 bash tests/differenz_zufall_test.sh
ZUFALL_ANZAHL=100000 DIFF_JOBS=2 bash tests/differenz_zufall_test.sh
```

Läufe über zehn Minuten abkoppeln:
`setsid nohup bash -c 'ulimit -c 0; <befehl>; echo "RC=$?"' > lauf.log 2>&1 &`.
`ZUFALL_VON=N` verschiebt den Bereich; ein neuer Lauf soll neue Startwerte
fahren. Abweichende Programme liegen unter `build/differenz-zufall/`.

## edgecase

Grenzwerte aus dem Quelltext statt aus Zufall: `references/edgecase.md`.

## Fallen

- **Unbenutzter Sondenwert kann wegoptimiert werden** (#3461: Lesezugriff auf
  null verschwand auf arm64/riscv ab -O1). Jeden geprüften Wert ausgeben oder
  in den Exit-Code führen, und -O0 wie -O2 fahren.
- **`ulimit -v`** vor jedem ersten Lauf neuen oder erzeugten Codes:
  `( ulimit -v 8000000; timeout 30 ./fall )`. Ohne Deckel trifft der
  OOM-Killer fremde Prozesse.
- **qemu nur über `tests/lib/qemu.sh`** (`. tests/lib/qemu.sh`, dann
  `$QEMU_ARM64`, `$QEMU_RISCV64`): die Programmnamen wechseln je Distribution.
  Fehlender Emulator = Ziel nicht gemessen, nicht bestanden.
- **Ein grüner Lauf zählt nur mit Gegenprobe**: Die Kurztests bauen einen
  Fehler ein und verlangen Rot. Neue Werkzeuge ebenso.
- rc hinter einer Pipe gehört zum letzten Glied.
