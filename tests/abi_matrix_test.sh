#!/usr/bin/env bash
# tests/abi_matrix_test.sh — #3505: kurzer Lauf von tools/abi_matrix.sh samt
# Gegenprobe. Die volle Matrix ist `make abi-matrix`.
#
# Gegenprobe: NUR die C-Seite wird verdorben (zwei Parameter vertauscht bzw.
# ein zusaetzlicher vorn). Das Werkzeug muss genau die betroffenen Positionen
# mit Typ melden — und im unverdorbenen Lauf keine.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
W="$ROOT/tools/abi_matrix.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

command -v gcc >/dev/null 2>&1 || { echo "FAIL kein gcc — ABI NICHT gemessen"; exit 1; }

aus="$(bash "$W" -z "x86 arm64 riscv" -m 3 -w "lyx-c c-so direkt zeiger methode modul rekursion tupel")"; rc=$?
if [ $rc = 0 ] && grep -qE '^x86: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0' <<<"$aus"; then ok "sauberer Lauf: $(grep '^x86:' <<<"$aus")"
else nok "sauberer Lauf rc=$rc"; grep -E '^(ABWEICHUNG|FEHLER|x86:|arm64:|riscv:)' <<<"$aus" | cut -c1-250; fi
grep -E '^(arm64|riscv):|^NICHT GEMESSEN' <<<"$aus"
# Die Lyx-Wege brauchen nur qemu und muessen gemessen sein; die C-Wege fallen
# ohne Cross-Compiler sichtbar als NICHT GEMESSEN aus.
for z in arm64 riscv; do
  if grep -qE "^$z: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0" <<<"$aus"; then ok "$z gemessen"
  else nok "$z NICHT gemessen"; fi
done
# #3616: Fehlt der Cross-gcc, bleibt die C-Seite NICHT GEMESSEN, und die Summe oben
# waere trotzdem gruen. Die C-Seite je Ziel darf deshalb nicht unvermerkt ausfallen.
for z in arm64 riscv; do
  if grep -qE "^NICHT GEMESSEN $z" <<<"$aus"; then nok "$z: C-Seite NICHT GEMESSEN (Cross-gcc fehlt)"
  else ok "$z: C-Seite gemessen"; fi
done

# Stapelplaetze: neun int64, C erwartet vorn ein Argument mehr — auch hinter
# den sechs Registern muss jede Position einzeln gemeldet werden.
aus="$(ABI_GEGENPROBE=schieb bash "$W" -z x86 -m 9 -w lyx-c)"
z="$(grep '^ABWEICHUNG x86 lyx-c sig=11 ' <<<"$aus")"
if [[ $z == *"pos=6 typ=int64"*"pos=8 typ=int64"* ]]; then ok "Gegenprobe schieb: Stapelplaetze pos=6..8 gemeldet"
else nok "Gegenprobe Stapelplaetze: $z"; fi

# Signatur 2 des Startwerts: [int32 uint32 int64] -> int? — Parameter 0 ist
# uint32, Parameter 1 int64.
for weg in lyx-c c-so; do
  aus="$(ABI_GEGENPROBE=tausch bash "$W" -z x86 -m 3 -w $weg)"; rc=$?
  z="$(grep "^ABWEICHUNG x86 $weg sig=2 " <<<"$aus")"
  # genau die beiden vertauschten Positionen, jede mit ihrem Typ und dem Wert
  # der jeweils anderen
  if [ $rc = 1 ] && [[ $z == *": pos=0 typ=uint32 erwartet=4000000000 bekam="*"pos=1 typ=int64 erwartet=-10000000001 bekam="* ]] && [[ $z != *pos=ret* ]]; then
    ok "Gegenprobe tausch [$weg]: pos=0 uint32, pos=1 int64"
  else nok "Gegenprobe tausch [$weg] rc=$rc: $z"; fi

  aus="$(ABI_GEGENPROBE=schieb bash "$W" -z x86 -m 3 -w $weg)"; rc=$?
  z="$(grep "^ABWEICHUNG x86 $weg sig=2 " <<<"$aus")"
  if [ $rc = 1 ] && [[ $z == *"pos=0 typ=uint32"*"pos=1 typ=int64"* ]] && ! grep -q "sig=0 " <<<"$(grep '^ABW' <<<"$aus")"; then
    ok "Gegenprobe schieb [$weg]: verschobene Parameter gemeldet, parameterlose Signatur bleibt still"
  else nok "Gegenprobe schieb [$weg] rc=$rc: $z"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
