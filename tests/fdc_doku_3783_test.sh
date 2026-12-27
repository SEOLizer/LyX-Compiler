#!/usr/bin/env bash
# tests/fdc_doku_3783_test.sh -- #3783: Beispiele aus docs/fdc.md laufen, die
# Belege der Faehigkeitsmatrix existieren, die Diagnose hat die Felder aus 7.4.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
D="$ROOT/docs/fdc.md"
block() { awk -v a="\`\`\`$1" '$0==a{an=1;next} an && /^```$/{exit} an' "$D"; }
block lyx > "$TMP/d.lyx"; block fdc > "$TMP/d.fdc"
( cd "$TMP" && "$LYXC" d.lyx --std-path="$ROOT" -o d --fdc-model d.fdc > log 2>&1 ) && ok || no "Beispiel baut" "$(tail -3 "$TMP/log")"
for feld in 'LYX-FDC-007: d.halb/fdc_exec_time_lauf' 'Regel fdc_exec_time_lauf, Symbol d.halb/fdc_exec_time_lauf, Quelle Unit d Zeile 1' \
            'Domaene: n \[0..9\]' 'Ziel: .*; Aufrufer: main' 'Hinweis: '; do
  grep -q "$feld" "$TMP/log" && ok || no "Diagnosefeld" "$feld"
done
for t in $(grep -o 'tests/[a-z0-9_/]*\.\(sh\|tsv\)' "$D" | sort -u); do
  [ -f "$ROOT/$t" ] && ok || no "Beleg fehlt" "$t"
done
# Jede genannte Matrix-Kennung steht in der Matrix.
for z in TM01:wirksam TM11riscv:wirksam TM13:wirksam TM15riscv:abgewiesen IN01:wirksam IN08riscv:abgewiesen IN08lyxos:abgewiesen; do
  awk -F'\t' -v i="${z%:*}" -v s="${z#*:}" '$1==i && $8==s{g=1} END{exit !g}' "$ROOT/tests/fdc/matrix.tsv" && ok || no "Matrixzeile fehlt oder anderer Stand" "$z"
done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
