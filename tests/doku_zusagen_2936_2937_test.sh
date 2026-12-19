#!/usr/bin/env bash
# tests/doku_zusagen_2936_2937_test.sh — #2936/#2937
#
# Drei Dokumentenkoepfe trugen "Status: Released" und "DO-178C: TQL-5
# Qualified" fuer 0.7.0-aerospace vom 2026-04-03. Das ist eine Zusage, die
# niemand erteilt hat (eine Qualifizierung nach DO-330 entsteht in einem
# Zertifizierungsvorhaben, nicht im Repo des Herstellers), und zusaetzlich
# die falsche Stufe: lyxc ERZEUGT Code, ist damit DO-330 Criterion 1 und bei
# DAL A TQL-1. Dazu war der Bericht 55 Bautage alt und in 336 Zeilen ohne
# einen einzigen Befehl, Testdateinamen oder Make-Ziel -- also fuer niemanden
# nachfahrbar, auch nicht fuer uns.
#
# Der README sagte sechs Dinge weiter zu, als der Compiler einloest (#2936):
# @dal/@critical als Merkmale ohne den Hinweis, dass sie unbewiesen sind;
# @wcet(cycles), das Iterationen zaehlt; TMR ohne die Einschraenkung auf
# x86-64; "memory scrubbing" fuer Codescrubbing; "hardware-seeded" fuer eine
# Saat aus dem Kernel-CSPRNG; und einen Sicherheits-Score, der angeblich den
# Bau blockiert.
#
# Dieser Test ist ein WAECHTER gegen den Rueckfall. Er prueft die
# BEHAUPTUNGEN, nicht die Erwaehnung -- historische Angaben duerfen stehen
# bleiben und tun es auch (der Bericht nennt weiter seine Version 0.7.0 und
# seine alte --version-Ausgabe). Geprueft wird, dass die Zusage nicht mehr im
# KOPF steht und dass der Vorbehalt dort steht, wo sie stand.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# --- #2937: die drei Koepfe ------------------------------------------------
for f in docs/VERIFICATION_REPORT.md docs/COMPILER_MANUAL.md docs/USER_GUIDE.md; do
  if grep -qE '^\| \*\*Status\*\* \| Released \|' "$f"; then
    no "#2937 $f: Status nicht mehr 'Released'" "die alte Kopfzeile steht wieder da"
  else
    ok "#2937 $f: Status nicht mehr 'Released'"
  fi
  if grep -qE '^\| \*\*DO-178C\*\* \| TQL-5 Qualified \|' "$f"; then
    no "#2937 $f: keine Qualifizierungszusage im Kopf" "'TQL-5 Qualified' steht wieder im Kopf"
  else
    ok "#2937 $f: keine Qualifizierungszusage im Kopf"
  fi
  if grep -q 'lyxc ist nicht qualifiziert' "$f"; then
    ok "#2937 $f: nennt den Vorbehalt"
  else
    no "#2937 $f: nennt den Vorbehalt" "der Hinweis fehlt -- ohne ihn liest der Kopf sich wieder wie ein Nachweis"
  fi
done

# Der tote Verweis auf eine Datei, die es nie gab.
if grep -q 'aerospace-todo.md' docs/USER_GUIDE.md; then
  no "#2937 USER_GUIDE: kein Verweis auf aerospace-todo.md" "der Verweis steht wieder da (die Datei existiert nicht)"
else
  ok "#2937 USER_GUIDE: kein Verweis auf aerospace-todo.md"
fi
if [ -e aerospace-todo.md ] || [ -e work/aerospace-todo.md ]; then
  no "#2937 Praemisse gilt noch" "aerospace-todo.md existiert jetzt -- der Verweis waere wieder richtig"
else
  ok "#2937 Praemisse gilt noch: aerospace-todo.md gibt es nicht"
fi
# Kein Kopf darf auf work/do178c-audit.md verweisen: die Datei gibt es nicht.
# #2936, #2937 und #2939 zitieren sie alle drei -- geprueft am 2026-12-09, sie
# ist in diesem Baum nicht vorhanden. Ein Verweis darauf waere genau der
# Fehler, der hier behoben wird (toter Verweis auf aerospace-todo.md).
for f in docs/VERIFICATION_REPORT.md docs/COMPILER_MANUAL.md docs/USER_GUIDE.md README.md; do
  if grep -q 'do178c-audit.md' "$f" && [ ! -f work/do178c-audit.md ]; then
    no "#2937 $f verweist nicht ins Leere" "nennt work/do178c-audit.md, die Datei fehlt"
  else
    ok "#2937 $f verweist nicht ins Leere"
  fi
done

# --- #2936: README --------------------------------------------------------
pruefREADME() {  # name, Muster das NICHT (mehr) vorkommen darf
  if grep -qF -- "$2" README.md; then
    no "$1" "'$2' steht wieder im README"
  else
    ok "$1"
  fi
}
pruefREADME "#2936 kein '@wcet(cycles)'"                    '`@wcet(cycles)`'
pruefREADME "#2936 kein blankes 'Memory scrubbing support'" '- Memory scrubbing support'
pruefREADME "#2936 kein 'hardware-seeded canaries'"         'hardware-seeded canaries'
pruefREADME "#2936 Score blockiert nicht mehr angeblich"    'binaries that fail the audit do not compile'
pruefREADME "#2936 kein veralteter 40/40-Block"             'Sicherheits-Score: 40/40'

habREADME() {  # name, Muster das vorkommen MUSS
  if grep -qF -- "$2" README.md; then ok "$1"; else no "$1" "'$2' fehlt im README"; fi
}
habREADME "#2936 @wcet nennt Iterationen"          '`@wcet(iterations)`'
habREADME "#2936 @dal als nicht nachgewiesen"      'Recorded, not proven'
habREADME "#2936 TMR auf x86-64 eingeschraenkt"    'x86-64 only'
habREADME "#2936 Codescrubbing statt Memory"       'Code integrity scrubbing'
habREADME "#2936 kernel-seeded statt hardware"     'kernel-seeded'
habREADME "#2936 Score ist informativ"             'it does not block the build'
habREADME "#2936 keine Qualifizierung im README"   'lyxc is **not** a qualified tool'
habREADME "#2936 richtige Basisadresse bei packed"  'var basis: int64 := @mmio;'

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
