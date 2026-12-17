#!/usr/bin/env bash
# tests/push_ilp32_3430_test.sh — #3430 (Rest von #3419), Punkt 5: push auf i386 und
# arm32 emittierte IRO_FREE fuer den alten Block beim Wachsen; beide Ziele kennen den
# Opcode nicht und brachen mit "Opcode 113" ab.
#
# GEMESSEN WIRD DER WERT: der Rueckgabewert (Exit-Code) nach 3000 pushes -- das
# ueberschreitet die Anfangskapazitaet und laeuft den Wachstumspfad, danach ein pop
# und ein Index. Erwartung 9 (= Anzahl Elemente nach dem pop minus 2990). Gegenprobe:
# x86-64 liefert dasselbe Ergebnis.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0 2>/dev/null
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
fn main(): int64 {
  var a: array<int64>;
  var i: int64 := 0;
  while i < 3000 { push(a, i); i := i + 1; }
  var s: int64 := pop(a);
  if s != 2999 { return 90; }
  if a[2500] != 2500 { return 91; }
  return len(a) - 2990;
}
LYX

for t in x86_64 i386 arm32; do
  case $t in i386) run="$QEMU_I386";; arm32) run="$QEMU_ARM32";; *) run="";; esac
  if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP $t: kein Emulator (lib/qemu.sh)"; continue; fi
  if ! "$LYXC" --target=$t --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p_$t" >"$TMP/p_$t.log" 2>&1; then
    no "$t: uebersetzt" "$(grep -iE 'error|lyxc:' "$TMP/p_$t.log" | head -1)"; continue
  fi
  ( cd "$TMP"; if [ -n "$run" ]; then timeout 60 $run "$TMP/p_$t"; else timeout 60 "$TMP/p_$t"; fi ) >/dev/null 2>&1; rc=$?
  if [ "$rc" = 9 ]; then ok "$t: push waechst, pop und Index stimmen (rc 9)"; else no "$t: push" "rc $rc erwartet 9 (90/91 = falscher pop/Index)"; fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
