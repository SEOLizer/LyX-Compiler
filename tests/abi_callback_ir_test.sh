#!/usr/bin/env bash
# tests/abi_callback_ir_test.sh — #3552 (arm64/riscv): ein Lyx-Funktionsname an
# einem fn(...)-Parameter einer extern-Funktion geht ueber die C-ABI-Huelle des
# IR-Wegs (Gleitkomma in Parametern und Rueckgabe), nicht ueber den Lyx-Eintrag.
#
# Matrix c-cb auf arm64 und riscv: jede Signatur, jede Position einzeln.
# Gefordert: ABWEICHUNG=0, FEHLER=0, BEKANNT=0 auf arm64; auf riscv ist einzig
# der Eintrag #3558-riscv-uint32 (Vergleich eines uint32-Rueckgabewerts) bekannt,
# alles andere gruen. Vor dem Fix war jede Gleitkomma-Zelle BEKANNT (#3552).
# NICHT GETRAGEN (Gleitkomma ueber acht Parameter hinaus) ist laut und zaehlt nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

aus="$(bash "$ROOT/tools/abi_matrix.sh" -z "arm64 riscv" -w c-cb -m 8)"; rc=$?
arm="$(grep -E '^arm64: ' <<<"$aus")"; rsc="$(grep -E '^riscv: ' <<<"$aus")"
if [ $rc = 0 ] && grep -qE '^arm64: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0 BEKANNT=0 ' <<<"$aus"; then
  ok "Matrix c-cb arm64: ABWEICHUNG=0, FEHLER=0, BEKANNT=0 ($arm)"
else
  nok "Matrix c-cb arm64 rc=$rc: $arm"; grep -E '^(ABWEICHUNG|FEHLER)' <<<"$aus" | cut -c1-220 | head -6
fi
if grep -qE '^riscv: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0 ' <<<"$aus" \
   && [ "$(grep -c '^BEKANNT ' <<<"$aus")" = "$(grep -c '^BEKANNT #3558-riscv-uint32 ' <<<"$aus")" ]; then
  ok "Matrix c-cb riscv: ABWEICHUNG=0, FEHLER=0; einzig bekannt ist #3558 ($rsc)"
else
  nok "Matrix c-cb riscv: $rsc"; grep -E '^(ABWEICHUNG|FEHLER|BEKANNT)' <<<"$aus" | cut -c1-220 | head -6
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
