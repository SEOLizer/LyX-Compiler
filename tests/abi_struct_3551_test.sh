#!/usr/bin/env bash
# tests/abi_struct_3551_test.sh — #3551 (extern fn mit Struct nach Wert, Parameter
# und Rueckgabe) und #3553 (Callback mit Struct in der C-ABI-Huelle) auf arm64
# und riscv64.
#
# Gemessen wird die WIRKUNG, nicht das Vorhandensein: tools/abi_matrix.sh baut
# die Lyx-Seite und eine C-Gegenseite, laeuft beide unter qemu und vergleicht die
# Werte Position fuer Position. Gefordert:
#   - keine ABWEICHUNG und kein FEHLER auf arm64 und riscv64,
#   - die Zellen struct-lyx-c (Lyx ruft C mit Struct) und struct-c-cb (C ruft
#     Lyx-Callback mit Struct) sind getragen, also weder abgewiesen noch offen,
#   - die Zellen struct-c-so (#3555, Exporte mit Struct) bleiben laut abgewiesen
#     und benannt, sie duerfen nicht still verschwinden.
# Rot vor dem Fix: struct-lyx-c und struct-c-cb sind dort NICHT GETRAGEN.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
export LYXC
W="$ROOT/tools/abi_matrix.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

command -v gcc >/dev/null 2>&1 || { echo "FAIL kein gcc — ABI NICHT gemessen"; exit 1; }
[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu fuer arm64 oder riscv64 fehlt — NICHT gemessen"; exit 1; }

aus="$(bash "$W" -z "arm64 riscv" -w struct 2>&1)"; rc=$?
echo "$aus" | grep -E '^(arm64|riscv):' >&2

for z in arm64 riscv; do
  if grep -qE "^$z: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0 BEKANNT=0 " <<<"$aus"; then ok "$z: keine Abweichung, kein Fehler"
  else nok "$z: Abweichung oder Fehler (rc=$rc)"; grep -E "^(ABWEICHUNG|FEHLER|$z:)" <<<"$aus" | cut -c1-250 | head -8; fi
  if grep -qE "^NICHT GETRAGEN $z struct-lyx-c " <<<"$aus"; then nok "$z: struct-lyx-c NICHT getragen (#3551)"
  else ok "$z: struct-lyx-c getragen (#3551)"; fi
  if grep -qE "^NICHT GETRAGEN $z struct-c-cb " <<<"$aus"; then nok "$z: struct-c-cb NICHT getragen (#3553)"
  else ok "$z: struct-c-cb getragen (#3553)"; fi
  if grep -qE "^NICHT GETRAGEN $z struct-c-so " <<<"$aus"; then
    if grep -E "^NICHT GETRAGEN $z struct-c-so " <<<"$aus" | grep -q "nicht umgesetzt"; then ok "$z: struct-c-so laut abgewiesen (Rest #3555)"
    else nok "$z: struct-c-so ohne laute Abweisung"; fi
  else nok "$z: struct-c-so ohne Meldung — Rest #3555 darf nicht verschwinden"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
